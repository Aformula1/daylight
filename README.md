# Daylight

A gentle wake-up alarm for Android. Daylight wakes you with nature sounds that fade in slowly, like a sunrise, instead of a harsh beep.

It works completely offline. No accounts, no ads, no tracking, and nothing leaves your phone. See the [privacy policy](PRIVACY.md).

## Features

- **Nature sounds:** rain, forest, ocean and birdsong, with a preview for each one
- **Gentle fade-in:** the volume rises slowly over 1 to 15 minutes, and you can preview it before you save
- **Volume per alarm:** choose how loud each alarm gets
- **Sunrise brightness:** the alarm screen starts dim and brightens along with the sound
- **Repeat days:** pick the days an alarm rings, or set it to ring once
- **Labels:** name your alarms (Gym, Work, School)
- **Snooze:** off, 5 or 10 minutes
- **Wake-up challenges:** solve a short maths problem or shake your phone to switch the alarm off
- **Skip next alarm:** long-press an alarm to skip its next ring
- **Bedtime reminder:** an optional notification telling you when to start winding down
- **Works on the lock screen:** the alarm turns the screen on and shows over the lock screen, then gives you a good-morning screen
- **Themes:** a light and a dark blue theme, optional wallpaper colours (Material You), and a dot-matrix or plain clock
- **Permission check:** a welcome walkthrough and a warning if something stops the alarm from ringing

## Screenshots

<p>
  <img src="screenshots/alarms.png" width="220" alt="Alarm list">
  <img src="screenshots/new-alarm.png" width="220" alt="New alarm">
  <img src="screenshots/sounds.png" width="220" alt="Sound list">
  <img src="screenshots/settings.png" width="220" alt="Settings">
</p>

## Install

Download the latest `app-release.apk` from the [Releases](../../releases) page, or from the **Actions** tab (open a green run and download the `daylight-apk` artifact). Open the file on your Android phone and allow installing from this source if Android asks.

## Build it yourself

You need [Flutter](https://docs.flutter.dev/get-started/install) and the Android SDK.

```
git clone https://github.com/Aformula1/daylight.git
cd daylight
flutter pub get
flutter run
```

To build a release APK:

```
flutter build apk --release
```

Without a signing key the release build is signed with the debug key, which is fine for testing. To sign it with your own key, create `android/key.properties`:

```
storePassword=YOUR_PASSWORD
keyPassword=YOUR_PASSWORD
keyAlias=YOUR_ALIAS
storeFile=C:/path/to/your-key.jks
```

Never commit this file or the `.jks` key. Both are already in `.gitignore`.

### Automatic builds

The workflow in `.github/workflows/build-apk.yml` builds a signed APK on every push to `main` and on version tags such as `v4.0.0`. It needs four repository secrets: `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_PASSWORD` and `KEY_ALIAS`.

## Adding a sound

1. Put the audio file in `assets/` and list it in `pubspec.yaml`.
2. Add one line to the `kSounds` list in `lib/main.dart`.

## Credits

- Fonts: Roboto Flex and Inter, under the SIL Open Font License
- Sounds: [add the source and license of your recordings here]
- Built with [Flutter](https://flutter.dev)

## License

Daylight is free software, released under the GNU General Public License v3.0. See the [LICENSE](LICENSE) file for details.
- Inter font: SIL Open Font License 1.1.
- Sounds (`assets/rain.mp3`, `assets/morning.mp3`, `assets/ocean.mp3`): sounds are from pixabay. 

## Contributing

Bug reports and ideas are welcome. Please open an issue.
