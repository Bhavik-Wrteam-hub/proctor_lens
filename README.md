# proctor_lens

On-device monitoring for exams and other supervised sessions in Flutter.

The package answers one question: **what happened?** It watches the camera, the
app and the device, and reports events. What an event means (a warning, a
strike, a note to the teacher) is up to your app.

* **On the device.** Pictures are analysed on the phone and never stored or
  sent by this package.
* **Steady.** A sign has to hold for a moment before it is reported, so a
  scratched nose is not an alarm. You get one event when something starts and
  one when it is over, with how long it took.
* **Honest about itself.** When the camera is taken away or a detector fails,
  that is an event too. Silence means "nothing happened", not "nothing was
  watched".

## What it reports

| | Starts | Ends | Android | iOS |
|---|---|---|---|---|
| Session | `monitoringStarted` | `monitoringStopped` | ✓ | ✓ |
| Left the app | `appBackgrounded` | `appResumed` | ✓ | ✓ |
| Lost the focus (notifications, a call, a floating window) | `appInactive` | `appResumed` | ✓ | ✓ |
| Split screen | `splitScreenEntered` | `splitScreenExited` | ✓ | iPad |
| Picture-in-picture | `pictureInPictureEntered` | `pictureInPictureExited` | ✓ | – |
| Screenshot | `screenshotTaken` | – | 14+ | ✓ |
| Screen recorded or mirrored | `screenCaptureStarted` | `screenCaptureStopped` | 15+ | ✓ |
| Second display | `externalDisplayConnected` | `externalDisplayDisconnected` | ✓ | ✓ |
| Nobody in view | `faceLost` | `faceDetected` | ✓ | ✓ |
| More than one person | `multipleFacesDetected` | `multipleFacesCleared` | ✓ | ✓ |
| Head turned away | `suspiciousGaze`, `gazeShifted` | `normalGaze` | ✓ | ✓ |
| Phone, computer, book, headphones | `objectDetected` | `objectLost` | ✓ | ✓ |
| Camera covered, or a dark room | `cameraBlocked` | `cameraCleared` | ✓ | ✓ |
| Camera gives no pictures | `monitoringInterrupted` | `monitoringResumed` | ✓ | ✓ |
| A detector does not work | `moduleError` | `moduleRecovered` | ✓ | ✓ |

On Android 12 and later it also keeps other apps' floating windows off the
screen while a session runs.

## Setup

```
flutter pub add proctor_lens
```

### Android

`minSdk` 24 or higher. The camera plugin asks for the microphone and for
storage, which this package does not use. Take them out in
`android/app/src/main/AndroidManifest.xml`, unless your app needs them:

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:tools="http://schemas.android.com/tools">
    <uses-permission android:name="android.permission.RECORD_AUDIO" tools:node="remove" />
    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" tools:node="remove" />
```

### iOS

iOS 15.5 or higher. In `ios/Runner/Info.plist`, say why the camera is used:

```xml
<key>NSCameraUsageDescription</key>
<string>The camera checks that you take part alone and without help.</string>
```

In `ios/Podfile`:

```ruby
platform :ios, '15.5'

post_install do |installer|
  installer.pods_project.targets.each do |target|
    flutter_additional_ios_build_settings(target)
    target.build_configurations.each do |config|
      config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= [
        '$(inherited)',
        'PERMISSION_CAMERA=1',
      ]
    end
  end
  # Lets ML Kit run in the simulator of an Apple Silicon Mac. Loaded here, not at
  # the top: in a fresh copy of the project the file only exists by now.
  require File.expand_path(
    '.symlinks/plugins/google_mlkit_commons/ios/scripts/apple_silicon_simulator',
    __dir__,
  )
  mlkit_apple_silicon_simulator_patch(installer)
end
```

## Use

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
the app never reaches the end.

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

### Before the exam

```dart
final device = await ProctorLens.checkEnvironment();
if (device.isEmulator || device.isScreenCaptured) { … }
```

### A picture for the teacher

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

## Credits

Objects are recognised with Google's `mobile_object_labeler_v1` model, under the
Apache License 2.0.

## Licence

MIT, see the LICENSE file.
