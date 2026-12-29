![Proctor Lens: on-device exam proctoring for Flutter apps on Android and iOS](https://raw.githubusercontent.com/Bhavik-Wrteam-hub/proctor_lens/main/doc/images/banner.webp)

# Proctor Lens: exam proctoring for Flutter

[![pub version](https://img.shields.io/pub/v/proctor_lens?color=3a2468)](https://pub.dev/packages/proctor_lens)
[![pub points](https://img.shields.io/pub/points/proctor_lens?color=3a2468)](https://pub.dev/packages/proctor_lens/score)
[![pub likes](https://img.shields.io/pub/likes/proctor_lens?color=3a2468)](https://pub.dev/packages/proctor_lens)
![Android and iOS](https://img.shields.io/badge/platform-Android%20%7C%20iOS-3a2468)
[![MIT licence](https://img.shields.io/github/license/Bhavik-Wrteam-hub/proctor_lens?color=3a2468)](https://github.com/Bhavik-Wrteam-hub/proctor_lens/blob/main/LICENSE)

`proctor_lens` watches an online exam, test or quiz on the phone itself. It
tells your Flutter app when a face is missing, a second person appears, a phone
or book comes into view, or someone looks away, leaves the app, opens split
screen, takes a screenshot or records the screen.

It answers one question: **what happened?** What an event means (a warning, a
strike, a note to the teacher) is up to your app.

* **On the device.** Pictures are analysed on the phone, also without a network.
  This package never stores or sends them.
* **Steady.** What the camera sees has to last a moment before it is reported,
  so a scratched nose is not an alarm.
* **Start and end.** You get one event when something starts and one when it is
  over, with how long it took.
* **Honest about itself.** When the camera is taken away or a detector fails,
  that is an event too. Silence means "nothing happened", not "nothing was
  watched".

[What it detects](#what-it-detects) · [Setup](#setup) · [Use](#use) ·
[Limits](#what-it-cannot-do) · [Privacy](#privacy) · [Questions](#questions)

## Quick start

```
flutter pub add proctor_lens
```

```dart
final detector = ProctorLens.exam();
detector.events.listen((event) => print(event.message));

final permission = await detector.requestPermissions();
if (permission.isGranted) await detector.start();
```

The camera needs a few lines of [setup](#setup) on Android and iOS first.

![The example app in three states: all fine, a phone in view, and two faces in view](https://raw.githubusercontent.com/Bhavik-Wrteam-hub/proctor_lens/main/doc/images/example-app.webp)

*The [example app](https://github.com/Bhavik-Wrteam-hub/proctor_lens/tree/main/example)
with a simulated camera; the person is drawn.*

## What it detects

![What proctor_lens detects: faces, looking away, phones, a second person, leaving the app, split screen, screenshots, screen recording, a second display and a covered camera](https://raw.githubusercontent.com/Bhavik-Wrteam-hub/proctor_lens/main/doc/images/what-it-detects.webp)

| | Starts | Ends | Android | iOS |
|---|---|---|---|---|
| Nobody in view | `faceLost` | `faceDetected` | ✓ | ✓ |
| More than one person | `multipleFacesDetected` | `multipleFacesCleared` | ✓ | ✓ |
| Head turned away | `suspiciousGaze`, `gazeShifted` | `normalGaze` | ✓ | ✓ |
| Phone, computer, book, headphones | `objectDetected` | `objectLost` | ✓ | ✓ |
| Camera covered, or a dark room | `cameraBlocked` | `cameraCleared` | ✓ | ✓ |
| Left the app | `appBackgrounded` | `appResumed` | ✓ | ✓ |
| Lost the focus (notifications, a call, a floating window) | `appInactive` | `appResumed` | ✓ | ✓ |
| Split screen | `splitScreenEntered` | `splitScreenExited` | ✓ | iPad |
| Picture-in-picture | `pictureInPictureEntered` | `pictureInPictureExited` | ✓ | – |
| Screenshot | `screenshotTaken` | – | 14+ | ✓ |
| Screen recorded or mirrored | `screenCaptureStarted` | `screenCaptureStopped` | 15+ | ✓ |
| Second display | `externalDisplayConnected` | `externalDisplayDisconnected` | ✓ | ✓ |
| Camera gives no pictures | `monitoringInterrupted` | `monitoringResumed` | ✓ | ✓ |
| A detector does not work | `moduleError` | `moduleRecovered` | ✓ | ✓ |
| Session | `monitoringStarted` | `monitoringStopped` | ✓ | ✓ |

On Android 12 and later it also keeps other apps' floating windows off the
screen while a session runs.

## How it works

![Camera signs that last, and app and device signals, become events; your app applies its own rules and keeps a session log](https://raw.githubusercontent.com/Bhavik-Wrteam-hub/proctor_lens/main/doc/images/how-it-works.webp)

These are the defaults. You can change each of them.

| Seen by the camera | Reported after |
|---|---|
| No face | 2 s |
| More than one face | 1 s |
| Head turned 25° to the side, or 20° up or down | 2.5 s |
| Phone, computer, book, headphones | 0.8 s |
| Covered camera or dark room | 2 s |

## Setup

### Android

`minSdk` 24 or higher, and `compileSdk` 37. Flutter's own default is still 36, so
set it in `android/app/build.gradle.kts`:

```kotlin
android {
    compileSdk = 37
```

The camera plugin asks for the microphone and for storage, which this package does
not use. Take them out in
`android/app/src/main/AndroidManifest.xml`, unless your app needs them:

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:tools="http://schemas.android.com/tools">
    <uses-permission android:name="android.permission.RECORD_AUDIO" tools:node="remove" />
    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" tools:node="remove" />
```

### iOS

iOS 15.5 or higher: in Xcode, set it under **Runner > General > Minimum
Deployments**.

Google ML Kit comes as a Swift package. Flutter uses Swift Package Manager by
default; if you turned it off, turn it on again with
`flutter config --enable-swift-package-manager`.

**1. Say why the camera is used**, in `ios/Runner/Info.plist`. Without this line
the camera permission is always denied:

```xml
<key>NSCameraUsageDescription</key>
<string>The camera checks that you take part alone and without help.</string>
```

Build with `flutter run` or `flutter build`. A build started in Xcode itself does
not find this file, and the permission is denied as well;
[permission_handler](https://pub.dev/packages/permission_handler) explains what to
set for that.

**2. Add the models.** A Swift package cannot bring them along. Fetch them in the
folder of your app:

```sh
mkdir -p ios/mlkit_bundles && cd ios/mlkit_bundles
for name in GoogleMVFaceDetectorResources MLKitObjectDetectionCommonResources; do
  curl -fLO "https://github.com/d-date/google-mlkit-swiftpm/releases/download/9.0.3/$name.bundle.zip"
  unzip -q "$name.bundle.zip" && rm "$name.bundle.zip"
done
```

Then drag both `.bundle` folders into the Runner project in Xcode and tick the
**Runner** target. They must show up under **Build Phases > Copy Bundle
Resources**.

**3. Add the linker flags** `-ObjC` and `-all_load`, under **Runner > Build
Settings > Other Linker Flags**.

When a model is missing, `start()` throws a `ProctorModuleException` that names
it, so try the app once before you release it.

**Coming from 0.1?** Take the `mlkit_apple_silicon_simulator_patch` lines and
`PERMISSION_CAMERA=1` out of `ios/Podfile`. The first one stops `pod install`
now, and the second is no longer needed. The simulator of an Apple Silicon Mac
works without them.

## Use

### Watch an exam

```dart
final detector = ProctorLens.exam();
final log = ProctorSessionLog(detector.events);

detector.events.listen((event) {
  if (event.type == ProctorEventType.appBackgrounded) {
    // your rule: a warning, a strike, nothing…
  }
});

final permission = await detector.requestPermissions();
if (!permission.isGranted) return; // explain, or openAppSettings()

try {
  await detector.start();
} on ProctorException catch (e) {
  // Nothing is being watched: do not let the exam begin.
  return;
}

// … the exam …

await detector.stop();
await sendToServer(log.toJson());
await log.dispose();
await detector.dispose();
```

Send events while the exam runs too, not only at the end: a person who closes
the app never reaches the end. Each one is ready for `jsonEncode`:

```json
{
  "type": "objectDetected",
  "timestamp": "2026-12-29T09:14:06.120Z",
  "sequence": 9,
  "elapsed_ms": 49250,
  "message": "phone in view (87% sure)",
  "metadata": { "label": "phone", "confidence": 0.87 }
}
```

### Show the camera

Show people that they are watched, and how the camera sees them:

```dart
SizedBox(
  width: 96,
  height: 128,
  child: ProctorCameraPreview(detector: detector),
)
```

### Choose what is watched

```dart
final detector = ProctorLens(
  modules: [
    LifecycleModule(),
    SplitScreenModule(),
    ScreenCaptureModule(),
    OverlayGuardModule(),
    CameraBlockedModule(),
    FaceDetectionModule(
      yawThreshold: 30,
      gazeAwayAfter: const Duration(seconds: 4),
    ),
    ObjectDetectionModule(
      targets: const [
        ObjectTarget.phone,
        ObjectTarget('calculator', {'calculator'}, minConfidence: 0.7),
      ],
    ),
  ],
);
```

An open-book exam: `ProctorLens.exam(objects: [ObjectTarget.phone])`.

Extend `ProctorModule` to watch something of your own.

### Check the phone before the exam

```dart
final device = await ProctorLens.checkEnvironment();
if (device.isEmulator || device.isScreenCaptured) { … }
```

### Take a picture for the teacher

```dart
final Uint8List? jpeg = await detector.captureSnapshot();
```

This is a photo of a person, often of a child. Send it only with consent, over
a secure connection, and delete it when it is no longer needed.

### When something does not work

```dart
ProctorLens.logger = debugPrint;
```

## What it cannot do

* It sees the turn of the **head**, not the eyes. Someone can read a note with
  their eyes only.
* It does not know **who** is in front of the camera, only that someone is.
* It does not **listen**. Someone dictating answers out of view is not noticed.
* It sees what the front camera sees: not a phone behind the screen.
* Object detection makes **mistakes**. Let a person look before an event has
  consequences.
* A rooted or jailbroken phone can lie to any app. Check answers and times on
  your server as well.
* It reports screenshots but does not block them. On Android set
  `FLAG_SECURE`, which also keeps the exam out of recordings.

## Privacy

The camera is on only while a session runs and the app is in front. There is no
sound. Pictures are not stored and do not leave the phone, unless your app asks
for a snapshot and sends it.

You are still filming people. Tell them, and their parents if they are
children, what is watched and why, and ask for consent where the law wants it.
Google ML Kit, used for the detection, sends usage and performance figures (not
pictures) to Google; name it in your privacy policy and store forms. See
[ML Kit's data disclosure](https://developers.google.com/ml-kit/android-data-disclosure).

## Questions

**Does it detect cheating?**
It reports signs that can point to cheating, such as a phone in view or a
second person. It gives no score and accuses nobody. Your app, or better a
teacher, decides.

**Does it work offline?**
Yes. The models for faces and objects are part of your app, so detection needs
no server and no network. On iOS you add them yourself, see [Setup](#ios).

**Does it lock the phone, like a kiosk mode?**
No. People can leave the app; you are told that they did, and for how long.

**Can it detect screenshots and screen recording in Flutter?**
Yes: on iOS, for screenshots on Android 14 and later, and for recording on
Android 15 and later. You can use `ScreenCaptureModule` alone, without the
camera.

**Does it run on the web or on a desktop?**
No, on Android and iOS only.

**Can I try it in an emulator?**
Use a real phone. An emulator has no face to show, and on a simulator without a
camera `ProctorLens.exam()` does not start. Modules that do not need the camera
can be tried there.

## Help and contribute

Something wrong or missing?
[Open an issue](https://github.com/Bhavik-Wrteam-hub/proctor_lens/issues). If
the package helps you, a like on
[pub.dev](https://pub.dev/packages/proctor_lens) or a star on
[GitHub](https://github.com/Bhavik-Wrteam-hub/proctor_lens) helps others find
it.

## Credits

Objects are recognised with Google's `mobile_object_labeler_v1` model, under the
Apache License 2.0.

## Licence

MIT, see the
[LICENSE](https://github.com/Bhavik-Wrteam-hub/proctor_lens/blob/main/LICENSE)
file.
