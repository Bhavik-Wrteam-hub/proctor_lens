## 0.2.0

Moves to Google ML Kit 1.0 and permission_handler 13. The Dart code of your app
stays the same, but its Android and iOS projects need changes. The README has
the whole setup.

**Android**

* Set `compileSdk = 37`. `minSdk` stays 24.
* `checkPermissions` no longer reports `isPermanentlyDenied`: Android cannot tell
  before you ask. `requestPermissions` still does.

**iOS**

* ML Kit now needs Swift Package Manager, which is on by default in Flutter.
  iOS 15.5 stays the lowest version.
* Take `mlkit_apple_silicon_simulator_patch`, and the `require` above it, out of
  `ios/Podfile`. `pod install` fails with them. `PERMISSION_CAMERA=1` can go too:
  the permission now follows from `NSCameraUsageDescription`.
* Add two model files to the Runner target, and the linker flags `-ObjC` and
  `-all_load`.
* `start` throws a `ProctorModuleException` when a model is not in the app.
  Without this check ML Kit would find no faces, or end the app.

## 0.1.1

* A new README, with pictures, the default limits and answers to common
  questions, and screenshots on pub.dev.
* `ProctorCameraPreview` no longer imports the Material library, which newer
  Flutter versions report as deprecated.

## 0.1.0

First public version.

**Reports**

* Leaving the app, losing the focus, split screen and picture-in-picture.
* Screenshots, screen recording or mirroring, and a second display.
* No face, more than one face, and looking away.
* Phones, computers, books and headphones, each followed by itself.
* A covered camera or a dark room.
* The monitoring itself: when it starts and stops, when the camera falls
  silent, and when a detector does not work.

**Also**

* Keeps other apps' floating windows away during a session (Android 12+).
* `ProctorSessionLog` counts and adds up what happened, ready to send.
* `captureSnapshot` gives the last camera picture as a JPEG.
* `checkEnvironment` tells about emulators, developer mode, USB debugging and
  more before a session starts.
