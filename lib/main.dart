import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:alarm/alarm.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_3_expressive/material_3_expressive.dart' as m3e;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:wakelock_plus/wakelock_plus.dart';

const String kAppName = 'Daylight';

// Talks to MainActivity.kt: show over the lock screen only while an alarm rings.
const MethodChannel _lockCh = MethodChannel('daylight/lock');

Future<void> setOverLock(bool on) async {
  try {
    await _lockCh.invokeMethod('overLock', on);
  } catch (_) {}
}

// After an alarm is over: close the app if the phone is still locked (back to
// the lock screen), otherwise just return to the alarm list.
Future<void> leaveAfterAlarm(NavigatorState nav) async {
  final locked = await isPhoneLocked();
  await setOverLock(false);
  if (locked) {
    await SystemNavigator.pop();
  } else {
    nav.popUntil((route) => route.isFirst);
  }
}

Future<bool> isPhoneLocked() async {
  try {
    return (await _lockCh.invokeMethod<bool>('isLocked')) ?? false;
  } catch (_) {
    return false;
  }
}
const int kSnoozeId = 2000000001; // the one pending snoozed ring
const Color kInk = Color(0xFFF3E9DC); // warm white
const Color kDim = Color(0x99F3E9DC); // softer warm white
const Color kAccent = Color(0xFFE8A87C); // soft amber
const Color kNavy = Color(0xFF060D1F); // dark navy
const Color kGlass = Color(0x14FFFFFF); // faint see-through fill
const Color kGlassBorder = Color(0x40FFFFFF); // thin see-through outline

// ---------- theme: Material 3 colour tokens ----------
// The k... colors above are the Daylight brand colours (the ringing screen
// always uses them). Everything else reads the c... tokens below, which map to
// a full Material 3 ColorScheme: dark, light, or the phone's wallpaper colours.
final ValueNotifier<int> themeModeN = ValueNotifier<int>(0); // 0 dark, 1 light, 2 system
final ValueNotifier<bool> dotMatrixN = ValueNotifier<bool>(true);
final ValueNotifier<bool> sunriseN = ValueNotifier<bool>(true); // gradual screen brightness
final ValueNotifier<bool> expressiveN = ValueNotifier<bool>(true); // expressive shapes always on
final ValueNotifier<bool> splitAddN = ValueNotifier<bool>(true); // add button separate
final ValueNotifier<bool> stopButtonN = ValueNotifier<bool>(false); // Stop button instead of slide
final ValueNotifier<bool> dynamicN = ValueNotifier<bool>(false); // wallpaper colours
bool gLight = false; // worked out in WakeUpApp.build
ColorScheme gScheme =
    ColorScheme.fromSeed(seedColor: kAccent, brightness: Brightness.dark);

// The dynamic_color package may hand us a ColorScheme from a different
// library than ours, so copy its colours into our own ColorScheme.
ColorScheme? wallpaperScheme(dynamic d, Brightness brightness) {
  if (d == null) return null;
  try {
    return ColorScheme(
      brightness: brightness,
      primary: d.primary as Color,
      onPrimary: d.onPrimary as Color,
      primaryContainer: d.primaryContainer as Color,
      onPrimaryContainer: d.onPrimaryContainer as Color,
      secondary: d.secondary as Color,
      onSecondary: d.onSecondary as Color,
      secondaryContainer: d.secondaryContainer as Color,
      onSecondaryContainer: d.onSecondaryContainer as Color,
      tertiary: d.tertiary as Color,
      onTertiary: d.onTertiary as Color,
      tertiaryContainer: d.tertiaryContainer as Color,
      onTertiaryContainer: d.onTertiaryContainer as Color,
      error: d.error as Color,
      onError: d.onError as Color,
      errorContainer: d.errorContainer as Color,
      onErrorContainer: d.onErrorContainer as Color,
      surface: d.surface as Color,
      onSurface: d.onSurface as Color,
      surfaceContainerLowest: d.surfaceContainerLowest as Color,
      surfaceContainerLow: d.surfaceContainerLow as Color,
      surfaceContainer: d.surfaceContainer as Color,
      surfaceContainerHigh: d.surfaceContainerHigh as Color,
      surfaceContainerHighest: d.surfaceContainerHighest as Color,
      onSurfaceVariant: d.onSurfaceVariant as Color,
      outline: d.outline as Color,
      outlineVariant: d.outlineVariant as Color,
      shadow: d.shadow as Color,
      scrim: d.scrim as Color,
      inverseSurface: d.inverseSurface as Color,
      onInverseSurface: d.onInverseSurface as Color,
      inversePrimary: d.inversePrimary as Color,
    );
  } catch (_) {
    return null;
  }
}

ColorScheme buildScheme(bool light, ColorScheme? wallpaper) {
  if (dynamicN.value && wallpaper != null) return wallpaper;
  final base = ColorScheme.fromSeed(
    seedColor: const Color(0xFF0B57D0),
    brightness: light ? Brightness.light : Brightness.dark,
  );
  if (light) {
    return base.copyWith(
      primary: const Color(0xFF0B57D0),
      onPrimary: const Color(0xFFFFFFFF),
      primaryContainer: const Color(0xFFD3E3FD),
      onPrimaryContainer: const Color(0xFF14588F),
      secondaryContainer: const Color(0xFFD3E3FD),
      onSecondaryContainer: const Color(0xFF14588F),
      surface: const Color(0xFFF8FAFD),
      onSurface: const Color(0xFF1F1F1F),
      onSurfaceVariant: const Color(0xFF444746),
      surfaceContainerLowest: const Color(0xFFFFFFFF),
      surfaceContainerLow: const Color(0xFFF3F6FC),
      surfaceContainer: const Color(0xFFECF0F9),
      surfaceContainerHigh: const Color(0xFFE6EBF5),
      surfaceContainerHighest: const Color(0xFFDFE5F1),
      outline: const Color(0xFF747775),
      outlineVariant: const Color(0xFFC4C7C5),
    );
  }
  return base.copyWith(
    primary: const Color(0xFFA8C7FA),
    onPrimary: const Color(0xFF062E6F),
    primaryContainer: const Color(0xFF14588F),
    onPrimaryContainer: const Color(0xFFD3E3FD),
    secondaryContainer: const Color(0xFF14588F),
    onSecondaryContainer: const Color(0xFFD3E3FD),
    surface: const Color(0xFF0F1420),
    onSurface: const Color(0xFFE3E3E3),
    onSurfaceVariant: const Color(0xFFC4C7C5),
    surfaceContainerLowest: const Color(0xFF0A0E18),
    surfaceContainerLow: const Color(0xFF141A28),
    surfaceContainer: const Color(0xFF1A2132),
    surfaceContainerHigh: const Color(0xFF222A3D),
    surfaceContainerHighest: const Color(0xFF2B3448),
    outline: const Color(0xFF8E918F),
    outlineVariant: const Color(0xFF444746),
  );
}

Color get cInk => gScheme.onSurface;
Color get cDim => gScheme.onSurfaceVariant;
Color get cAccent => gScheme.primary;
Color get cOnAccent => gScheme.onPrimary;
Color get cBg => gScheme.surface;
Color get cGlass => expressiveN.value
    ? gScheme.surfaceContainerHigh
    : gScheme.surfaceContainer;
Color get cLowest => gScheme.surfaceContainerLowest;
Color get cLine => gScheme.outlineVariant;
Color get cFaint => gScheme.surfaceContainerHighest;
Color get cAccentSoft => gScheme.primaryContainer;
Color get cOnAccentSoft => gScheme.onPrimaryContainer;
Color get cAccentLine => gScheme.primary.withValues(alpha: 0.55);
Color get cSheet => gScheme.surfaceContainerLow;
Color get cBar => gScheme.surfaceContainerHigh;
Color get cGlassBorder => gScheme.outlineVariant;

BoxDecoration get cBackground => BoxDecoration(color: gScheme.surface);

// Rounder shapes in expressive style.
double rad(double r) => expressiveN.value ? r * 1.3 : r;

// Grouped list shape: big corners on the outside, small ones between items.
BorderRadius groupShape(int i, int n) {
  if (!expressiveN.value) return BorderRadius.circular(24);
  const big = Radius.circular(32);
  const small = Radius.circular(10);
  if (n <= 1) return const BorderRadius.all(big);
  if (i == 0) {
    return const BorderRadius.only(
      topLeft: big,
      topRight: big,
      bottomLeft: small,
      bottomRight: small,
    );
  }
  if (i == n - 1) {
    return const BorderRadius.only(
      topLeft: small,
      topRight: small,
      bottomLeft: big,
      bottomRight: big,
    );
  }
  return const BorderRadius.all(small);
}

// Keeps content a comfortable width on tablets and in landscape.
Widget constrained(Widget child) {
  return Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 640),
      child: child,
    ),
  );
}

// Transparent status bar and navigation bar, icons that match the theme.
SystemUiOverlayStyle overlayFor(bool lightTheme) => SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: lightTheme ? Brightness.dark : Brightness.light,
      statusBarBrightness: lightTheme ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          lightTheme ? Brightness.dark : Brightness.light,
      systemNavigationBarContrastEnforced: false,
      systemStatusBarContrastEnforced: false,
    );

Future<void> setDynamic(bool on) async {
  dynamicN.value = on;
  try {
    final p = await SharedPreferences.getInstance();
    await p.setBool('dynamic_color', on);
  } catch (_) {}
}

Future<void> setThemeMode(int mode) async {
  themeModeN.value = mode;
  try {
    final p = await SharedPreferences.getInstance();
    await p.setInt('theme_mode', mode);
  } catch (_) {}
}

Future<void> setExpressive(bool on) async {
  expressiveN.value = on;
  try {
    final p = await SharedPreferences.getInstance();
    await p.setBool('expressive', on);
  } catch (_) {}
}

Future<void> setSplitAdd(bool on) async {
  splitAddN.value = on;
  try {
    final p = await SharedPreferences.getInstance();
    await p.setBool('split_add', on);
  } catch (_) {}
}

Future<void> setStopButton(bool on) async {
  stopButtonN.value = on;
  try {
    final p = await SharedPreferences.getInstance();
    await p.setBool('stop_button', on);
  } catch (_) {}
}

Future<void> setSunrise(bool on) async {
  sunriseN.value = on;
  try {
    final p = await SharedPreferences.getInstance();
    await p.setBool('sunrise_brightness', on);
  } catch (_) {}
}

Future<void> setDotMatrix(bool on) async {
  dotMatrixN.value = on;
  try {
    final p = await SharedPreferences.getInstance();
    await p.setBool('dot_matrix', on);
  } catch (_) {}
}

// Lets screens rebuild when the theme or the dot-matrix setting changes.
class StyleScope extends InheritedWidget {
  final bool light;
  final bool dot;
  final bool expressive;
  final bool wallpaper;
  const StyleScope({
    super.key,
    required this.light,
    required this.dot,
    required this.expressive,
    required this.wallpaper,
    required super.child,
  });

  static void watch(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<StyleScope>();
  }

  @override
  bool updateShouldNotify(StyleScope old) =>
      old.light != light ||
      old.dot != dot ||
      old.expressive != expressive ||
      old.wallpaper != wallpaper;
}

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
  WakeSound('Forest', 'Early birdsong with rain', Icons.eco,
      'assets/morning.mp3'),
  WakeSound('Ocean', 'Rolling waves, slow and deep', Icons.waves,
      'assets/ocean.mp3'),
  WakeSound('Birds', 'Clear birdsong, nothing else', Icons.flutter_dash,
      'assets/birds.mp3'),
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
  int snooze; // minutes, 0 = off
  int? skipMs; // one ring time to skip ("skip next alarm")
  bool bedtime; // optional wind-down reminder
  int sleepHours; // length of the night the reminder aims for
  int volume; // alarm volume in percent (20-100)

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
    this.snooze = 0,
    this.skipMs,
    this.bedtime = false,
    this.sleepHours = 8,
    this.volume = 80,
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
        snooze: snooze,
        skipMs: skipMs,
        bedtime: bedtime,
        sleepHours: sleepHours,
        volume: volume,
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
        'snooze': snooze,
        'skipMs': skipMs,
        'bedtime': bedtime,
        'sleepHours': sleepHours,
        'volume': volume,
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
        snooze: ((j['snooze'] as int?) ?? 0).clamp(0, 30).toInt(),
        skipMs: j['skipMs'] as int?,
        bedtime: (j['bedtime'] as bool?) ?? false,
        sleepHours: ((j['sleepHours'] as int?) ?? 8).clamp(5, 10).toInt(),
        volume: ((j['volume'] as int?) ?? 80).clamp(20, 100).toInt(),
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
  'E': ['#####', '#....', '#....', '####.', '#....', '#....', '#####'],
  'T': ['#####', '..#..', '..#..', '..#..', '..#..', '..#..', '..#..'],
  'G': ['.###.', '#...#', '#....', '#.###', '#...#', '#...#', '.###.'],
  'I': ['.###.', '..#..', '..#..', '..#..', '..#..', '..#..', '.###.'],
  'N': ['#...#', '##..#', '#.#.#', '#.#.#', '#..##', '#...#', '#...#'],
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
  final Color? color; // null = follow the theme
  const DotClock({
    super.key,
    required this.text,
    this.showUnlit = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cell = constraints.maxWidth / _columnsFor(text);
        return SizedBox(
          width: constraints.maxWidth,
          height: cell * 7,
          child: CustomPaint(painter: _DotClockPainter(text, cell, showUnlit, color)),
        );
      },
    );
  }
}

class _DotClockPainter extends CustomPainter {
  final String text;
  final double cell;
  final bool showUnlit;
  final Color? color;
  final bool light = gLight;
  final int tone = gScheme.primary.toARGB32() ^ gScheme.surface.toARGB32();
  _DotClockPainter(this.text, this.cell, this.showUnlit, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final lit = Paint()..color = color ?? cInk;
    final off = Paint()..color = cFaint;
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
      old.text != text ||
      old.cell != cell ||
      old.showUnlit != showUnlit ||
      old.color != color ||
      old.light != light ||
      old.tone != tone;
}

// Shows a clock either as dot-matrix or as plain text (see Settings).
class ClockText extends StatelessWidget {
  final String text;
  final bool showUnlit;
  final Color? color;
  final double plainSize; // font size in plain mode
  final bool fill; // plain mode: scale the text to the width available
  const ClockText({
    super.key,
    required this.text,
    this.showUnlit = false,
    this.color,
    this.plainSize = 48,
    this.fill = false,
  });

  @override
  Widget build(BuildContext context) {
    StyleScope.watch(context);
    if (dotMatrixN.value) {
      return DotClock(text: text, showUnlit: showUnlit, color: color);
    }
    final style = TextStyle(
      color: color ?? cInk,
      fontWeight: FontWeight.w300,
      fontFeatures: const [FontFeature.tabularFigures()],
      height: 1.0,
    );
    if (!fill) {
      return Text(text, style: style.copyWith(fontSize: plainSize));
    }
    return LayoutBuilder(
      builder: (context, c) {
        var units = 0.0;
        for (final ch in text.split('')) {
          units += ch == ':' ? 0.32 : 0.64;
        }
        final size = (c.maxWidth / units).clamp(20.0, 220.0).toDouble();
        // FittedBox shrinks the text if it is ever wider than the space.
        return SizedBox(
          width: c.maxWidth,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              text,
              maxLines: 1,
              softWrap: false,
              style: style.copyWith(fontSize: size),
            ),
          ),
        );
      },
    );
  }
}

// ---------- shared pieces ----------

BoxDecoration glass({
  bool active = false,
  double radius = 28,
  BorderRadius? corners,
}) {
  return BoxDecoration(
    color: cGlass,
    borderRadius: corners ?? BorderRadius.circular(rad(radius)),
    border: active ? Border.all(color: cAccentLine, width: 1.5) : null,
  );
}

// A tap target that springs in when pressed and bounces back on release.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable>
    with SingleTickerProviderStateMixin {
  static const SpringDescription _spring =
      SpringDescription(mass: 1, stiffness: 520, damping: 20);
  late final AnimationController _c =
      AnimationController.unbounded(vsync: this, value: 1.0);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _to(double target) {
    final springy = expressiveN.value && !MediaQuery.disableAnimationsOf(context);
    if (!springy) {
      _c.value = target;
      return;
    }
    _c.animateWith(SpringSimulation(_spring, _c.value, target, _c.velocity));
  }

  @override
  Widget build(BuildContext context) {
    final pressed = expressiveN.value ? 0.92 : 0.97;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _to(pressed),
      onTapUp: (_) => _to(1.0),
      onTapCancel: () => _to(1.0),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) => Transform.scale(scale: _c.value, child: child),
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
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + 70 * math.min(index, 6)),
      curve: expressiveN.value ? Curves.easeOutBack : Curves.easeOutCubic,
      builder: (context, v, child) => Opacity(
        opacity: v.clamp(0.0, 1.0).toDouble(),
        child: Transform.translate(offset: Offset(0, 18 * (1 - v)), child: child),
      ),
      child: child,
    );
  }
}

// Fade, slide and a little spring-scale between screens.
Route<T> softRoute<T>(Widget page, {bool slide = true}) {
  return PageRouteBuilder<T>(
    transitionDuration: Duration(milliseconds: 340),
    reverseTransitionDuration: Duration(milliseconds: 260),
    pageBuilder: (context, animation, secondary) => page,
    transitionsBuilder: (context, animation, secondary, child) {
      if (MediaQuery.disableAnimationsOf(context)) return child;
      final fade = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      final pop = CurvedAnimation(
        parent: animation,
        curve: expressiveN.value ? Curves.easeOutBack : Curves.easeOutCubic,
      );
      final faded = FadeTransition(opacity: fade, child: child);
      if (!slide) return faded;
      return SlideTransition(
        position: Tween<Offset>(
          begin: Offset(0, 0.06),
          end: Offset.zero,
        ).animate(fade),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(pop),
          child: faded,
        ),
      );
    },
  );
}

// Small letter-spaced heading used on the edit screen.
Widget sectionTitle(String title) {
  return Padding(
    padding: EdgeInsets.only(top: 24, bottom: 10, left: 4),
    child: Text(
      title.toUpperCase(),
      style: TextStyle(
        color: cDim,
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
    padding: EdgeInsets.only(top: 28, bottom: 12, left: 4),
    child: Text(
      title,
      style: TextStyle(
        color: cInk,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

// ---------- app ----------

// False until the welcome (permissions) screen has been finished once.
bool gWelcomeDone = true;

// True while the good-morning screen is showing after an alarm is stopped.
bool gGreeting = false;
// Right after a stop, ignore "alarm ended" events so the greeting is not closed.
DateTime gIgnoreStopUntil = DateTime.fromMillisecondsSinceEpoch(0);

// ---------- bedtime reminders (plain notifications) ----------

final FlutterLocalNotificationsPlugin gNotes = FlutterLocalNotificationsPlugin();
bool gNotesReady = false;

Future<void> initNotifications() async {
  try {
    await gNotes.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    gNotesReady = true;
  } catch (_) {}
}


Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  await Alarm.init();
  await initNotifications();
  try {
    final prefs = await SharedPreferences.getInstance();
    themeModeN.value = (prefs.getInt('theme_mode') ?? 0).clamp(0, 2).toInt();
    dotMatrixN.value = prefs.getBool('dot_matrix') ?? true;
    sunriseN.value = prefs.getBool('sunrise_brightness') ?? true;
    splitAddN.value = prefs.getBool('split_add') ?? true;
    stopButtonN.value = prefs.getBool('stop_button') ?? false;
    dynamicN.value = prefs.getBool('dynamic_color') ?? false;
    gWelcomeDone = prefs.getBool('welcome_done') ?? false;
  } catch (_) {}
  runApp(WakeUpApp());
}

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

class WakeUpApp extends StatefulWidget {
  const WakeUpApp({super.key});

  @override
  State<WakeUpApp> createState() => _WakeUpAppState();
}

class _WakeUpAppState extends State<WakeUpApp> with WidgetsBindingObserver {
  StreamSubscription<dynamic>? _sub;
  bool _ringShown = false;

  void _restyle() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    themeModeN.addListener(_restyle);
    dotMatrixN.addListener(_restyle);
    sunriseN.addListener(_restyle);
    expressiveN.addListener(_restyle);
    dynamicN.addListener(_restyle);
    _sub = Alarm.ringing.listen(_onRinging);
  }

  @override
  void didChangePlatformBrightness() {
    if (themeModeN.value == 2) _restyle();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    themeModeN.removeListener(_restyle);
    dotMatrixN.removeListener(_restyle);
    sunriseN.removeListener(_restyle);
    expressiveN.removeListener(_restyle);
    dynamicN.removeListener(_restyle);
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
      if (_ringShown &&
          !gGreeting &&
          DateTime.now().isAfter(gIgnoreStopUntil)) {
        leaveAfterAlarm(nav);
      }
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
    final mode = themeModeN.value;
    final systemDark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    final isLight = mode == 1 || (mode == 2 && !systemDark);
    final dot = dotMatrixN.value;
    return DynamicColorBuilder(
      builder: (dynamic lightDynamic, dynamic darkDynamic) {
        gLight = isLight;
        gScheme = buildScheme(
          isLight,
          wallpaperScheme(
            isLight ? lightDynamic : darkDynamic,
            isLight ? Brightness.light : Brightness.dark,
          ),
        );
        return MaterialApp(
          title: kAppName,
          navigatorKey: navigatorKey,
          debugShowCheckedModeBanner: false,
          builder: (context, child) => m3e.M3ETheme(
            data: m3e.M3EThemeData.fromMaterial(Theme.of(context)).copyWith(
              // Hide the number bubble that pops up above a slider.
              sliderTheme: m3e.M3ESliderTheme.defaults.copyWith(
                valueIndicatorWidth: 0,
                valueIndicatorHeight: 0,
              ),
            ),
            child: StyleScope(
              light: gLight,
              dot: dot,
              expressive: expressiveN.value,
              wallpaper: dynamicN.value,
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: overlayFor(gLight),
                child: child ?? SizedBox.shrink(),
              ),
            ),
          ),
          theme: buildTheme(gScheme),
          home: gWelcomeDone ? AlarmListPage() : WelcomePage(),
        );
      },
    );
  }
}

// Material 3 type scale (display / headline / title / body / label).
const String kFont = 'RobotoFlex';
TextStyle _t(double size, double height, FontWeight w, [double ls = 0]) =>
    TextStyle(
      fontFamily: kFont,
      fontSize: size,
      height: height / size,
      fontWeight: w,
      letterSpacing: ls,
    );
TextTheme m3TextTheme() => TextTheme(
      displayLarge: _t(57, 64, FontWeight.w400, -0.25),
      displayMedium: _t(45, 52, FontWeight.w400),
      displaySmall: _t(36, 44, FontWeight.w400),
      headlineLarge: _t(32, 40, FontWeight.w400),
      headlineMedium: _t(28, 36, FontWeight.w400),
      headlineSmall: _t(24, 32, FontWeight.w400),
      titleLarge: _t(22, 28, FontWeight.w400),
      titleMedium: _t(16, 24, FontWeight.w500, 0.15),
      titleSmall: _t(14, 20, FontWeight.w500, 0.1),
      bodyLarge: _t(16, 24, FontWeight.w400, 0.5),
      bodyMedium: _t(14, 20, FontWeight.w400, 0.25),
      bodySmall: _t(12, 16, FontWeight.w400, 0.4),
      labelLarge: _t(14, 20, FontWeight.w500, 0.1),
      labelMedium: _t(12, 16, FontWeight.w500, 0.5),
      labelSmall: _t(11, 16, FontWeight.w500, 0.5),
    );

// One place for the look of every standard component.
ThemeData buildTheme(ColorScheme s) {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: s,
    fontFamily: kFont,
    textTheme: m3TextTheme(),
    scaffoldBackgroundColor: s.surface,
  );
  return base.copyWith(
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: StadiumBorder(),
        minimumSize: Size(64, 48),
        padding: EdgeInsets.symmetric(horizontal: 24),
        textStyle: TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: StadiumBorder(),
        minimumSize: Size(64, 44),
        padding: EdgeInsets.symmetric(horizontal: 20),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: StadiumBorder(),
        minimumSize: Size(64, 48),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: StadiumBorder(),
      side: BorderSide.none,
      backgroundColor: s.surfaceContainerHighest,
      selectedColor: s.primaryContainer,
      labelStyle: TextStyle(fontWeight: FontWeight.w600, color: s.onSurface),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: s.surfaceContainerHigh,
      contentPadding: EdgeInsets.symmetric(horizontal: 22, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide(color: s.primary, width: 2),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: s.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: s.surfaceContainerLow,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 24,
      trackGap: 6,
      thumbSize: WidgetStatePropertyAll<Size>(Size(4, 46)),
      trackShape: GappedSliderTrackShape(),
      thumbShape: HandleThumbShape(),
      activeTrackColor: s.primary,
      inactiveTrackColor: s.secondaryContainer,
      thumbColor: s.primary,
      overlayColor: Colors.transparent,
    ),
    switchTheme: SwitchThemeData(
      thumbIcon: WidgetStateProperty.resolveWith<Icon?>(
        (states) => Icon(
          states.contains(WidgetState.selected) ? Icons.check : Icons.close,
          size: 14,
        ),
      ),
    ),
  );
}

// ---------- main screen: next wakeup and the list of alarms ----------

class AlarmListPage extends StatefulWidget {
  const AlarmListPage({super.key});

  @override
  State<AlarmListPage> createState() => _AlarmListPageState();
}

class _AlarmListPageState extends State<AlarmListPage>
    with WidgetsBindingObserver {
  static const int testAlarmId = 2000000000;
  static const int daysAhead = 45; // how far ahead repeating alarms are scheduled
  static const int maxAlarms = 10;

  List<AlarmEntry> _alarms = [];
  bool _loaded = false;
  Timer? _tick;
  int _tab = 0; // 0 = alarms, 1 = settings
  List<String> _problems = []; // permissions that are switched off

  // Checks the permissions the phone lets us read; shown as a banner if any is off.
  Future<void> _checkProblems() async {
    final found = <String>[];
    try {
      if (!await Permission.notification.isGranted) found.add('Notifications');
      if (!await Permission.scheduleExactAlarm.isGranted) {
        found.add('Exact alarms');
      }
      if (!await Permission.systemAlertWindow.isGranted) {
        found.add('Show on top');
      }
    } catch (_) {}
    if (mounted && found.join() != _problems.join()) {
      setState(() => _problems = found);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkProblems();
  }

  Widget _problemBanner() {
    return Padding(
      padding: EdgeInsets.only(top: 16),
      child: Pressable(
        onTap: () async {
          await Navigator.of(context).push(
            softRoute<void>(WelcomePage(fromSettings: true)),
          );
          _checkProblems();
        },
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: gScheme.errorContainer,
            borderRadius: BorderRadius.circular(rad(24)),
          ),
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded,
                  color: gScheme.onErrorContainer),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Your alarm may not ring',
                      style: TextStyle(
                        color: gScheme.onErrorContainer,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      '${_problems.join(', ')} ${_problems.length == 1 ? 'is' : 'are'} off. Tap to fix.',
                      style: TextStyle(
                        color: gScheme.onErrorContainer,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: gScheme.onErrorContainer),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkProblems();
    _load();
    // Keep "Rings in ..." fresh.
    _tick = Timer.periodic(Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
      if (a.days.contains(when.weekday) &&
          when.millisecondsSinceEpoch != a.skipMs) {
        result.add(when);
      }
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
      final ups = _upcoming(a);
      for (final when in ups) {
        await Alarm.set(alarmSettings: _buildSettings(a, when));
      }
      await _cancelBedtimeOnly(a);
      await _scheduleBedtime(a, ups);
    }
    await _saveAll();
    if (mounted) setState(() {});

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
      // challenge | snooze minutes | label, read by the ringing screen
      payload:
          '${a.challenge}|${a.challenge == kChallengeNone ? a.snooze : 0}|${a.label}',
      volumeSettings: VolumeSettings.fade(
        volume: a.volume / 100,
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
      if (gNotesReady) {
        try {
          await gNotes.cancel(id: _idFor(a.slot, d));
        } catch (_) {}
      }
    }
  }

  Future<void> _cancelBedtimeOnly(AlarmEntry a) async {
    if (!gNotesReady) return;
    final now = DateTime.now();
    for (var i = 0; i <= daysAhead + 1; i++) {
      final d = DateTime(now.year, now.month, now.day + i);
      try {
        await gNotes.cancel(id: _idFor(a.slot, d));
      } catch (_) {}
    }
  }

  // One "time to wind down" notification before each upcoming ring.
  Future<void> _scheduleBedtime(AlarmEntry a, List<DateTime> rings) async {
    if (!a.bedtime || !gNotesReady) return;
    final lead = Duration(hours: a.sleepHours, minutes: 30);
    final clock = '${a.hour}:${two(a.minute)}';
    for (final when in rings) {
      final at = when.subtract(lead);
      if (!at.isAfter(DateTime.now())) continue;
      final details = const NotificationDetails(
        android: AndroidNotificationDetails(
          'bedtime',
          'Bedtime reminder',
          channelDescription: 'A gentle reminder to wind down before bed',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
      );
      Future<void> go(AndroidScheduleMode mode) => gNotes.zonedSchedule(
            id: _idFor(a.slot, when),
            title: 'Time to wind down for $clock',
            body: '${a.sleepHours} h of sleep and your gentle wake-up is waiting.',
            scheduledDate: tz.TZDateTime.from(at, tz.UTC),
            notificationDetails: details,
            androidScheduleMode: mode,
          );
      try {
        await go(AndroidScheduleMode.exactAllowWhileIdle);
      } catch (_) {
        try {
          await go(AndroidScheduleMode.inexactAllowWhileIdle);
        } catch (_) {}
      }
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
      await _scheduleBedtime(a, up);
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
    // "Display over other apps": lets the alarm open on top of the lock screen
    // and other apps on newer phones. Asked once; Settings can ask again.
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('overlay_asked') != true &&
          !await Permission.systemAlertWindow.isGranted) {
        await prefs.setBool('overlay_asked', true);
        await Permission.systemAlertWindow.request();
      }
    } catch (_) {}
    if (await Permission.scheduleExactAlarm.isDenied) {
      await Permission.scheduleExactAlarm.request();
    }
  }

  // ---------- user actions ----------

  Future<void> _toggle(AlarmEntry a, bool on) async {
    HapticFeedback.selectionClick();
    // Flip the switch straight away, then do the slow work.
    setState(() => a.enabled = on);
    if (on) await _requestPermissions();
    await _applyEntry(a);
    if (mounted) setState(() {});
  }

  bool _isSkipped(AlarmEntry a) =>
      a.enabled &&
      a.days.isNotEmpty &&
      a.skipMs != null &&
      a.skipMs! > DateTime.now().millisecondsSinceEpoch;

  // Long-press an alarm: skip its next ring (or bring it back).
  Future<void> _toggleSkip(AlarmEntry a) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!a.enabled || a.days.isEmpty) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('Skip works for repeating alarms that are on'),
        ));
      return;
    }
    HapticFeedback.mediumImpact();
    final wasSkipped = _isSkipped(a);
    a.skipMs = null;
    var msg = 'Next ring is back on';
    if (!wasSkipped) {
      final up = _upcoming(a);
      if (up.isEmpty) return;
      a.skipMs = up.first.millisecondsSinceEpoch;
      msg = 'Skipping ${dayWord(up.first).toLowerCase()} '
          '${two(a.hour)}:${two(a.minute)}';
    }
    await _applyEntry(a);
    if (!mounted) return;
    setState(() {});
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        action: wasSkipped
            ? null
            : SnackBarAction(label: 'Undo', onPressed: () => _toggleSkip(a)),
      ));
  }

  Future<void> _openEditor(AlarmEntry? existing) async {
    if (_tab != 0) setState(() => _tab = 0);
    if (existing == null && _alarms.length >= maxAlarms) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('You can have up to 10 alarms')),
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

  // ---------- backup and restore ----------

  String _backupJson() {
    final data = {
      'app': 'daylight',
      'version': 1,
      'alarms': _alarms.map((a) => a.toJson()).toList(),
      'settings': {
        'theme_mode': themeModeN.value,
        'dot_matrix': dotMatrixN.value,
        'sunrise_brightness': sunriseN.value,
        'split_add': splitAddN.value,
        'stop_button': stopButtonN.value,
        'dynamic_color': dynamicN.value,
      },
    };
    return jsonEncode(data);
  }

  void _say(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  // Save the backup as a file (pick Downloads, Drive, ...).
  Future<void> _backupFile() async {
    try {
      final bytes = Uint8List.fromList(utf8.encode(_backupJson()));
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save backup',
        fileName: 'daylight-backup.json',
        bytes: bytes,
      );
      if (saved != null) _say('Backup saved.');
    } catch (_) {
      _say('Could not save the file. Try "Copy backup as text" instead.');
    }
  }

  Future<void> _restoreFile() async {
    String? text;
    try {
      final file = await FilePicker.pickFile();
      if (file == null) return;
      text = utf8.decode(await file.readAsBytes());
    } catch (_) {
      _say('Could not read that file.');
      return;
    }
    await _restoreFrom(text);
  }

  Future<void> _backup() async {
    final messenger = ScaffoldMessenger.of(context);
    final text = _backupJson();
    await Clipboard.setData(ClipboardData(text: text));
    // Also offer the share sheet (Drive, Keep, email, ...).
    try {
      await AndroidIntent(
        action: 'action_send',
        type: 'text/plain',
        arguments: <String, dynamic>{'android.intent.extra.TEXT': text},
      ).launchChooser('Save backup');
    } catch (_) {}
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text('Backup copied. Keep it somewhere safe.'),
      ));
  }

  Future<void> _restore() async {
    final clip = await Clipboard.getData('text/plain');
    await _restoreFrom(clip?.text ?? '');
  }

  Future<void> _restoreFrom(String text) async {
    void say(String m) => _say(m);
    Map<String, dynamic>? data;
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic> && decoded['app'] == 'daylight') {
        data = decoded;
      }
    } catch (_) {}
    if (data == null) {
      say('That is not a Daylight backup.');
      return;
    }

    final restored = <AlarmEntry>[];
    final usedSlots = <int>{};
    try {
      for (final item in (data['alarms'] as List? ?? [])) {
        final a = AlarmEntry.fromJson(item as Map<String, dynamic>);
        if (a.slot < 0 || a.slot > 99 || !usedSlots.add(a.slot)) continue;
        a.hour = a.hour.clamp(0, 23).toInt();
        a.minute = a.minute.clamp(0, 59).toInt();
        a.sound = a.sound.clamp(0, kSounds.length - 1).toInt();
        a.days = a.days.where((d) => d >= 1 && d <= 7).toSet();
        a.skipMs = null;
        restored.add(a);
        if (restored.length >= maxAlarms) break;
      }
    } catch (_) {
      say('That backup looks damaged and was not restored.');
      return;
    }
    if (!mounted) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Restore backup?'),
        content: Text(
          'This replaces your ${_alarms.length} current alarm(s) with '
          '${restored.length} from the backup, and restores your settings.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Restore'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    for (final a in _alarms) {
      await _cancelEntry(a);
    }
    _alarms = restored;
    for (final a in _alarms) {
      if (a.enabled && a.days.isEmpty && _nextRing(a) == null) {
        a.enabled = false;
        a.onceAtMs = null;
      }
      await _applyEntry(a);
    }
    await _saveAll();

    final st = data['settings'];
    if (st is Map) {
      if (st['theme_mode'] is int) {
        await setThemeMode((st['theme_mode'] as int).clamp(0, 2).toInt());
      }
      if (st['dot_matrix'] is bool) await setDotMatrix(st['dot_matrix'] as bool);
      if (st['sunrise_brightness'] is bool) {
        await setSunrise(st['sunrise_brightness'] as bool);
      }
      if (st['split_add'] is bool) await setSplitAdd(st['split_add'] as bool);
      if (st['stop_button'] is bool) {
        await setStopButton(st['stop_button'] as bool);
      }
      if (st['dynamic_color'] is bool) {
        await setDynamic(st['dynamic_color'] as bool);
      }
    }
    if (mounted) setState(() {});
    say('Restored ${_alarms.length} alarm(s).');
  }

  Future<void> _testRing(int challenge) async {
    await _requestPermissions();
    final base = _alarms.isNotEmpty ? _alarms.first.copy() : AlarmEntry(slot: 0);
    base.challenge = challenge;
    final when = DateTime.now().add(Duration(minutes: 1));
    await Alarm.set(
      alarmSettings: _buildSettings(
        base,
        when,
        id: testAlarmId,
        fade: Duration(seconds: 20),
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Test alarm will ring in 1 minute')),
    );
  }

  void _showTestSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Test ring in 1 minute',
                style: TextStyle(
                  color: cInk,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'Choose how the test alarm is stopped.',
                style: TextStyle(color: cDim, fontSize: 14),
              ),
              SizedBox(height: 16),
              for (final c in [kChallengeNone, kChallengeMath, kChallengeShake])
                Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Pressable(
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _testRing(c);
                    },
                    child: Container(
                      padding: EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: cGlass,
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: cAccentSoft,
                            ),
                            child: Icon(
                              c == kChallengeNone ? Icons.swipe : challengeIcon(c),
                              color: cOnAccentSoft,
                            ),
                          ),
                          SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              c == kChallengeNone
                                  ? 'Plain: slide to stop'
                                  : '${challengeLabel(c)} challenge',
                              style: TextStyle(
                                color: cInk,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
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
        padding: EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cLowest,
          borderRadius: BorderRadius.circular(rad(22)),
        ),
        child: Stack(
          children: [
            Positioned(
              right: 0,
              bottom: 0,
              child: Icon(icon, size: 34, color: cFaint),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: cDim,
                    fontSize: 11,
                    letterSpacing: 1.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: cInk,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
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
        padding: EdgeInsets.all(24),
        decoration: glass(radius: 32),
        child: Row(
          children: [
            Icon(Icons.alarm_off_outlined, color: cDim),
            SizedBox(width: 12),
            Text(
              'No upcoming alarm',
              style: TextStyle(color: cDim, fontSize: 16),
            ),
          ],
        ),
      );
    }
    final a = next.alarm;
    final big = Radius.circular(rad(34));
    return Container(
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cAccentSoft,
        // One softer corner makes the hero card feel less boxy.
        borderRadius: BorderRadius.only(
          topLeft: big,
          topRight: big,
          bottomLeft: big,
          bottomRight: Radius.circular(rad(14)),
        ),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dayWord(next.when),
                      style: TextStyle(
                        color: cOnAccentSoft,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      ringsIn(next.when),
                      style: TextStyle(
                        color: cOnAccentSoft.withValues(alpha: 0.8),
                        fontSize: 15,
                      ),
                    ),
                    if (a.challenge != kChallengeNone) ...[
                      SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            challengeIcon(a.challenge),
                            size: 16,
                            color: cOnAccentSoft.withValues(alpha: 0.8),
                          ),
                          SizedBox(width: 5),
                          Text(
                            '${challengeLabel(a.challenge)} challenge',
                            style: TextStyle(
                              color: cOnAccentSoft.withValues(alpha: 0.8),
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Text(
                '${two(a.hour)}:${two(a.minute)}',
                style: TextStyle(
                  color: cOnAccentSoft,
                  fontSize: 56,
                  height: 1.0,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _infoTile('SOUND', soundOf(a).label, soundOf(a).icon, a),
              ),
              SizedBox(width: 10),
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
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: cFaint,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: cDim),
          SizedBox(width: 5),
          Text(text, style: TextStyle(color: cDim, fontSize: 12.5)),
        ],
      ),
    );
  }

  Widget _alarmCard(AlarmEntry a, int index, int count) {
    final active = _isActive(a);
    return Padding(
      padding: EdgeInsets.only(bottom: expressiveN.value ? 3 : 10),
      child: Pressable(
        onTap: () => _openEditor(a),
        onLongPress: () => _toggleSkip(a),
        child: AnimatedContainer(
          duration: Duration(milliseconds: 250),
          padding: EdgeInsets.fromLTRB(22, 18, 14, 18),
          decoration: BoxDecoration(
            color: active ? cGlass : gScheme.surfaceContainerLow,
            borderRadius: groupShape(index, count),
          ),
          child: AnimatedOpacity(
            duration: Duration(milliseconds: 250),
            opacity: active ? 1 : 0.6,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${two(a.hour)}:${two(a.minute)}',
                        style: TextStyle(
                          color: cInk,
                          fontSize: 48,
                          height: 1.05,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (a.label.isNotEmpty)
                        Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Text(
                            a.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: cInk,
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _chip(Icons.event_repeat, repeatSummary(a.days)),
                          _chip(soundOf(a).icon, soundOf(a).label),
                          _chip(Icons.timer_outlined, '${a.fade} min'),
                          if (_isSkipped(a)) _chip(Icons.skip_next, 'Skipping next'),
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
                m3e.M3ESwitch(value: active, onChanged: (v) => _toggle(a, v)),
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
      padding: EdgeInsets.symmetric(vertical: 36, horizontal: 24),
      decoration: glass(radius: 32),
      child: Column(
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: ShapeDecoration(
              color: cAccentSoft,
              shape: StarBorder(
                points: 9,
                innerRadiusRatio: 0.86,
                pointRounding: 0.5,
                valleyRounding: 0.4,
              ),
            ),
            child: Icon(Icons.wb_twilight, size: 44, color: cOnAccentSoft),
          ),
          SizedBox(height: 18),
          Text(
            'No alarms yet',
            style: TextStyle(
              color: cInk,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Set your first gentle wake-up.',
            textAlign: TextAlign.center,
            style: TextStyle(color: cDim, fontSize: 15),
          ),
          SizedBox(height: 18),
          m3e.M3EButton.icon(
            size: m3e.M3EButtonSize.md,
            onPressed: () => _openEditor(null),
            icon: Icon(Icons.add),
            label: Text('Add alarm'),
          ),
        ],
      ),
    );
  }

  // ---------- floating toolbar: Alarms, +, Settings ----------

  Widget _navItem(IconData icon, String label, int tab) {
    final on = _tab == tab;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      child: Pressable(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _tab = tab);
        },
        child: AnimatedContainer(
          duration: Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: on ? cAccentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(26),
          ),
          child: AnimatedSize(
            duration: Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 22, color: on ? cOnAccentSoft : cDim),
                if (on) ...[
                  SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: cOnAccentSoft,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _addButton() {
    return Semantics(
      button: true,
      label: 'Add alarm',
      child: Pressable(
        onTap: () {
          HapticFeedback.lightImpact();
          _openEditor(null);
        },
        child: Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            color: cAccent,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Icon(Icons.add, size: 30, color: cOnAccent),
        ),
      ),
    );
  }

  Widget _bottomBar() {
    final split = splitAddN.value;
    final bar = Container(
      padding: EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: cBar,
        borderRadius: BorderRadius.circular(40),
        boxShadow: [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _navItem(Icons.alarm, 'Alarms', 0),
          SizedBox(width: 8),
          if (!split) ...[_addButton(), SizedBox(width: 8)],
          _navItem(Icons.settings_outlined, 'Settings', 1),
        ],
      ),
    );
    if (!split) return bar;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        bar,
        SizedBox(width: 12),
        _addButton(),
      ],
    );
  }

  Widget _alarmsView(List<AlarmEntry> sorted, _NextRing? next, String nextKey) {
    return ListView(
      key: ValueKey<String>('alarms-tab'),
      padding: EdgeInsets.fromLTRB(20, 0, 20, 130),
      children: [
        SizedBox(height: 40),
        Align(
          alignment: Alignment.centerLeft,
          child: pageTitle('ALARMS', 'Alarms', 190),
        ),
        if (_problems.isNotEmpty && gWelcomeDone) _problemBanner(),
        heading('Next wakeup'),
        AnimatedSwitcher(
          duration: Duration(milliseconds: 350),
          child: KeyedSubtree(
            key: ValueKey<String>(nextKey),
            child: _nextCard(next),
          ),
        ),
        heading('All alarms'),
        if (!_loaded)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: m3e.M3ELoadingIndicator()),
          ),
        if (_loaded && sorted.isEmpty) _emptyState(),
        for (var i = 0; i < sorted.length; i++)
          Entrance(
            key: ValueKey<String>('alarm-${sorted[i].slot}'),
            index: i,
            child: _alarmCard(sorted[i], i, sorted.length),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    StyleScope.watch(context);
    final sorted = [..._alarms]
      ..sort((a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute));
    final next = _nextAlarm();
    final nextKey = next == null
        ? 'none'
        : '${next.alarm.slot}-${next.when.millisecondsSinceEpoch}';
    return Scaffold(
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: ValueListenableBuilder<bool>(
        valueListenable: splitAddN,
        builder: (context, _, __) => _bottomBar(),
      ),
      body: Container(
        decoration: cBackground,
        child: SafeArea(
          child: constrained(
            AnimatedSwitcher(
              duration: Duration(milliseconds: 250),
              child: _tab == 0
                  ? _alarmsView(sorted, next, nextKey)
                  : SettingsView(
                      key: ValueKey<String>('settings-tab'),
                      onTest: _showTestSheet,
                      onBackup: _backup,
                      onRestore: _restore,
                      onBackupFile: _backupFile,
                      onRestoreFile: _restoreFile,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------- settings ----------

// Big page title: dot-matrix or plain text, depending on the setting.
Widget pageTitle(String dotText, String plainText, double dotWidth) {
  if (dotMatrixN.value) {
    return SizedBox(width: dotWidth, child: ClockText(text: dotText));
  }
  return Text(
    plainText,
    style: TextStyle(
      color: cInk,
      fontSize: 40,
      height: 1.1,
      fontWeight: FontWeight.w700,
    ),
  );
}

class SettingsView extends StatelessWidget {
  final VoidCallback onTest;
  final VoidCallback onBackup;
  final VoidCallback onRestore;
  final VoidCallback onBackupFile;
  final VoidCallback onRestoreFile;
  const SettingsView({
    super.key,
    required this.onTest,
    required this.onBackup,
    required this.onRestore,
    required this.onBackupFile,
    required this.onRestoreFile,
  });

  static final Future<PackageInfo> _info = PackageInfo.fromPlatform();

  // A tappable card that opens to show a group of settings.
  Widget _section(
      IconData icon, String title, String subtitle, List<Widget> items) {
    return Padding(
      padding: EdgeInsets.only(bottom: 12),
      child: CollapsibleCard(
        icon: icon,
        title: title,
        subtitle: subtitle,
        child: _group(items),
      ),
    );
  }

  // A column of tonal cards: big corners outside, small ones in between.
  Widget _group(List<Widget> items) {
    return Column(
      children: [
        for (var i = 0; i < items.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: i == items.length - 1 ? 0 : 3),
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cGlass,
                borderRadius: groupShape(i, items.length),
              ),
              child: items[i],
            ),
          ),
      ],
    );
  }

  // Icon, title and a short explanation, with an optional widget on the right.
  Widget _row(IconData icon, String title, String subtitle, [Widget? trailing]) {
    return Row(
      children: [
        Icon(icon, color: cDim),
        SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: cInk,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(color: cDim, fontSize: 13, height: 1.35),
              ),
            ],
          ),
        ),
        if (trailing != null) ...[SizedBox(width: 8), trailing],
      ],
    );
  }

  Widget _switchRow(
    IconData icon,
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    return _row(
      icon,
      title,
      subtitle,
      m3e.M3ESwitch(
        value: value,
        onChanged: (v) {
          HapticFeedback.selectionClick();
          onChanged(v);
        },
      ),
    );
  }

  // Rebuild whenever one of the settings changes, so the switches follow.
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        splitAddN,
        stopButtonN,
        sunriseN,
        dotMatrixN,
        themeModeN,
        dynamicN,
      ]),
      builder: (context, _) => _content(context),
    );
  }

  Widget _content(BuildContext context) {
    StyleScope.watch(context);
    return ListView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 130),
      children: [
        SizedBox(height: 40),
        Align(
          alignment: Alignment.centerLeft,
          child: pageTitle('SETTINGS', 'Settings', 250),
        ),
        SizedBox(height: 20),

        // 2. Colours.
        _section(Icons.palette_outlined, 'Appearance',
            'Theme and colours', [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Theme',
                style: TextStyle(
                  color: cInk,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: m3e.M3ESegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: [
                    m3e.M3ESegment<int>(
                      value: 0,
                      icon: Icon(Icons.dark_mode_outlined),
                      label: 'Dark',
                    ),
                    m3e.M3ESegment<int>(
                      value: 1,
                      icon: Icon(Icons.light_mode_outlined),
                      label: 'Light',
                    ),
                    m3e.M3ESegment<int>(
                      value: 2,
                      icon: Icon(Icons.brightness_auto_outlined),
                      label: 'Auto',
                    ),
                  ],
                  selected: {themeModeN.value},
                  onSelectionChanged: (v) {
                    HapticFeedback.selectionClick();
                    setThemeMode(v.first);
                  },
                ),
              ),
            ],
          ),
          _switchRow(
            Icons.palette_outlined,
            'Wallpaper colours',
            'Match your phone (Android 12+). Off keeps Daylight colours.',
            dynamicN.value,
            setDynamic,
          ),
        ]),

        // 3. Look and feel.
        _section(Icons.auto_awesome_outlined, 'Style',
            'Clock digits and brightness', [
          _switchRow(
            Icons.grid_on,
            'Dot-matrix numbers',
            'Dotted clock digits. Off shows plain text.',
            dotMatrixN.value,
            setDotMatrix,
          ),
          _switchRow(
            Icons.touch_app_outlined,
            'Stop with a button',
            'Tap a Stop button on the alarm screen instead of sliding.',
            stopButtonN.value,
            setStopButton,
          ),
          _switchRow(
            Icons.add_circle_outline,
            'Separate add button',
            'Shows the add button next to the bottom bar instead of inside it.',
            splitAddN.value,
            setSplitAdd,
          ),
          _switchRow(
            Icons.wb_twilight,
            'Sunrise brightness',
            'The alarm screen starts dim and brightens with the sound.',
            sunriseN.value,
            setSunrise,
          ),
        ]),

        // 1. The things that decide whether the alarm actually rings.
        _section(Icons.alarm_on_outlined, 'Alarm reliability',
            'Permissions, battery and a test ring', [
          PermissionTile(
            icon: Icons.notifications_outlined,
            title: 'Notifications',
            needText: 'Needed to show the alarm and its Stop button.',
            permission: Permission.notification,
          ),
          PermissionTile(
            icon: Icons.alarm_on_outlined,
            title: 'Exact alarms',
            needText: 'Needed so the alarm rings at the exact minute.',
            permission: Permission.scheduleExactAlarm,
          ),
          PermissionTile(
            icon: Icons.layers_outlined,
            title: 'Show on top of other apps',
            needText: 'Lets the alarm open over your lock screen and other apps.',
            permission: Permission.systemAlertWindow,
          ),
          _row(
            Icons.battery_charging_full,
            'Battery: Unrestricted',
            'Samsung and some other phones put apps to sleep. Open the app '
                'settings, tap Battery and choose Unrestricted. On Android 14 '
                'or newer, also allow full-screen notifications there.',
            m3e.M3EButton.tonal(
              onPressed: () => openAppSettings(),
              child: Text('Open'),
            ),
          ),
          Pressable(
            onTap: () => Navigator.of(context).push(
              softRoute(WelcomePage(fromSettings: true)),
            ),
            child: _row(
              Icons.checklist_rounded,
              'Permission setup',
              'Go through every permission the alarm needs, with the reason for each.',
              Icon(Icons.chevron_right, color: cDim),
            ),
          ),
          Pressable(
            onTap: onTest,
            child: _row(
              Icons.play_circle_outline,
              'Test ring in 1 minute',
              'Check that everything works: plain, math or shake alarm.',
              Icon(Icons.chevron_right, color: cDim),
            ),
          ),
        ]),

        // 4. Backup.
        _section(Icons.backup_outlined, 'Backup',
            'Save or restore your alarms', [
          Pressable(
            onTap: onBackupFile,
            child: _row(
              Icons.save_alt_outlined,
              'Save backup file',
              'Saves your alarms and settings to a file you choose.',
              Icon(Icons.chevron_right, color: cDim),
            ),
          ),
          Pressable(
            onTap: onRestoreFile,
            child: _row(
              Icons.folder_open_outlined,
              'Restore from file',
              'Pick a Daylight backup file.',
              Icon(Icons.chevron_right, color: cDim),
            ),
          ),
          Pressable(
            onTap: onBackup,
            child: _row(
              Icons.copy_outlined,
              'Copy backup as text',
              'Copies the backup so you can paste it into a note.',
              Icon(Icons.chevron_right, color: cDim),
            ),
          ),
          Pressable(
            onTap: onRestore,
            child: _row(
              Icons.paste_outlined,
              'Restore from copied text',
              'Copy your backup text first, then tap here.',
              Icon(Icons.chevron_right, color: cDim),
            ),
          ),
        ]),

        // 5. About.
        _section(Icons.info_outline, 'About',
            'Privacy', [
          _row(
            Icons.lock_outline,
            'Private and offline',
            '$kAppName works without internet. Your alarms and settings stay '
                'on this phone. No accounts, no ads, no tracking.',
          ),
          _row(
            Icons.skip_next_outlined,
            'Tip: skip one day',
            'Press and hold a repeating alarm to skip only its next ring.',
          ),
          FutureBuilder<PackageInfo>(
            future: _info,
            builder: (context, snap) => _row(
              Icons.tag,
              'Version',
              snap.hasData
                  ? '${snap.data!.version} (build ${snap.data!.buildNumber})'
                  : (snap.hasError ? 'Unknown' : '...'),
            ),
          ),
        ]),
      ],
    );
  }
}

// A settings category: tap the header to open or close it.
class CollapsibleCard extends StatefulWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;
  const CollapsibleCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  @override
  State<CollapsibleCard> createState() => _CollapsibleCardState();
}

class _CollapsibleCardState extends State<CollapsibleCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    StyleScope.watch(context);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: cGlass,
        borderRadius: BorderRadius.circular(rad(28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Pressable(
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _open = !_open);
            },
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: cAccentSoft,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(widget.icon, color: cOnAccentSoft),
                  ),
                  SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: TextStyle(
                            color: cInk,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          widget.subtitle,
                          style: TextStyle(color: cDim, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: Duration(milliseconds: 250),
                    curve: Curves.easeOutCubic,
                    child: Icon(Icons.expand_more, color: cDim),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _open
                ? Padding(
                    padding: EdgeInsets.fromLTRB(8, 0, 8, 8),
                    child: widget.child,
                  )
                : SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

// One permission with its current state and an Allow button.
class PermissionTile extends StatefulWidget {
  final IconData icon;
  final String title;
  final String needText;
  final Permission permission;
  const PermissionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.needText,
    required this.permission,
  });

  @override
  State<PermissionTile> createState() => _PermissionTileState();
}

class _PermissionTileState extends State<PermissionTile>
    with WidgetsBindingObserver {
  bool? _granted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    try {
      final g = await widget.permission.isGranted;
      if (mounted) setState(() => _granted = g);
    } catch (_) {}
  }

  Future<void> _ask() async {
    try {
      final st = await widget.permission.request();
      if (st.isPermanentlyDenied) await openAppSettings();
    } catch (_) {}
    _check();
  }

  @override
  Widget build(BuildContext context) {
    StyleScope.watch(context);
    final ok = _granted == true;
    return Row(
      children: [
        Icon(widget.icon, color: cDim),
        SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                style: TextStyle(
                  color: cInk,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: 2),
              Text(
                ok ? 'Allowed' : widget.needText,
                style: TextStyle(color: cDim, fontSize: 13, height: 1.35),
              ),
            ],
          ),
        ),
        SizedBox(width: 8),
        if (ok)
          Icon(Icons.check_circle, color: cAccent)
        else
          m3e.M3EButton.tonal(onPressed: _ask, child: Text('Allow')),
      ],
    );
  }
}


// ---------- welcome: permission setup ----------

Future<void> openFullScreenSettings() async {
  try {
    await AndroidIntent(
      action: 'android.settings.MANAGE_APP_USE_FULL_SCREEN_INTENT',
      data: 'package:com.daylight.app',
    ).launch();
  } catch (_) {
    await openAppSettings(); // older phones: the normal app page
  }
}

class _WelcomeStep {
  final String key;
  final IconData icon;
  final String title;
  final String why;
  final String hint;
  final Permission? permission; // null = we cannot read its state
  final Future<void> Function() open;
  const _WelcomeStep({
    required this.key,
    required this.icon,
    required this.title,
    required this.why,
    required this.hint,
    required this.permission,
    required this.open,
  });
}

class WelcomePage extends StatefulWidget {
  final bool fromSettings;
  const WelcomePage({super.key, this.fromSettings = false});

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage>
    with WidgetsBindingObserver {
  final Map<String, bool> _done = {};

  late final List<_WelcomeStep> _steps = [
    _WelcomeStep(
      key: 'notif',
      icon: Icons.notifications_outlined,
      title: 'Notifications',
      why: 'The alarm shows as a notification with a Stop button. '
          'Without it, Android can silence the alarm.',
      hint: '',
      permission: Permission.notification,
      open: () async {
        final st = await Permission.notification.request();
        if (st.isPermanentlyDenied) await openAppSettings();
      },
    ),
    _WelcomeStep(
      key: 'exact',
      icon: Icons.alarm_on_outlined,
      title: 'Exact alarms',
      why: 'So the alarm rings at the exact minute you set, '
          'not a few minutes late.',
      hint: 'Turn on "Allow setting alarms and reminders" for Daylight.',
      permission: Permission.scheduleExactAlarm,
      open: () async {
        final st = await Permission.scheduleExactAlarm.request();
        if (st.isPermanentlyDenied) await openAppSettings();
      },
    ),
    _WelcomeStep(
      key: 'overlay',
      icon: Icons.layers_outlined,
      title: 'Show on top of other apps',
      why: 'Lets the alarm screen open by itself over your lock screen '
          'and over other apps.',
      hint: 'Find Daylight in the list and switch it on.',
      permission: Permission.systemAlertWindow,
      open: () async {
        await Permission.systemAlertWindow.request();
      },
    ),
    _WelcomeStep(
      key: 'fsi',
      icon: Icons.fullscreen,
      title: 'Full-screen notifications',
      why: 'This is what lights up the screen when the alarm rings at '
          'night. Without it the phone rings but the screen stays off.',
      hint: 'Switch Daylight on. If the page does not open, look under '
          'Settings, Apps, Special access, Full screen notifications.',
      permission: null,
      open: openFullScreenSettings,
    ),
    _WelcomeStep(
      key: 'battery',
      icon: Icons.battery_charging_full,
      title: 'Battery: Unrestricted',
      why: 'Phones put unused apps to sleep to save battery, which can '
          'stop an alarm from ringing at all.',
      hint: 'Tap Battery, then choose Unrestricted.',
      permission: null,
      open: () async {
        await openAppSettings();
      },
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  // Permissions we can read are checked live; the others remember the
  // "Done" tap.
  Future<void> _refresh() async {
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (_) {}
    for (final st in _steps) {
      var ok = false;
      try {
        if (st.permission != null) {
          ok = await st.permission!.isGranted;
        } else {
          ok = prefs?.getBool('welcome_${st.key}') ?? false;
        }
      } catch (_) {}
      _done[st.key] = ok;
    }
    if (mounted) setState(() {});
  }

  Future<void> _markDone(_WelcomeStep st, bool value) async {
    HapticFeedback.selectionClick();
    setState(() => _done[st.key] = value);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('welcome_${st.key}', value);
    } catch (_) {}
  }

  Future<void> _finish() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('welcome_done', true);
    } catch (_) {}
    gWelcomeDone = true;
    if (!mounted) return;
    if (widget.fromSettings) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushReplacement(softRoute(AlarmListPage()));
    }
  }

  Widget _card(_WelcomeStep st) {
    final ok = _done[st.key] == true;
    final manual = st.permission == null;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cGlass,
        borderRadius: BorderRadius.circular(rad(24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: cAccentSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(st.icon, color: cOnAccentSoft),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Text(
                  st.title,
                  style: TextStyle(
                    color: cInk,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (ok) Icon(Icons.check_circle, color: cAccent),
            ],
          ),
          SizedBox(height: 10),
          Text(
            st.why,
            style: TextStyle(color: cInk, fontSize: 14, height: 1.4),
          ),
          if (!ok && st.hint.isNotEmpty) ...[
            SizedBox(height: 6),
            Text(
              st.hint,
              style: TextStyle(color: cDim, fontSize: 13, height: 1.4),
            ),
          ],
          if (!ok) ...[
            SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                m3e.M3EButton.tonal(
                  onPressed: () async {
                    await st.open();
                    _refresh();
                  },
                  child: Text(manual ? 'Open settings' : 'Allow'),
                ),
                if (manual)
                  m3e.M3EButton.text(
                    onPressed: () => _markDone(st, true),
                    child: Text("I've done this"),
                  ),
              ],
            ),
          ] else if (manual)
            Align(
              alignment: Alignment.centerLeft,
              child: m3e.M3EButton.text(
                onPressed: () => _markDone(st, false),
                child: Text('Undo'),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    StyleScope.watch(context);
    final all = _steps.every((st) => _done[st.key] == true);
    return Scaffold(
      body: Container(
        decoration: cBackground,
        child: SafeArea(
          child: constrained(Column(
            children: [
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(20, 24, 20, 12),
                  children: [
                    if (widget.fromSettings)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: m3e.M3EButton.icon(
                          style: m3e.M3EButtonStyle.text,
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(Icons.arrow_back),
                          label: Text('Back'),
                        ),
                      ),
                    SizedBox(height: widget.fromSettings ? 8 : 24),
                    Text(
                      widget.fromSettings ? 'Permission setup' : 'Welcome to $kAppName',
                      style: TextStyle(
                        color: cInk,
                        fontSize: 32,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 10),
                    Text(
                      'A gentle alarm only works if your phone lets it ring '
                      'and wake the screen. Go through these steps once. '
                      'Nothing leaves your phone.',
                      style: TextStyle(color: cDim, fontSize: 15, height: 1.45),
                    ),
                    SizedBox(height: 20),
                    for (final st in _steps) ...[
                      _card(st),
                      SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: SizedBox(
                  width: double.infinity,
                  child: m3e.M3EButton.filled(
                    size: m3e.M3EButtonSize.lg,
                    onPressed: _finish,
                    child: Text(all ? 'All set, continue' : 'Skip for now'),
                  ),
                ),
              ),
            ],
          )),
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
  late int _volume = widget.entry.volume;
  final ValueNotifier<int> _sheetTick = ValueNotifier<int>(0);
  late int _fade = widget.entry.fade;
  late int _challenge = widget.entry.challenge;
  late int _snooze = widget.entry.snooze;
  late bool _bedtime = widget.entry.bedtime;
  late int _sleepHours = widget.entry.sleepHours;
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
    _fadeTimer?.cancel();
    _labelCtl.dispose();
    _sheetTick.dispose();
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
    e.volume = _volume;
    e.fade = _fade;
    e.challenge = _challenge;
    e.snooze = _snooze;
    e.bedtime = _bedtime;
    e.sleepHours = _sleepHours;
    e.label = _labelCtl.text.trim();
    return e;
  }

  Future<void> _stopPreview() async {
    _previewTimer?.cancel();
    try {
      await _player.stop();
    } catch (_) {}
    if (mounted) setState(() => _previewing = null);
    if (mounted) _sheetTick.value++;
  }

  // Preview of the fade-in: the chosen sound rising from silence in 15 seconds.
  bool _fadePreviewing = false;
  Timer? _fadeTimer;

  String get _bedtimeAt {
    final t = DateTime(2000, 1, 1, _hour, _minute)
        .subtract(Duration(hours: _sleepHours, minutes: 30));
    return '${two(t.hour)}:${two(t.minute)}';
  }

  Future<void> _stopFadePreview() async {
    _fadeTimer?.cancel();
    try {
      await _player.stop();
      await _player.setVolume(1.0);
    } catch (_) {}
    if (mounted) setState(() => _fadePreviewing = false);
  }

  Future<void> _toggleFadePreview() async {
    HapticFeedback.selectionClick();
    if (_fadePreviewing) {
      await _stopFadePreview();
      return;
    }
    await _stopPreview();
    try {
      await _player.stop();
      await _player.setReleaseMode(ReleaseMode.loop);
      await _player.setVolume(0.0);
      await _player.play(
        AssetSource(kSounds[_sound].asset.replaceFirst('assets/', '')),
      );
      if (!mounted) return;
      setState(() => _fadePreviewing = true);
      final start = DateTime.now();
      _fadeTimer?.cancel();
      _fadeTimer = Timer.periodic(Duration(milliseconds: 200), (t) {
        final f = DateTime.now().difference(start).inMilliseconds / 15000;
        if (f >= 1) {
          t.cancel();
          _player.setVolume(_volume / 100);
          Future.delayed(Duration(seconds: 3), () {
            if (mounted && _fadePreviewing) _stopFadePreview();
          });
          return;
        }
        _player.setVolume(_volume / 100 * f * f); // starts very gently
      });
    } catch (_) {
      if (mounted) setState(() => _fadePreviewing = false);
    }
  }

  Future<void> _togglePreview(int i) async {
    HapticFeedback.selectionClick();
    _previewTimer?.cancel();
    if (_fadePreviewing) await _stopFadePreview();
    if (_previewing == i) {
      await _stopPreview();
      return;
    }
    try {
      await _player.stop();
      await _player.setVolume(_volume / 100);
      await _player.setReleaseMode(ReleaseMode.loop);
      // AssetSource paths are relative to the assets/ folder.
      await _player.play(AssetSource(kSounds[i].asset.replaceFirst('assets/', '')));
      if (!mounted) return;
      setState(() => _previewing = i);
      if (mounted) _sheetTick.value++;
      _previewTimer = Timer(Duration(seconds: 12), _stopPreview);
    } catch (_) {
      if (mounted) setState(() => _previewing = null);
      if (mounted) _sheetTick.value++;
    }
  }

  Widget _card(Widget child) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(16),
      decoration: glass(radius: 24),
      child: child,
    );
  }

  Widget _wheel({
    required FixedExtentScrollController controller,
    required int count,
    required int selected,
    required ValueChanged<int> onChanged,
  }) {
    return SizedBox(
      height: 200,
      child: Stack(
        alignment: Alignment.center,
        children: [
          IgnorePointer(
            child: Container(
              height: 64,
              margin: EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: cAccentSoft,
                borderRadius: BorderRadius.circular(22),
              ),
            ),
          ),
          ListWheelScrollView.useDelegate(
            controller: controller,
            itemExtent: 64,
            diameterRatio: 1.9,
            perspective: 0.004,
            overAndUnderCenterOpacity: 0.6,
            physics: FixedExtentScrollPhysics(),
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
                      style: TextStyle(
                        color: i == selected ? cOnAccentSoft : cDim,
                        fontSize: i == selected ? 46 : 38,
                        fontWeight: FontWeight.w400,
                        fontVariations: [
                          FontVariation('wdth', 68),
                          FontVariation('wght', i == selected ? 400 : 300),
                        ],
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

  Widget _dayDot(int day) {
    final on = _days.contains(day);
    const labels = ['M', 'Tu', 'W', 'Th', 'F', 'Sa', 'Su'];
    return Expanded(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 2.5),
        child: Pressable(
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
            duration: Duration(milliseconds: 200),
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: on ? cAccent : cFaint,
            ),
            child: Text(
              labels[day - 1],
              style: TextStyle(
                color: on ? cOnAccent : cInk,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _preset(String label, Set<int> days) {
    final selected = _days.length == days.length && _days.containsAll(days);
    return FilterChip(
      label: Text(label,
          style: TextStyle(
              color: selected ? cOnAccentSoft : cInk,
              fontWeight: FontWeight.w500)),
      checkmarkColor: cOnAccentSoft,
      selected: selected,
      onSelected: (_) {
        HapticFeedback.selectionClick();
        setState(() => _days = {...days});
      },
    );
  }

  // Opens the list of sounds in a bottom sheet.
  Future<void> _pickSound() async {
    HapticFeedback.selectionClick();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => ListenableBuilder(
        listenable: _sheetTick,
        builder: (context, _) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(4, 0, 4, 12),
                  child: Text(
                    'Sound',
                    style: TextStyle(
                      color: cInk,
                      fontSize: 22,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                for (var i = 0; i < kSounds.length; i++) _soundCard(i),
                SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: Text('Done'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await _stopPreview();
  }

  Widget _iconCircle(IconData icon) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(shape: BoxShape.circle, color: cAccentSoft),
      child: Icon(icon, size: 22, color: cOnAccentSoft),
    );
  }

  // "Sound > Rain" row and the volume slider.
  Widget _soundSection() {
    return _card(
      Column(
        children: [
          Pressable(
            onTap: _pickSound,
            child: Row(
              children: [
                _iconCircle(Icons.music_note_outlined),
                SizedBox(width: 14),
                Expanded(
                  child: Text(
                    'Sound',
                    style: TextStyle(
                      color: cInk,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                Text(
                  kSounds[_sound].label,
                  style: TextStyle(color: cDim, fontSize: 15),
                ),
                SizedBox(width: 4),
                Icon(Icons.chevron_right, color: cDim),
              ],
            ),
          ),
          SizedBox(height: 18),
          Row(
            children: [
              _iconCircle(Icons.volume_up_outlined),
              SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Volume',
                  style: TextStyle(
                    color: cInk,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Text(
                '$_volume%',
                style: TextStyle(
                  color: cAccent,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          m3e.M3ESlider(
            size: m3e.M3ESliderSize.m,
            min: 20,
            max: 100,
            value: _volume.toDouble(),
            onChanged: (v) {
              final r = (v / 5).round() * 5;
              if (r != _volume) HapticFeedback.selectionClick();
              setState(() => _volume = r);
            },
          ),
        ],
      ),
    );
  }

  Widget _soundCard(int i) {
    final s = kSounds[i];
    final selected = _sound == i;
    final playing = _previewing == i;
    return Padding(
      padding: EdgeInsets.only(bottom: 10),
      child: Pressable(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _sound = i);
          if (mounted) _sheetTick.value++;
        },
        child: AnimatedContainer(
          duration: Duration(milliseconds: 200),
          padding: EdgeInsets.fromLTRB(14, 10, 8, 10),
          decoration: BoxDecoration(
            color: selected ? cAccentSoft : cGlass,
            borderRadius: BorderRadius.circular(selected ? rad(32) : rad(18)),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cFaint,
                ),
                child: Icon(s.icon, color: cInk),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.label,
                      style: TextStyle(
                        color: cInk,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      s.subtitle,
                      style: TextStyle(color: cDim, fontSize: 13),
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                onPressed: () => _togglePreview(i),
                tooltip: playing ? 'Stop preview' : 'Preview sound',
                icon: Icon(
                  playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
                  size: 28,
                ),
              ),
              SizedBox(width: 4),
              AnimatedOpacity(
                duration: Duration(milliseconds: 200),
                opacity: selected ? 1 : 0,
                child: Icon(Icons.check_circle, color: cAccent),
              ),
              SizedBox(width: 6),
            ],
          ),
        ),
      ),
    );
  }

  // Floating pill, like the bar on the main screen.
  Widget _saveBar() {
    return Container(
      padding: EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: cBar,
        borderRadius: BorderRadius.circular(40),
        boxShadow: [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Pressable(
        onTap: () {
          HapticFeedback.lightImpact();
          Navigator.of(context).pop(_result());
        },
        child: Container(
          constraints: BoxConstraints(minWidth: 230, minHeight: 56),
          padding: EdgeInsets.symmetric(horizontal: 28),
          decoration: BoxDecoration(
            color: cAccent,
            borderRadius: BorderRadius.circular(30),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.check, color: cOnAccent),
              SizedBox(width: 8),
              Text(
                'Save alarm',
                style: TextStyle(
                  color: cOnAccent,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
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
    StyleScope.watch(context);
    return Scaffold(
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _saveBar(),
      body: Container(
        decoration: cBackground,
        child: SafeArea(
          child: constrained(ListView(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 120),
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Material(
                        color: cAccentSoft,
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => Navigator.of(context).pop(),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                                horizontal: 16, vertical: 9),
                            child: Text(
                              'Cancel',
                              style: TextStyle(
                                color: cOnAccentSoft,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        widget.isNew ? 'New Alarm' : 'Edit Alarm',
                        style: TextStyle(
                          color: cInk,
                          fontSize: 22,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 96),
                ],
              ),
              SizedBox(height: 12),
              Entrance(
                index: 0,
                child: Container(
                  decoration: BoxDecoration(
                    color: cLowest,
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: cLine),
                  ),
                  child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _wheel(
                            controller: _hourCtl,
                            count: 24,
                            selected: _hour,
                            onChanged: (v) => setState(() => _hour = v),
                          ),
                        ),
                        Expanded(
                          child: _wheel(
                            controller: _minuteCtl,
                            count: 60,
                            selected: _minute,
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
              TextField(
                controller: _labelCtl,
                maxLength: 30,
                textCapitalization: TextCapitalization.sentences,
                style: TextStyle(color: cInk, fontSize: 16),
                decoration: InputDecoration(
                  hintText: 'e.g. Gym, Work, School',
                  hintStyle: TextStyle(color: cDim),
                  counterText: '',
                  prefixIcon: Padding(
                    padding: EdgeInsets.all(10),
                    child: CircleAvatar(
                      radius: 18,
                      backgroundColor: cAccentSoft,
                      child: Icon(Icons.sell_outlined,
                          size: 20, color: cOnAccentSoft),
                    ),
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
                        children: [for (var d = 1; d <= 7; d++) _dayDot(d)],
                      ),
                      SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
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
              sectionTitle('Sound'),
              Entrance(index: 2, child: _soundSection()),
              sectionTitle('Fade-in'),
              Entrance(
                index: 3,
                child: _card(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '$_fade min',
                            style: TextStyle(
                              color: cAccent,
                              fontSize: 34,
                              height: 1.1,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(width: 4),
                          Tooltip(
                            message: 'The alarm starts silent and the volume '
                                'rises gently over this time, so you wake up '
                                'slowly.',
                            triggerMode: TooltipTriggerMode.tap,
                            showDuration: Duration(seconds: 6),
                            margin: EdgeInsets.symmetric(horizontal: 24),
                            child: Padding(
                              padding: EdgeInsets.all(8),
                              child: Icon(
                                Icons.info_outline,
                                size: 22,
                                color: cDim,
                              ),
                            ),
                          ),
                        ],
                      ),
                      m3e.M3ESlider(
                        size: m3e.M3ESliderSize.m,
                        min: 1,
                        max: 15,
                        value: _fade.toDouble(),
                        onChanged: (v) {
                          if (v.round() != _fade) HapticFeedback.selectionClick();
                          setState(() => _fade = v.round());
                        },
                      ),
                      SizedBox(height: 16),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: m3e.M3EButton.icon(
                          style: m3e.M3EButtonStyle.tonal,
                          onPressed: _toggleFadePreview,
                          icon: Icon(
                            _fadePreviewing ? Icons.stop : Icons.play_arrow,
                          ),
                          label: Text(
                            _fadePreviewing
                                ? 'Stop preview'
                                : 'Preview wake-up (15 s)',
                          ),
                        ),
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
                      SizedBox(
                        width: double.infinity,
                        child: m3e.M3ESegmentedButton<int>(
                          showSelectedIcon: false,
                          segments: [
                            for (final c in [
                              kChallengeNone,
                              kChallengeMath,
                              kChallengeShake,
                            ])
                              m3e.M3ESegment<int>(
                                value: c,
                                icon: Icon(challengeIcon(c)),
                                label: challengeLabel(c),
                              ),
                          ],
                          selected: {_challenge},
                          onSelectionChanged: (v) {
                            HapticFeedback.selectionClick();
                            setState(() => _challenge = v.first);
                          },
                        ),
                      ),
                      SizedBox(height: 14),
                      AnimatedSize(
                        duration: Duration(milliseconds: 200),
                        alignment: Alignment.topLeft,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _challengeHint,
                              style: TextStyle(color: cInk, fontSize: 14),
                            ),
                            if (_challenge != kChallengeNone) ...[
                              SizedBox(height: 6),
                              Text(
                                'The alarm keeps ringing until it is solved. '
                                'An "I\'m awake" button appears after 5 minutes, '
                                'so you can never get stuck.',
                                style: TextStyle(color: cDim, fontSize: 12.5),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_challenge == kChallengeNone) ...[
                sectionTitle('Snooze'),
                Entrance(
                  index: 5,
                  child: _card(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: double.infinity,
                          child: m3e.M3ESegmentedButton<int>(
                            showSelectedIcon: false,
                            segments: [
                              for (final m in [0, 5, 10])
                                m3e.M3ESegment<int>(
                                  value: m,
                                  label: m == 0 ? 'Off' : '$m min',
                                ),
                            ],
                            selected: {_snooze},
                            onSelectionChanged: (v) {
                              HapticFeedback.selectionClick();
                              setState(() => _snooze = v.first);
                            },
                          ),
                        ),
                        SizedBox(height: 10),
                        Text(
                          'Adds a Snooze button to the ringing screen. '
                          'Not available with a challenge.',
                          style: TextStyle(color: cDim, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              sectionTitle('Bedtime reminder'),
              Entrance(
                index: 6,
                child: _card(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Remind me to wind down',
                              style: TextStyle(
                                color: cInk,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          m3e.M3ESwitch(
                            value: _bedtime,
                            onChanged: (v) {
                              HapticFeedback.selectionClick();
                              setState(() => _bedtime = v);
                            },
                          ),
                        ],
                      ),
                      AnimatedSize(
                        duration: Duration(milliseconds: 200),
                        alignment: Alignment.topLeft,
                        child: _bedtime
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(height: 12),
                                  SizedBox(
                                    width: double.infinity,
                                    child: m3e.M3ESegmentedButton<int>(
                                      showSelectedIcon: false,
                                      segments: [
                                        for (final h in [7, 8, 9])
                                          m3e.M3ESegment<int>(
                                            value: h,
                                            label: '$h h sleep',
                                          ),
                                      ],
                                      selected: {_sleepHours},
                                      onSelectionChanged: (v) {
                                        HapticFeedback.selectionClick();
                                        setState(() => _sleepHours = v.first);
                                      },
                                    ),
                                  ),
                                  SizedBox(height: 10),
                                  Text(
                                    'One notification at $_bedtimeAt: time to '
                                    'wind down, 30 minutes before a $_sleepHours h night.',
                                    style: TextStyle(color: cDim, fontSize: 12.5),
                                  ),
                                ],
                              )
                            : Text(
                                'Off. A single gentle notification the evening before.',
                                style: TextStyle(color: cDim, fontSize: 12.5),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
              if (!widget.isNew) ...[
                SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 58,
                  child: FilledButton(
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      Navigator.of(context).pop(DeleteAlarm());
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: Color(0xFFFC2F45),
                      foregroundColor: Colors.white,
                      textStyle: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    child: Text('Delete alarm'),
                  ),
                ),
              ],
            ],
          )),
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
      if (mounted) {
        setState(() => _now = DateTime.now());
        _updateBrightness();
      }
    });
    // Keep the screen on and the page above the lock screen while it rings.
    setOverLock(true);
    try {
      WakelockPlus.enable();
    } catch (_) {}
    _updateBrightness();
  }

  // Sunrise: the screen starts dim and brightens along with the sound.
  double _lastBright = -1;
  void _updateBrightness() {
    if (!sunriseN.value) return;
    final target = (0.04 + 0.96 * Curves.easeIn.transform(_progress))
        .clamp(0.04, 1.0)
        .toDouble();
    if ((target - _lastBright).abs() < 0.02) return;
    _lastBright = target;
    try {
      ScreenBrightness.instance
          .setApplicationScreenBrightness(target)
          .catchError((_) {});
    } catch (_) {}
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pulse.dispose();
    try {
      ScreenBrightness.instance.resetApplicationScreenBrightness().catchError((_) {});
      // The good-morning screen keeps the screen on a little longer.
      if (!gGreeting) WakelockPlus.disable();
    } catch (_) {}
    super.dispose();
  }

  // The payload is "challenge|snooze minutes|label" (older alarms: "challenge|label").
  List<String> get _parts => (widget.alarm.payload ?? '').split('|');
  bool get _newPayload => _parts.length >= 3 && int.tryParse(_parts[1]) != null;
  int get _challenge => int.tryParse(_parts.first) ?? kChallengeNone;
  int get _snoozeMin => _newPayload ? int.parse(_parts[1]) : 0;
  String get _label {
    final p = _parts;
    if (_newPayload) return p.sublist(2).join('|');
    return p.length > 1 ? p.sublist(1).join('|') : '';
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
    gGreeting = true;
    gIgnoreStopUntil = DateTime.now().add(const Duration(seconds: 10));
    await Alarm.stop(widget.alarm.id);
    if (!mounted) {
      gGreeting = false;
      return;
    }
    Navigator.of(context).pushReplacement(
      softRoute<void>(GoodMorningPage(), slide: false),
    );
  }

  // Ring again after the snooze time, with a short fade.
  Future<void> _snooze() async {
    if (_stopping) return;
    _stopping = true;
    HapticFeedback.mediumImpact();
    final when = DateTime.now().add(Duration(minutes: _snoozeMin));
    gIgnoreStopUntil = DateTime.now().add(const Duration(seconds: 3));
    await Alarm.stop(widget.alarm.id);
    try {
      await Alarm.set(
        alarmSettings: widget.alarm.copyWith(
          id: kSnoozeId,
          dateTime: when,
          volumeSettings: VolumeSettings.fade(
            volume: widget.alarm.volumeSettings.volume ?? 0.8,
            fadeDuration: Duration(seconds: 30),
            volumeEnforced: false,
          ),
        ),
      );
    } catch (_) {}
    if (mounted) {
      await leaveAfterAlarm(Navigator.of(context));
    } else {
      setOverLock(false);
    }
  }

  // Big Stop button, for people who prefer tapping (or use a screen reader).
  Widget _stopButton() {
    return Semantics(
      button: true,
      label: 'Stop alarm',
      child: SizedBox(
        width: double.infinity,
        height: 68,
        child: FilledButton.icon(
          onPressed: () {
            HapticFeedback.mediumImpact();
            _stop();
          },
          style: FilledButton.styleFrom(
            backgroundColor: kAccent,
            foregroundColor: const Color(0xFF3B2108),
            shape: const StadiumBorder(),
            textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          icon: const Icon(Icons.alarm_off, size: 26),
          label: const Text('Stop'),
        ),
      ),
    );
  }

  // Dark pill with a round handle (amber rim, mute icon) you slide to stop.
  Widget _slideToStop() {
    return LayoutBuilder(
      builder: (context, c) {
        const thumb = 68.0;
        final maxX = c.maxWidth - thumb;
        final frac = maxX <= 0 ? 0.0 : (_slideX / maxX).clamp(0.0, 1.0);
        return SizedBox(
          height: thumb,
          child: Stack(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xD91A1A1A),
                  borderRadius: BorderRadius.circular(thumb / 2),
                  border: Border.all(color: const Color(0x14FFFFFF)),
                ),
                padding: const EdgeInsets.only(left: thumb + 18),
                alignment: Alignment.centerLeft,
                child: AnimatedBuilder(
                  animation: _pulse,
                  builder: (context, _) => Opacity(
                    opacity: (1 - frac) * (0.65 + 0.35 * _pulse.value),
                    child: const Text(
                      'slide to stop',
                      style: TextStyle(
                        color: Color(0xFF9A9A9A),
                        fontSize: 20,
                        fontWeight: FontWeight.w400,
                      ),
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
                    padding: const EdgeInsets.all(1.6),
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFFFFB02E),
                          Color(0x33FFFFFF),
                          Color(0x14FFFFFF),
                        ],
                        stops: [0.0, 0.4, 1.0],
                      ),
                    ),
                    child: Container(
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF2C2C2C), Color(0xFF171717)],
                        ),
                      ),
                      child: const Icon(
                        Icons.volume_off,
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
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
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayFor(false),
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
                          const Color(0xFFD2652B).withValues(alpha: (0.35 + 0.45 * p) * k),
                          const Color(0xFF7A3317).withValues(alpha: (0.25 + 0.3 * p) * k),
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
                      child: ClockText(text: clock, color: kInk, fill: true),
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
                      SizedBox(
                        width: 150,
                        child: ClockText(text: mmss(left), color: kInk, fill: true),
                      ),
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
                    else if (stopButtonN.value)
                      _stopButton()
                    else
                      _slideToStop(),
                    if (locked) _skipArea(),
                    if (!locked && _snoozeMin > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: TextButton.icon(
                          onPressed: _snooze,
                          icon: const Icon(Icons.snooze, color: kInk),
                          label: Text(
                            'Snooze $_snoozeMin min',
                            style: const TextStyle(color: kInk, fontSize: 15),
                          ),
                        ),
                      ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }
}

// ---------- good-morning screen (shown for a moment after stopping) ----------

class GoodMorningPage extends StatefulWidget {
  const GoodMorningPage({super.key});

  @override
  State<GoodMorningPage> createState() => _GoodMorningPageState();
}

class _GoodMorningPageState extends State<GoodMorningPage> {
  Timer? _timer;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 4000), _close);
    setOverLock(true);
    try {
      WakelockPlus.enable();
    } catch (_) {}
  }

  @override
  void dispose() {
    _timer?.cancel();
    gGreeting = false;
    try {
      WakelockPlus.disable();
    } catch (_) {}
    super.dispose();
  }

  void _close() {
    if (_closed || !mounted) return;
    _closed = true;
    final nav = Navigator.of(context);
    gGreeting = false;
    leaveAfterAlarm(nav);
  }

  static const _days = [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'
  ];
  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July',
    'August', 'September', 'October', 'November', 'December'
  ];

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final date = '${_days[now.weekday - 1]}, ${now.day} ${_months[now.month - 1]}';
    final instant = MediaQuery.disableAnimationsOf(context);
    return PopScope(
      canPop: false,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayFor(false),
        child: Scaffold(
          backgroundColor: kNavy,
          body: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _close,
            child: Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0, 0.3),
                        radius: 1.0,
                        colors: [
                          const Color(0xFFD2652B).withValues(alpha: 0.55),
                          const Color(0xFF7A3317).withValues(alpha: 0.3),
                          Colors.transparent,
                        ],
                        stops: const [0.0, 0.5, 1.0],
                      ),
                    ),
                  ),
                ),
                Center(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: 1),
                    duration: Duration(milliseconds: instant ? 0 : 900),
                    curve: Curves.easeOutCubic,
                    builder: (context, t, child) => Opacity(
                      opacity: t,
                      child: Transform.translate(
                        offset: Offset(0, 14 * (1 - t)),
                        child: child,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.wb_sunny_outlined,
                            color: kAccent, size: 56),
                        const SizedBox(height: 22),
                        const Text(
                          'Good morning',
                          style: TextStyle(
                            color: kInk,
                            fontSize: 36,
                            fontWeight: FontWeight.w300,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          date,
                          style: const TextStyle(color: kDim, fontSize: 16),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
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
              borderRadius: BorderRadius.circular(26),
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