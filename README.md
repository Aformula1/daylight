# Daylight

A gentle alarm clock that wakes you with nature sounds instead of a harsh beep. Rain, birds and ocean fade in slowly, so you rise with the morning rather than being jolted out of sleep.

Daylight works fully offline and keeps everything on your phone.

> Status: early side project. Android only for now (built with Flutter, so iOS may follow).

## Features

- **Gentle wake-up.** Pick a soundscape (Rain, Birds, Ocean) that fades in over 1 to 15 minutes.
- **Multiple alarms.** Up to 10, each with its own time, repeat days, sound, fade length and label.
- **Sound preview.** Tap play in the editor to hear a soundscape before choosing it.
- **Wake-up challenge (optional, per alarm).** Solve 3 quick maths problems or shake your phone 20 times to turn the alarm off. A backup "I'm awake" button appears after 5 minutes so you are never stuck.
- **Ringing screen.** A big dot-matrix clock, a breathing glow, and a transparent slide-to-stop.
- **Private by design.** No accounts, no analytics, no ads, no network access. Alarms are stored only on your device.

## Screenshots

_Add screenshots here._

## Getting started

You need [Flutter](https://docs.flutter.dev/get-started/install) and the Android SDK.

```
git clone <your-repo-url>
cd <your-repo-folder>
flutter pub get
flutter run
```

To build an installable APK:

```
flutter build apk --release
```

The APK is created at `build/app/outputs/flutter-apk/app-release.apk`.

### Samsung and other Android phones

Aggressive battery saving can stop alarms from ringing. In the phone's settings, set Daylight's battery usage to **Unrestricted**. The app shows a short guide the first time it opens.

## Built with

- [Flutter](https://flutter.dev)
- [alarm](https://pub.dev/packages/alarm) for reliable alarm scheduling
- [audioplayers](https://pub.dev/packages/audioplayers) for sound previews
- [sensors_plus](https://pub.dev/packages/sensors_plus) for the shake challenge
- [shared_preferences](https://pub.dev/packages/shared_preferences) and [permission_handler](https://pub.dev/packages/permission_handler)
- [Inter](https://rsms.me/inter/) typeface, bundled with the app

## Credits and licenses

- Code: see [LICENSE](LICENSE).
- Inter font: SIL Open Font License 1.1.
- Sounds (`assets/rain.mp3`, `assets/morning.mp3`, `assets/ocean.mp3`): _add the source, author and license of each recording here._

## Contributing

Bug reports and ideas are welcome. Please open an issue.