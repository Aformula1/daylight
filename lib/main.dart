import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:alarm/alarm.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kAppName = 'Daylight';
const Color kInk = Color(0xFFF3E9DC); // warm white
const Color kDim = Color(0x99F3E9DC); // softer warm white
const Color kAccent = Color(0xFFE8A87C); // soft amber
const Color kNavy = Color(0xFF060D1F); // dark navy
const Color kGlass = Color(0x14FFFFFF); // faint see-through fill
const Color kGlassBorder = Color(0x40FFFFFF); // thin see-through outline

// Wake-up challenges.
const int kChallengeNone = 0;
const int kChallengeMath = 1;
const int kChallengeShake = 2;

// After this long, an "I'm awake" button appears so you can never get stuck.
const Duration kSkipAfter = Duration(minutes: 5);

class WakeSound {
  final String label;
  final String subtitle;
  final IconData icon;
  final String asset;
  const WakeSound(this.label, this.subtitle, this.icon, this.asset);
}

// To add a sound: put the file in assets/, list it in pubspec.yaml,
// then add one line here.
const List<WakeSound> kSounds = [
  WakeSound('Rain', 'Steady rain, soft and close', Icons.water_drop,
      'assets/rain.mp3'),
  WakeSound('Birds', 'Early birdsong, bright and airy', Icons.eco,
      'assets/morning.mp3'),
  WakeSound('Ocean', 'Rolling waves, slow and deep', Icons.waves,
      'assets/ocean.mp3'),
];

const List<String> kDayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String two(int n) => n.toString().padLeft(2, '0');

String mmss(Duration d) {
  final safe = d.isNegative ? Duration.zero : d;
  return '${two(safe.inMinutes)}:${two(safe.inSeconds % 60)}';
}

String challengeLabel(int c) {
  if (c == kChallengeMath) return 'Math';
  if (c == kChallengeShake) return 'Shake';
  return 'None';
}

IconData challengeIcon(int c) {
  if (c == kChallengeMath) return Icons.calculate_outlined;
  if (c == kChallengeShake) return Icons.vibration;
  return Icons.block;
}

// ---------- alarm data ----------

class AlarmEntry {
  final int slot; // 0..99, makes this alarm's ring ids unique
  int hour;
  int minute;
  Set<int> days; // 1 = Mon ... 7 = Sun (same as DateTime.weekday)
  int sound;
  int fade; // minutes
  int challenge; // kChallengeNone / kChallengeMath / kChallengeShake
  String label;
  bool enabled;
  int? onceAtMs; // next ring time for a one-time alarm

  AlarmEntry({
    required this.slot,
    this.hour = 7,
    this.minute = 0,
    Set<int>? days,
    this.sound = 0,
    this.fade = 5,
    this.challenge = kChallengeNone,
    this.label = '',
    this.enabled = false,
    this.onceAtMs,
  }) : days = days ?? <int>{};

  AlarmEntry copy() => AlarmEntry(
        slot: slot,
        hour: hour,
        minute: minute,
        days: {...days},
        sound: sound,
        fade: fade,
        challenge: challenge,
        label: label,
        enabled: enabled,
        onceAtMs: onceAtMs,
      );

  Map<String, dynamic> toJson() => {
        'slot': slot,
        'hour': hour,
        'minute': minute,
        'days': days.toList(),
        'sound': sound,
        'fade': fade,
        'challenge': challenge,
        'label': label,
        'enabled': enabled,
        'onceAt': onceAtMs,
      };

  factory AlarmEntry.fromJson(Map<String, dynamic> j) => AlarmEntry(
        slot: j['slot'] as int,
        hour: j['hour'] as int,
        minute: j['minute'] as int,
        days: ((j['days'] as List?) ?? []).map((e) => e as int).toSet(),
        sound: (j['sound'] as int?) ?? 0,
        fade: ((j['fade'] as int?) ?? 5).clamp(1, 15).toInt(),
        challenge: (j['challenge'] as int?) ?? kChallengeNone,
        label: (j['label'] as String?) ?? '',
        enabled: (j['enabled'] as bool?) ?? false,
        onceAtMs: j['onceAt'] as int?,
      );
}

class DeleteAlarm {
  const DeleteAlarm();
}

class _NextRing {
  final AlarmEntry alarm;
  final DateTime when;
  const _NextRing(this.alarm, this.when);
}

WakeSound soundOf(AlarmEntry a) =>
    kSounds[a.sound.clamp(0, kSounds.length - 1).toInt()];

String repeatSummary(Set<int> days) {
  if (days.isEmpty) return 'Once';
  if (days.length == 7) return 'Every day';
  if (days.length == 5 && [1, 2, 3, 4, 5].every(days.contains)) {
    return 'Weekdays';
  }
  if (days.length == 2 && days.contains(6) && days.contains(7)) {
    return 'Weekends';
  }
  final sorted = days.toList()..sort();
  return sorted.map((d) => kDayLabels[d - 1]).join(' ');
}

// "Today", "Tomorrow" or the weekday of a ring time.
String dayWord(DateTime d) {
  final now = DateTime.now();
  final diff = DateTime.utc(d.year, d.month, d.day)
      .difference(DateTime.utc(now.year, now.month, now.day))
      .inDays;
  if (diff <= 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  return kDayLabels[d.weekday - 1];
}

// "Rings in 11h 4m"
String ringsIn(DateTime next) {
  final d = next.difference(DateTime.now());
  final totalMinutes = d.inMinutes < 0 ? 0 : d.inMinutes;
  final h = totalMinutes ~/ 60;
  final m = totalMinutes % 60;
  if (h >= 24) return 'Rings in ${h ~/ 24}d ${h % 24}h';
  if (h > 0) return 'Rings in ${h}h ${m}m';
  return 'Rings in ${m}m';
}

// ---------- dot-matrix text ----------

const Map<String, List<String>> _glyphs = {
  '0': ['.###.', '#...#', '#..##', '#.#.#', '##..#', '#...#', '.###.'],
  '1': ['..#..', '.##..', '..#..', '..#..', '..#..', '..#..', '.###.'],
  '2': ['.###.', '#...#', '....#', '...#.', '..#..', '.#...', '#####'],
  '3': ['#####', '...#.', '..#..', '...#.', '....#', '#...#', '.###.'],
  '4': ['...#.', '..##.', '.#.#.', '#..#.', '#####', '...#.', '...#.'],
  '5': ['#####', '#....', '####.', '....#', '....#', '#...#', '.###.'],
  '6': ['..##.', '.#...', '#....', '####.', '#...#', '#...#', '.###.'],
  '7': ['#####', '....#', '...#.', '..#..', '.#...', '.#...', '.#...'],
  '8': ['.###.', '#...#', '#...#', '.###.', '#...#', '#...#', '.###.'],
  '9': ['.###.', '#...#', '#...#', '.####', '....#', '...#.', '.##..'],
  'A': ['.###.', '#...#', '#...#', '#####', '#...#', '#...#', '#...#'],
  'L': ['#....', '#....', '#....', '#....', '#....', '#....', '#####'],
  'R': ['####.', '#...#', '#...#', '####.', '#.#..', '#..#.', '#...#'],
  'M': ['#...#', '##.##', '#.#.#', '#.#.#', '#...#', '#...#', '#...#'],
  'S': ['.####', '#....', '#....', '.###.', '....#', '....#', '####.'],
};

int _columnsFor(String text) {
  var cols = 0;
  for (final ch in text.split('')) {
    cols += ch == ':' ? 1 : 5;
  }
  return cols + (text.length - 1); // one blank column between characters
}

// showUnlit: also draw the faint "off" dots behind the lit ones.
class DotClock extends StatelessWidget {
  final String text;
  final bool showUnlit;
  const DotClock({super.key, required this.text, this.showUnlit = false});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cell = constraints.maxWidth / _columnsFor(text);
        return SizedBox(
          width: constraints.maxWidth,
          height: cell * 7,
          child: CustomPaint(painter: _DotClockPainter(text, cell, showUnlit)),
        );
      },
    );
  }
}

class _DotClockPainter extends CustomPainter {
  final String text;
  final double cell;
  final bool showUnlit;
  _DotClockPainter(this.text, this.cell, this.showUnlit);

  @override
  void paint(Canvas canvas, Size size) {
    final lit = Paint()..color = kInk;
    final off = Paint()..color = const Color(0x24FFFFFF);
    final r = cell * 0.34;

    void dot(int col, int row, bool on) {
      if (!on && !showUnlit) return;
      canvas.drawCircle(
        Offset((col + 0.5) * cell, (row + 0.5) * cell),
        r,
        on ? lit : off,
      );
    }

    var x = 0;
    for (final ch in text.split('')) {
      if (ch == ':') {
        for (var row = 0; row < 7; row++) {
          dot(x, row, row == 2 || row == 4);
        }
        x += 1;
      } else {
        final glyph = _glyphs[ch];
        if (glyph != null) {
          for (var row = 0; row < 7; row++) {
            for (var col = 0; col < 5; col++) {
              dot(x + col, row, glyph[row][col] == '#');
            }
          }
        }
        x += 5;
      }
      x += 1;
    }
  }

  @override
  bool shouldRepaint(covariant _DotClockPainter old) =>
      old.text != text || old.cell != cell || old.showUnlit != showUnlit;
}

// ---------- shared pieces ----------

const BoxDecoration kBackground = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF050B1A), Color(0xFF0A1530), Color(0xFF0E1D40)],
  ),
);

BoxDecoration glass({bool active = false, double radius = 28}) {
  return BoxDecoration(
    color: kGlass,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: active ? const Color(0x66E8A87C) : const Color(0x14FFFFFF),
    ),
  );
}

// A tap target that gently shrinks while pressed.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  const Pressable({super.key, required this.child, this.onTap});

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

// Fades and slides a child in once when it first appears.
class Entrance extends StatelessWidget {
  final int index;
  final Widget child;
  const Entrance({super.key, required this.index, required this.child});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + 70 * math.min(index, 6)),
      curve: Curves.easeOutCubic,
      builder: (context, v, child) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, 18 * (1 - v)), child: child),
      ),
      child: child,
    );
  }
}

// Soft fade and slide between screens.
Route<T> softRoute<T>(Widget page, {bool slide = true}) {
  return PageRouteBuilder<T>(
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (context, animation, secondary) => page,
    transitionsBuilder: (context, animation, secondary, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      final faded = FadeTransition(opacity: curved, child: child);
      if (!slide) return faded;
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.05),
          end: Offset.zero,
        ).animate(curved),
        child: faded,
      );
    },
  );
}

Future<void> showBatteryGuide(BuildContext context) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: const Text('Make sure your alarm rings'),
      content: const SingleChildScrollView(
        child: Text(
          'Some phones, especially Samsung, put apps to sleep to save '
          'battery. That can stop an alarm from ringing.\n\n'
          'Tap "Open settings", then:\n'
          '1. Tap Battery\n'
          '2. Choose Unrestricted\n\n'
          'Then come back here and tap Done.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => openAppSettings(),
          child: const Text('Open settings'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}

// Small letter-spaced heading used on the edit screen.
Widget sectionTitle(String title) {
  return Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 10, left: 4),
    child: Text(
      title.toUpperCase(),
      style: const TextStyle(
        color: kDim,
        fontSize: 12,
        letterSpacing: 2,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

// Heading used on the main screen ("Next wakeup", "All alarms").
Widget heading(String title) {
  return Padding(
    padding: const EdgeInsets.only(top: 28, bottom: 12, left: 4),
    child: Text(
      title,
      style: const TextStyle(
        color: kInk,
        fontSize: 18,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

// ---------- app ----------

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Alarm.init();
  runApp(const WakeUpApp());
}

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

class WakeUpApp extends StatefulWidget {
  const WakeUpApp({super.key});

  @override
  State<WakeUpApp> createState() => _WakeUpAppState();
}

class _WakeUpAppState extends State<WakeUpApp> {
  StreamSubscription<dynamic>? _sub;
  bool _ringShown = false;

  @override
  void initState() {
    super.initState();
    _sub = Alarm.ringing.listen(_onRinging);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _onRinging(dynamic alarmSet) {
    final nav = navigatorKey.currentState;
    if (nav == null) {
      // The app is still starting up; try again after the first frame.
      WidgetsBinding.instance.addPostFrameCallback((_) => _onRinging(alarmSet));
      return;
    }
    final alarms = alarmSet.alarms;
    if (alarms.isEmpty) {
      // Alarm was stopped (for example from the notification button).
      nav.popUntil((route) => route.isFirst);
      _ringShown = false;
      return;
    }
    if (_ringShown) return;
    _ringShown = true;
    final AlarmSettings alarm = alarms.first;
    nav
        .push(softRoute<void>(RingingPage(alarm: alarm), slide: false))
        .then((_) => _ringShown = false);
  }

  @override
  Widget build(BuildContext context) {
    final base = ThemeData(
      brightness: Brightness.dark,
      colorSchemeSeed: kAccent,
      useMaterial3: true,
      fontFamily: 'Inter',
    );
    return MaterialApp(
      title: kAppName,
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        scaffoldBackgroundColor: kNavy,
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected) ? kNavy : kDim,
          ),
          trackColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? kAccent
                : const Color(0x26FFFFFF),
          ),
          trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
        ),
        sliderTheme: const SliderThemeData(
          activeTrackColor: kAccent,
          inactiveTrackColor: Color(0x26FFFFFF),
          thumbColor: kInk,
          overlayColor: Color(0x29E8A87C),
          valueIndicatorColor: kAccent,
          valueIndicatorTextStyle: TextStyle(color: kNavy),
        ),
      ),
      home: const AlarmListPage(),
    );
  }
}

// ---------- main screen: next wakeup and the list of alarms ----------

class AlarmListPage extends StatefulWidget {
  const AlarmListPage({super.key});

  @override
  State<AlarmListPage> createState() => _AlarmListPageState();
}

class _AlarmListPageState extends State<AlarmListPage> {
  static const int testAlarmId = 2000000000;
  static const int daysAhead = 21; // how far ahead repeating alarms are scheduled
  static const int maxAlarms = 10;

  List<AlarmEntry> _alarms = [];
  bool _loaded = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _load();
    // Keep "Rings in ..." fresh.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  // ---------- ids and times ----------

  // One stable id per alarm slot and calendar date.
  int _idFor(int slot, DateTime d) {
    final days = DateTime.utc(d.year, d.month, d.day)
        .difference(DateTime.utc(2020, 1, 1))
        .inDays;
    return days * 100 + slot;
  }

  List<DateTime> _upcoming(AlarmEntry a) {
    final now = DateTime.now();
    final result = <DateTime>[];
    for (var i = 0; i < daysAhead; i++) {
      final when = DateTime(now.year, now.month, now.day + i, a.hour, a.minute);
      if (!when.isAfter(now)) continue;
      if (a.days.isEmpty) {
        result.add(when); // no repeat days: just the next occurrence
        break;
      }
      if (a.days.contains(when.weekday)) result.add(when);
    }
    return result;
  }

  DateTime? _nextRing(AlarmEntry a) {
    if (a.days.isNotEmpty) {
      final up = _upcoming(a);
      return up.isEmpty ? null : up.first;
    }
    if (a.onceAtMs == null) return null;
    final at = DateTime.fromMillisecondsSinceEpoch(a.onceAtMs!);
    return at.isAfter(DateTime.now()) ? at : null;
  }

  bool _isActive(AlarmEntry a) => a.enabled && _nextRing(a) != null;

  // The alarm that will ring soonest.
  _NextRing? _nextAlarm() {
    _NextRing? best;
    for (final a in _alarms) {
      if (!a.enabled) continue;
      final w = _nextRing(a);
      if (w == null) continue;
      if (best == null || w.isBefore(best.when)) best = _NextRing(a, w);
    }
    return best;
  }

  int _freeSlot() {
    final used = _alarms.map((a) => a.slot).toSet();
    var s = 0;
    while (used.contains(s)) {
      s++;
    }
    return s;
  }

  // ---------- saving and loading ----------

  Future<void> _saveAll() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      'alarms_v2',
      jsonEncode(_alarms.map((a) => a.toJson()).toList()),
    );
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();

    // One-time cleanup: cancel alarms scheduled by the older version.
    if (prefs.getBool('migratedV2') != true) {
      final now = DateTime.now();
      for (var i = 0; i <= daysAhead + 1; i++) {
        final d = DateTime(now.year, now.month, now.day + i);
        try {
          await Alarm.stop(d.year * 10000 + d.month * 100 + d.day);
        } catch (_) {}
      }
      try {
        await Alarm.stop(1);
      } catch (_) {}
      await prefs.setBool('migratedV2', true);
    }

    final raw = prefs.getString('alarms_v2');
    final list = <AlarmEntry>[];
    if (raw != null) {
      try {
        for (final item in jsonDecode(raw) as List) {
          list.add(AlarmEntry.fromJson(item as Map<String, dynamic>));
        }
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _alarms = list;
      _loaded = true;
    });

    // Switch off finished one-time alarms, and top up repeating alarms
    // so there are always about 3 weeks scheduled.
    for (final a in _alarms) {
      if (!a.enabled) continue;
      if (a.days.isEmpty) {
        if (_nextRing(a) == null) {
          a.enabled = false;
          a.onceAtMs = null;
        }
        continue;
      }
      for (final when in _upcoming(a)) {
        await Alarm.set(alarmSettings: _buildSettings(a, when));
      }
    }
    await _saveAll();
    if (mounted) setState(() {});

    // First launch: show the battery guide once.
    if (prefs.getBool('onboarded') != true) {
      if (mounted) await showBatteryGuide(context);
      await prefs.setBool('onboarded', true);
    }
  }

  // ---------- alarm scheduling ----------

  AlarmSettings _buildSettings(AlarmEntry a, DateTime when,
      {int? id, Duration? fade}) {
    // With a challenge, the alarm must not be stoppable from the notification
    // or by swiping the app away: you have to open the app and solve it.
    final locked = a.challenge != kChallengeNone;
    return AlarmSettings(
      id: id ?? _idFor(a.slot, when),
      dateTime: when,
      assetAudioPath: soundOf(a).asset,
      loopAudio: true,
      vibrate: false,
      warningNotificationOnKill: false,
      androidFullScreenIntent: true,
      androidStopAlarmOnTermination: !locked,
      payload: '${a.challenge}|${a.label}', // challenge type and label for the ringing screen
      volumeSettings: VolumeSettings.fade(
        volume: 0.8,
        fadeDuration: fade ?? Duration(minutes: a.fade),
        volumeEnforced: false,
      ),
      notificationSettings: NotificationSettings(
        title: a.label.isEmpty ? 'Good morning' : a.label,
        body: locked ? 'Open the app to stop the alarm' : 'Time to wake up',
        stopButton: locked ? null : 'Stop',
        androidStopAlarmOnDismiss: !locked,
      ),
    );
  }

  Future<void> _cancelEntry(AlarmEntry a) async {
    final now = DateTime.now();
    for (var i = 0; i <= daysAhead + 1; i++) {
      final d = DateTime(now.year, now.month, now.day + i);
      try {
        await Alarm.stop(_idFor(a.slot, d));
      } catch (_) {}
    }
  }

  // Cancel this alarm's rings, then schedule fresh from its settings.
  Future<void> _applyEntry(AlarmEntry a) async {
    await _cancelEntry(a);
    if (a.enabled) {
      final up = _upcoming(a);
      for (final when in up) {
        await Alarm.set(alarmSettings: _buildSettings(a, when));
      }
      a.onceAtMs = a.days.isEmpty && up.isNotEmpty
          ? up.first.millisecondsSinceEpoch
          : null;
    } else {
      a.onceAtMs = null;
    }
    await _saveAll();
  }

  Future<void> _requestPermissions() async {
    await Permission.notification.request();
    if (await Permission.scheduleExactAlarm.isDenied) {
      await Permission.scheduleExactAlarm.request();
    }
  }

  // ---------- user actions ----------

  Future<void> _toggle(AlarmEntry a, bool on) async {
    HapticFeedback.selectionClick();
    if (on) await _requestPermissions();
    a.enabled = on;
    await _applyEntry(a);
    if (mounted) setState(() {});
  }

  Future<void> _openEditor(AlarmEntry? existing) async {
    if (existing == null && _alarms.length >= maxAlarms) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You can have up to 10 alarms')),
      );
      return;
    }
    final draft = existing?.copy() ?? AlarmEntry(slot: _freeSlot());
    final result = await Navigator.of(context).push<Object?>(
      softRoute<Object?>(EditAlarmPage(entry: draft, isNew: existing == null)),
    );
    if (!mounted) return;
    if (result is AlarmEntry) {
      await _requestPermissions();
      result.enabled = true; // saving an alarm turns it on
      final index = _alarms.indexWhere((a) => a.slot == result.slot);
      if (index >= 0) {
        _alarms[index] = result;
      } else {
        _alarms.add(result);
      }
      await _applyEntry(result);
    } else if (result is DeleteAlarm && existing != null) {
      await _cancelEntry(existing);
      _alarms.removeWhere((a) => a.slot == existing.slot);
      await _saveAll();
    }
    if (mounted) setState(() {});
  }

  Future<void> _testRing(int challenge) async {
    await _requestPermissions();
    final base = _alarms.isNotEmpty ? _alarms.first.copy() : AlarmEntry(slot: 0);
    base.challenge = challenge;
    final when = DateTime.now().add(const Duration(minutes: 1));
    await Alarm.set(
      alarmSettings: _buildSettings(
        base,
        when,
        id: testAlarmId,
        fade: const Duration(seconds: 20),
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Test alarm will ring in 1 minute')),
    );
  }

  void _showTestSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0A1530),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Test ring in 1 minute',
                  style: TextStyle(
                    color: kInk,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              for (final c in const [
                kChallengeNone,
                kChallengeMath,
                kChallengeShake,
              ])
                ListTile(
                  leading: Icon(
                    c == kChallengeNone ? Icons.swipe : challengeIcon(c),
                    color: kInk,
                  ),
                  title: Text(
                    c == kChallengeNone
                        ? 'Plain: slide to stop'
                        : '${challengeLabel(c)} challenge',
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _testRing(c);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------- screen pieces ----------

  Widget _infoTile(String label, String value, IconData icon, AlarmEntry a) {
    return Pressable(
      onTap: () => _openEditor(a),
      child: Container(
        height: 92,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: kGlass,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Stack(
          children: [
            Positioned(
              right: 0,
              bottom: 0,
              child: Icon(icon, size: 34, color: const Color(0x33FFFFFF)),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: kDim,
                    fontSize: 11,
                    letterSpacing: 1.5,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        value,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kInk,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Icon(Icons.chevron_right, size: 20, color: kDim),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _nextCard(_NextRing? next) {
    if (next == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(22),
        decoration: glass(),
        child: const Text(
          'No upcoming alarm',
          style: TextStyle(color: kDim, fontSize: 15),
        ),
      );
    }
    final a = next.alarm;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: glass(active: true),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dayWord(next.when),
                      style: const TextStyle(
                        color: kAccent,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      ringsIn(next.when),
                      style: const TextStyle(color: kDim, fontSize: 14),
                    ),
                    if (a.challenge != kChallengeNone) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(challengeIcon(a.challenge), size: 15, color: kDim),
                          const SizedBox(width: 5),
                          Text(
                            '${challengeLabel(a.challenge)} challenge',
                            style: const TextStyle(color: kDim, fontSize: 13),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Text(
                '${two(a.hour)}:${two(a.minute)}',
                style: const TextStyle(
                  color: kInk,
                  fontSize: 52,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _infoTile('SOUND', soundOf(a).label, soundOf(a).icon, a),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _infoTile(
                  'FADE-IN',
                  '${a.fade} min',
                  Icons.timer_outlined,
                  a,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(right: 16, top: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: kDim),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(color: kDim, fontSize: 13)),
        ],
      ),
    );
  }

  Widget _alarmCard(AlarmEntry a) {
    final active = _isActive(a);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Pressable(
        onTap: () => _openEditor(a),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.fromLTRB(22, 18, 12, 18),
          decoration: glass(active: active),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 250),
            opacity: active ? 1 : 0.55,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${two(a.hour)}:${two(a.minute)}',
                        style: const TextStyle(
                          color: kInk,
                          fontSize: 44,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (a.label.isNotEmpty)
                        Text(
                          a.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: kDim, fontSize: 15),
                        ),
                      const SizedBox(height: 6),
                      Wrap(
                        children: [
                          _chip(Icons.event_repeat, repeatSummary(a.days)),
                          _chip(soundOf(a).icon, soundOf(a).label),
                          _chip(Icons.timer_outlined, '${a.fade} min'),
                          if (a.challenge != kChallengeNone)
                            _chip(
                              challengeIcon(a.challenge),
                              challengeLabel(a.challenge),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Switch(value: active, onChanged: (v) => _toggle(a, v)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _emptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
      decoration: glass(),
      child: const Column(
        children: [
          Icon(Icons.wb_twilight, size: 44, color: kAccent),
          SizedBox(height: 14),
          Text(
            'No alarms yet',
            style: TextStyle(
              color: kInk,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Tap + to set your first gentle wake-up',
            textAlign: TextAlign.center,
            style: TextStyle(color: kDim, fontSize: 14),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sorted = [..._alarms]
      ..sort((a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute));
    final next = _nextAlarm();
    final nextKey = next == null
        ? 'none'
        : '${next.alarm.slot}-${next.when.millisecondsSinceEpoch}';
    return Scaffold(
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: SizedBox(
        width: 72,
        height: 72,
        child: FloatingActionButton(
          onPressed: () {
            HapticFeedback.lightImpact();
            _openEditor(null);
          },
          elevation: 0,
          focusElevation: 0,
          hoverElevation: 0,
          highlightElevation: 0,
          backgroundColor: const Color(0x26FFFFFF),
          shape: const CircleBorder(side: BorderSide(color: kGlassBorder)),
          child: const Icon(Icons.add, size: 36, color: kInk),
        ),
      ),
      body: Container(
        decoration: kBackground,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 130),
            children: [
              const SizedBox(height: 40),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const SizedBox(width: 190, child: DotClock(text: 'ALARMS')),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.battery_alert, color: kInk),
                    tooltip: 'Battery help',
                    onPressed: () => showBatteryGuide(context),
                  ),
                ],
              ),
              heading('Next wakeup'),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                child: KeyedSubtree(
                  key: ValueKey<String>(nextKey),
                  child: _nextCard(next),
                ),
              ),
              heading('All alarms'),
              if (_loaded && sorted.isEmpty) _emptyState(),
              for (var i = 0; i < sorted.length; i++)
                Entrance(
                  key: ValueKey<String>('alarm-${sorted[i].slot}'),
                  index: i,
                  child: _alarmCard(sorted[i]),
                ),
              const SizedBox(height: 8),
              Center(
                child: TextButton(
                  onPressed: _showTestSheet,
                  child: const Text('Test ring in 1 minute'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------- edit screen: dot-matrix time with scroll wheels ----------

class EditAlarmPage extends StatefulWidget {
  final AlarmEntry entry;
  final bool isNew;
  const EditAlarmPage({super.key, required this.entry, required this.isNew});

  @override
  State<EditAlarmPage> createState() => _EditAlarmPageState();
}

class _EditAlarmPageState extends State<EditAlarmPage> {
  late int _hour = widget.entry.hour;
  late int _minute = widget.entry.minute;
  late Set<int> _days = {...widget.entry.days};
  late int _sound = widget.entry.sound;
  late int _fade = widget.entry.fade;
  late int _challenge = widget.entry.challenge;
  late final TextEditingController _labelCtl =
      TextEditingController(text: widget.entry.label);
  late final FixedExtentScrollController _hourCtl =
      FixedExtentScrollController(initialItem: _hour);
  late final FixedExtentScrollController _minuteCtl =
      FixedExtentScrollController(initialItem: _minute);

  // Sound preview.
  final AudioPlayer _player = AudioPlayer();
  int? _previewing;
  Timer? _previewTimer;

  @override
  void dispose() {
    _previewTimer?.cancel();
    _labelCtl.dispose();
    _player.dispose();
    _hourCtl.dispose();
    _minuteCtl.dispose();
    super.dispose();
  }

  AlarmEntry _result() {
    final e = widget.entry.copy();
    e.hour = _hour;
    e.minute = _minute;
    e.days = {..._days};
    e.sound = _sound;
    e.fade = _fade;
    e.challenge = _challenge;
    e.label = _labelCtl.text.trim();
    return e;
  }

  Future<void> _stopPreview() async {
    _previewTimer?.cancel();
    try {
      await _player.stop();
    } catch (_) {}
    if (mounted) setState(() => _previewing = null);
  }

  Future<void> _togglePreview(int i) async {
    HapticFeedback.selectionClick();
    _previewTimer?.cancel();
    if (_previewing == i) {
      await _stopPreview();
      return;
    }
    try {
      await _player.stop();
      await _player.setReleaseMode(ReleaseMode.loop);
      // AssetSource paths are relative to the assets/ folder.
      await _player.play(AssetSource(kSounds[i].asset.replaceFirst('assets/', '')));
      if (!mounted) return;
      setState(() => _previewing = i);
      _previewTimer = Timer(const Duration(seconds: 12), _stopPreview);
    } catch (_) {
      if (mounted) setState(() => _previewing = null);
    }
  }

  Widget _card(Widget child) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: glass(radius: 24),
      child: child,
    );
  }

  Widget _wheel({
    required FixedExtentScrollController controller,
    required int count,
    required ValueChanged<int> onChanged,
  }) {
    return SizedBox(
      height: 190,
      child: Stack(
        alignment: Alignment.center,
        children: [
          IgnorePointer(
            child: Container(
              height: 52,
              decoration: BoxDecoration(
                color: const Color(0x1FFFFFFF),
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          ListWheelScrollView.useDelegate(
            controller: controller,
            itemExtent: 52,
            diameterRatio: 1.6,
            perspective: 0.004,
            overAndUnderCenterOpacity: 0.35,
            physics: const FixedExtentScrollPhysics(),
            onSelectedItemChanged: (i) {
              HapticFeedback.selectionClick();
              onChanged(i % count);
            },
            childDelegate: ListWheelChildLoopingListDelegate(
              children: [
                for (var i = 0; i < count; i++)
                  Center(
                    child: Text(
                      two(i),
                      style: const TextStyle(
                        color: kInk,
                        fontSize: 28,
                        fontWeight: FontWeight.w300,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _dotBlock(String text, String label) {
    return Column(
      children: [
        DotClock(text: text, showUnlit: true),
        const SizedBox(height: 10),
        Text(
          label,
          style: const TextStyle(color: kDim, fontSize: 12, letterSpacing: 3),
        ),
      ],
    );
  }

  Widget _colon() {
    Widget dot() => Container(
          width: 8,
          height: 8,
          decoration: const BoxDecoration(shape: BoxShape.circle, color: kInk),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 26),
      child: Column(children: [dot(), const SizedBox(height: 26), dot()]),
    );
  }

  Widget _dayDot(int day) {
    final on = _days.contains(day);
    return Pressable(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() {
          if (on) {
            _days.remove(day);
          } else {
            _days.add(day);
          }
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 38,
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: on ? kAccent : kGlass,
        ),
        child: Text(
          kDayLabels[day - 1].substring(0, 1),
          style: TextStyle(
            color: on ? const Color(0xFF1B1210) : kInk,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _preset(String label, Set<int> days) {
    final selected = _days.length == days.length && _days.containsAll(days);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Pressable(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _days = {...days});
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? const Color(0x26E8A87C) : kGlass,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? kAccent : const Color(0x1FFFFFFF),
            ),
          ),
          child: Text(label, style: const TextStyle(color: kInk, fontSize: 13)),
        ),
      ),
    );
  }

  Widget _soundCard(int i) {
    final s = kSounds[i];
    final selected = _sound == i;
    final playing = _previewing == i;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Pressable(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _sound = i);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          decoration: BoxDecoration(
            color: selected ? const Color(0x26E8A87C) : kGlass,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? kAccent : const Color(0x1FFFFFFF),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0x1FFFFFFF),
                ),
                child: Icon(s.icon, color: kInk),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.label,
                      style: const TextStyle(
                        color: kInk,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      s.subtitle,
                      style: const TextStyle(color: kDim, fontSize: 13),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => _togglePreview(i),
                tooltip: playing ? 'Stop preview' : 'Preview sound',
                icon: Icon(
                  playing ? Icons.stop_circle_outlined : Icons.play_circle_outline,
                  color: kInk,
                  size: 30,
                ),
              ),
              AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity: selected ? 1 : 0,
                child: const Icon(Icons.check_circle, color: kAccent),
              ),
              const SizedBox(width: 6),
            ],
          ),
        ),
      ),
    );
  }

  Widget _challengeTile(int value) {
    final selected = _challenge == value;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Pressable(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _challenge = value);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            height: 84,
            decoration: BoxDecoration(
              color: selected ? const Color(0x26E8A87C) : kGlass,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: selected ? kAccent : const Color(0x1FFFFFFF),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(challengeIcon(value), color: selected ? kAccent : kInk),
                const SizedBox(height: 6),
                Text(
                  challengeLabel(value),
                  style: const TextStyle(
                    color: kInk,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String get _challengeHint {
    if (_challenge == kChallengeMath) {
      return 'Solve 3 quick sums to stop the alarm.';
    }
    if (_challenge == kChallengeShake) {
      return 'Shake your phone about 20 times to stop the alarm.';
    }
    return 'Stop the alarm with a simple slide.';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: kBackground,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: [
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const Spacer(),
                  Text(
                    widget.isNew ? 'New alarm' : 'Edit alarm',
                    style: const TextStyle(
                      color: kInk,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(_result()),
                    style: FilledButton.styleFrom(
                      backgroundColor: kAccent,
                      foregroundColor: kNavy,
                    ),
                    child: const Text('Save'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Entrance(
                index: 0,
                child: _card(
                  Column(
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: _dotBlock(two(_hour), 'HOUR')),
                          _colon(),
                          Expanded(child: _dotBlock(two(_minute), 'MINUTE')),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: _wheel(
                              controller: _hourCtl,
                              count: 24,
                              onChanged: (v) => setState(() => _hour = v),
                            ),
                          ),
                          Expanded(
                            child: _wheel(
                              controller: _minuteCtl,
                              count: 60,
                              onChanged: (v) => setState(() => _minute = v),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              sectionTitle('Label'),
              _card(
                TextField(
                  controller: _labelCtl,
                  maxLength: 30,
                  textCapitalization: TextCapitalization.sentences,
                  style: const TextStyle(color: kInk, fontSize: 16),
                  cursorColor: kAccent,
                  decoration: const InputDecoration(
                    hintText: 'e.g. Gym, Work, School',
                    hintStyle: TextStyle(color: kDim),
                    counterText: '',
                    border: InputBorder.none,
                    isDense: true,
                  ),
                ),
              ),
              sectionTitle('Repeat'),
              Entrance(
                index: 1,
                child: _card(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [for (var d = 1; d <= 7; d++) _dayDot(d)],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          _preset('Weekdays', {1, 2, 3, 4, 5}),
                          _preset('Every day', {1, 2, 3, 4, 5, 6, 7}),
                          _preset('Once', <int>{}),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              sectionTitle('Soundscape'),
              Entrance(
                index: 2,
                child: Column(
                  children: [for (var i = 0; i < kSounds.length; i++) _soundCard(i)],
                ),
              ),
              sectionTitle('Fade-in'),
              Entrance(
                index: 3,
                child: _card(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Volume rises gently over $_fade min',
                        style: const TextStyle(color: kInk, fontSize: 15),
                      ),
                      Slider(
                        min: 1,
                        max: 15,
                        divisions: 14,
                        value: _fade.toDouble(),
                        label: '$_fade min',
                        onChanged: (v) => setState(() => _fade = v.round()),
                      ),
                    ],
                  ),
                ),
              ),
              sectionTitle('Wake-up challenge'),
              Entrance(
                index: 4,
                child: _card(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _challengeTile(kChallengeNone),
                          _challengeTile(kChallengeMath),
                          _challengeTile(kChallengeShake),
                        ],
                      ),
                      const SizedBox(height: 14),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        alignment: Alignment.topLeft,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _challengeHint,
                              style: const TextStyle(color: kInk, fontSize: 14),
                            ),
                            if (_challenge != kChallengeNone) ...[
                              const SizedBox(height: 6),
                              const Text(
                                'The alarm keeps ringing until it is solved. '
                                'An "I\'m awake" button appears after 5 minutes, '
                                'so you can never get stuck.',
                                style: TextStyle(color: kDim, fontSize: 12.5),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (!widget.isNew) ...[
                const SizedBox(height: 20),
                Center(
                  child: TextButton(
                    onPressed: () =>
                        Navigator.of(context).pop(const DeleteAlarm()),
                    child: const Text(
                      'Delete alarm',
                      style: TextStyle(color: Color(0xFFE57373)),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ---------- ringing screen ----------

class RingingPage extends StatefulWidget {
  final AlarmSettings alarm;
  const RingingPage({super.key, required this.alarm});

  @override
  State<RingingPage> createState() => _RingingPageState();
}

class _RingingPageState extends State<RingingPage>
    with SingleTickerProviderStateMixin {
  Timer? _timer;
  DateTime _now = DateTime.now();
  double _slideX = 0;
  bool _dragging = false;
  bool _stopping = false;
  bool _skipUnlocked = false; // set early if the motion sensor is missing

  // Slow breathing, used by the glow and the slide hint.
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  )..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  // Which challenge this alarm uses (stored in the alarm's payload).
  int get _challenge =>
      int.tryParse((widget.alarm.payload ?? '').split('|').first) ??
      kChallengeNone;
  String get _label {
    final p = widget.alarm.payload ?? '';
    final i = p.indexOf('|');
    return i < 0 ? '' : p.substring(i + 1);
  }

  Duration get _fade =>
      widget.alarm.volumeSettings.fadeDuration ?? const Duration(minutes: 1);

  Duration get _remaining {
    final left = widget.alarm.dateTime.add(_fade).difference(_now);
    return left.isNegative ? Duration.zero : left;
  }

  // 0.0 = just started, 1.0 = fully faded in.
  double get _progress {
    if (_fade.inMilliseconds <= 0) return 1;
    final elapsed = _now.difference(widget.alarm.dateTime).inMilliseconds;
    return (elapsed / _fade.inMilliseconds).clamp(0.0, 1.0).toDouble();
  }

  Duration get _ringing => _now.difference(widget.alarm.dateTime);
  bool get _canSkip => _skipUnlocked || _ringing >= kSkipAfter;

  Future<void> _stop() async {
    if (_stopping) return;
    _stopping = true;
    await Alarm.stop(widget.alarm.id);
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  // See-through "slide to stop" bar with a mute icon in the handle.
  Widget _slideToStop() {
    return LayoutBuilder(
      builder: (context, c) {
        const thumb = 60.0;
        final maxX = c.maxWidth - thumb;
        final frac = maxX <= 0 ? 0.0 : (_slideX / maxX).clamp(0.0, 1.0);
        return SizedBox(
          height: thumb,
          child: Stack(
            children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(thumb / 2),
                  border: Border.all(color: kGlassBorder),
                ),
                alignment: Alignment.center,
                child: AnimatedBuilder(
                  animation: _pulse,
                  builder: (context, _) => Opacity(
                    opacity: (1 - frac) * (0.6 + 0.4 * _pulse.value),
                    child: const Text(
                      'Slide to stop',
                      style: TextStyle(color: kInk, fontSize: 16, letterSpacing: 1),
                    ),
                  ),
                ),
              ),
              AnimatedPositioned(
                duration:
                    _dragging ? Duration.zero : const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                left: _slideX,
                top: 0,
                child: GestureDetector(
                  onHorizontalDragStart: (_) => setState(() => _dragging = true),
                  onHorizontalDragUpdate: (d) => setState(() {
                    _slideX = (_slideX + d.delta.dx).clamp(0.0, maxX).toDouble();
                  }),
                  onHorizontalDragEnd: (_) {
                    if (_slideX >= maxX * 0.9) {
                      HapticFeedback.mediumImpact();
                      _stop();
                    } else {
                      setState(() {
                        _dragging = false;
                        _slideX = 0;
                      });
                    }
                  },
                  child: Container(
                    width: thumb,
                    height: thumb,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0x1AFFFFFF),
                      border: Border.all(color: const Color(0x66FFFFFF)),
                    ),
                    child: const Icon(Icons.volume_off, color: kInk),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // The backup button for challenge alarms.
  Widget _skipArea() {
    final canSkip = _canSkip;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: canSkip
          ? TextButton.icon(
              key: const ValueKey<String>('skip'),
              onPressed: _stop,
              icon: const Icon(Icons.wb_sunny_outlined, color: kInk),
              label: const Text(
                "I'm awake",
                style: TextStyle(color: kInk, fontSize: 15),
              ),
            )
          : Padding(
              key: const ValueKey<String>('wait'),
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                'Backup option in ${mmss(kSkipAfter - _ringing)}',
                style: const TextStyle(color: kDim, fontSize: 12.5),
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _progress;
    final left = _remaining;
    final counting = left > Duration.zero;
    final locked = _challenge != kChallengeNone;
    final clock = '${two(_now.hour)}:${two(_now.minute)}';

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: kNavy,
        body: Stack(
          children: [
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _pulse,
                builder: (context, _) {
                  final b = Curves.easeInOut.transform(_pulse.value);
                  final k = 0.9 + 0.1 * b;
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0, 0.5),
                        radius: 0.95 + 0.1 * b,
                        colors: [
                          const Color(0xFFD2652B).withOpacity((0.35 + 0.45 * p) * k),
                          const Color(0xFF7A3317).withOpacity((0.25 + 0.3 * p) * k),
                          Colors.transparent,
                        ],
                        stops: const [0.0, 0.5, 1.0],
                      ),
                    ),
                  );
                },
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  children: [
                    Spacer(flex: locked ? 1 : 3),
                    Text(
                      _label.isEmpty ? 'GOOD MORNING' : _label.toUpperCase(),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xB3F3E9DC),
                        fontSize: 12,
                        letterSpacing: 3,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: locked ? 48 : 16),
                      child: DotClock(text: clock),
                    ),
                    if (counting && !locked) ...[
                      const SizedBox(height: 36),
                      const Text(
                        'FULL VOLUME IN',
                        style: TextStyle(
                          color: Color(0xB3F3E9DC),
                          fontSize: 11,
                          letterSpacing: 3,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(width: 150, child: DotClock(text: mmss(left))),
                    ],
                    Spacer(flex: locked ? 1 : 4),
                    if (_challenge == kChallengeMath)
                      MathChallenge(onSolved: _stop)
                    else if (_challenge == kChallengeShake)
                      ShakeChallenge(
                        onSolved: _stop,
                        onUnavailable: () {
                          if (mounted) setState(() => _skipUnlocked = true);
                        },
                      )
                    else
                      _slideToStop(),
                    if (locked) _skipArea(),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------- challenge: solve three sums ----------

class _Problem {
  final String text;
  final int answer;
  const _Problem(this.text, this.answer);
}

class MathChallenge extends StatefulWidget {
  final VoidCallback onSolved;
  const MathChallenge({super.key, required this.onSolved});

  @override
  State<MathChallenge> createState() => _MathChallengeState();
}

class _MathChallengeState extends State<MathChallenge>
    with SingleTickerProviderStateMixin {
  static const int total = 3;
  final math.Random _rng = math.Random();
  late _Problem _problem = _newProblem();
  String _input = '';
  int _solved = 0;
  late final AnimationController _wrong = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );

  @override
  void dispose() {
    _wrong.dispose();
    super.dispose();
  }

  _Problem _newProblem() {
    switch (_rng.nextInt(3)) {
      case 0:
        final a = 12 + _rng.nextInt(48);
        final b = 12 + _rng.nextInt(48);
        return _Problem('$a + $b', a + b);
      case 1:
        final a = 40 + _rng.nextInt(50);
        final b = 11 + _rng.nextInt(29);
        return _Problem('$a − $b', a - b);
      default:
        final a = 3 + _rng.nextInt(7);
        final b = 4 + _rng.nextInt(6);
        return _Problem('$a × $b', a * b);
    }
  }

  void _tap(String digit) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_input.length < 4) _input += digit;
    });
  }

  void _back() {
    HapticFeedback.selectionClick();
    setState(() {
      if (_input.isNotEmpty) _input = _input.substring(0, _input.length - 1);
    });
  }

  void _submit() {
    if (_input.isEmpty) return;
    if (int.tryParse(_input) == _problem.answer) {
      HapticFeedback.mediumImpact();
      if (_solved + 1 >= total) {
        widget.onSolved();
        return;
      }
      setState(() {
        _solved++;
        _problem = _newProblem();
        _input = '';
      });
    } else {
      HapticFeedback.heavyImpact();
      _wrong.forward(from: 0);
      setState(() => _input = '');
    }
  }

  Widget _key(Widget label, VoidCallback onTap) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Pressable(
          onTap: onTap,
          child: Container(
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: kGlass,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0x1FFFFFFF)),
            ),
            child: label,
          ),
        ),
      ),
    );
  }

  Widget _digit(String d) => _key(
        Text(
          d,
          style: const TextStyle(
            color: kInk,
            fontSize: 22,
            fontWeight: FontWeight.w500,
          ),
        ),
        () => _tap(d),
      );

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < total; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.symmetric(horizontal: 5),
                width: i == _solved ? 22 : 10,
                height: 10,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  color: i < _solved
                      ? kAccent
                      : (i == _solved ? kInk : const Color(0x33FFFFFF)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        AnimatedBuilder(
          animation: _wrong,
          builder: (context, child) {
            final dx = math.sin(_wrong.value * math.pi * 6) * 10 * (1 - _wrong.value);
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: Column(
            children: [
              Text(
                _problem.text,
                style: const TextStyle(
                  color: kInk,
                  fontSize: 46,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                height: 46,
                alignment: Alignment.center,
                child: Text(
                  _input.isEmpty ? '?' : _input,
                  style: TextStyle(
                    color: _input.isEmpty ? kDim : kAccent,
                    fontSize: 34,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [_digit('1'), _digit('2'), _digit('3')]),
        Row(children: [_digit('4'), _digit('5'), _digit('6')]),
        Row(children: [_digit('7'), _digit('8'), _digit('9')]),
        Row(
          children: [
            _key(const Icon(Icons.backspace_outlined, color: kInk), _back),
            _digit('0'),
            _key(const Icon(Icons.check, color: kAccent), _submit),
          ],
        ),
      ],
    );
  }
}

// ---------- challenge: shake the phone ----------

class ShakeChallenge extends StatefulWidget {
  final VoidCallback onSolved;
  final VoidCallback onUnavailable;
  const ShakeChallenge({
    super.key,
    required this.onSolved,
    required this.onUnavailable,
  });

  @override
  State<ShakeChallenge> createState() => _ShakeChallengeState();
}

class _ShakeChallengeState extends State<ShakeChallenge> {
  static const int needed = 20; // shakes
  static const double threshold = 12.0; // m/s^2, gravity already removed
  StreamSubscription<UserAccelerometerEvent>? _sub;
  int _count = 0;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);
  bool _done = false;
  bool _unavailable = false;

  @override
  void initState() {
    super.initState();
    try {
      _sub = userAccelerometerEventStream(
        samplingPeriod: SensorInterval.gameInterval,
      ).listen(
        _onEvent,
        onError: (Object e) => _fail(),
        cancelOnError: true,
      );
    } catch (_) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fail());
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _fail() {
    if (!mounted) return;
    setState(() => _unavailable = true);
    widget.onUnavailable();
  }

  void _onEvent(UserAccelerometerEvent e) {
    if (_done) return;
    final magnitude = math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
    final now = DateTime.now();
    if (magnitude > threshold && now.difference(_last).inMilliseconds > 250) {
      _last = now;
      HapticFeedback.lightImpact();
      setState(() => _count++);
      if (_count >= needed) {
        _done = true;
        HapticFeedback.heavyImpact();
        widget.onSolved();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_count / needed).clamp(0.0, 1.0).toDouble();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 168,
          height: 168,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: 168,
                height: 168,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: progress),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  builder: (context, v, _) => CircularProgressIndicator(
                    value: v,
                    strokeWidth: 9,
                    strokeCap: StrokeCap.round,
                    backgroundColor: const Color(0x26FFFFFF),
                    valueColor: const AlwaysStoppedAnimation<Color>(kAccent),
                  ),
                ),
              ),
              const Icon(Icons.vibration, size: 54, color: kInk),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          _unavailable
              ? "This phone's motion sensor isn't available"
              : 'Shake your phone',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: kInk,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _unavailable ? 'Use the backup option below' : '${needed - _count} more to go',
          style: const TextStyle(color: kDim, fontSize: 14),
        ),
      ],
    );
  }
}
