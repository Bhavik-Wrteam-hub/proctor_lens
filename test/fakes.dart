import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_commons/google_mlkit_commons.dart';
import 'package:proctor_lens/proctor_lens.dart';

/// Time that only passes when a test says so.
class FakeClock {
  Duration now = Duration.zero;

  Duration call() => now;

  void advance(int milliseconds) => now += Duration(milliseconds: milliseconds);
}

VisionFrame frameAt(
  Duration elapsed, {
  bool isMirrored = false,
  double brightness = 120,
  double contrast = 50,
}) => VisionFrame(
  bytes: Uint8List(6),
  width: 2,
  height: 2,
  bytesPerRow: 2,
  format: InputImageFormat.nv21,
  rotation: InputImageRotation.rotation270deg,
  isMirrored: isMirrored,
  elapsed: elapsed,
  brightness: brightness,
  contrast: contrast,
);

/// A camera that a test holds in its hand.
class FakeFrameSource implements FrameSource {
  final ValueNotifier<CameraController?> _controller = ValueNotifier(null);
  bool Function()? wantsFrame;
  void Function(VisionFrame frame)? onFrame;
  bool isOpen = false;
  bool isBroken = false;
  Duration openingTime = Duration.zero;
  int opened = 0;
  int closed = 0;

  @override
  ValueListenable<CameraController?> get controller => _controller;

  @override
  Future<void> open({
    required bool Function() wantsFrame,
    required void Function(VisionFrame frame) onFrame,
  }) async {
    if (openingTime > Duration.zero) await Future<void>.delayed(openingTime);
    if (isBroken) throw const ProctorCameraException('In use');
    opened++;
    isOpen = true;
    this.wantsFrame = wantsFrame;
    this.onFrame = onFrame;
  }

  @override
  Future<void> close() async {
    if (isOpen) closed++;
    isOpen = false;
  }

  /// Like the camera: a picture nobody wants is dropped.
  bool send(VisionFrame frame) {
    if (!isOpen || !wantsFrame!()) return false;
    onFrame!(frame);
    return true;
  }
}

class FakeFaceAnalyzer implements FaceAnalyzer {
  List<FaceObservation> faces = [];
  Object? error;
  bool isClosed = false;

  @override
  Future<List<FaceObservation>> analyze(VisionFrame frame) async {
    final error = this.error;
    if (error != null) throw error;
    return faces;
  }

  @override
  Future<void> close() async => isClosed = true;
}

class FakeObjectAnalyzer implements ObjectAnalyzer {
  List<ObjectObservation> objects = [];
  Object? error;
  double? minConfidence;

  @override
  Future<void> open(double minConfidence) async =>
      this.minConfidence = minConfidence;

  @override
  Future<List<ObjectObservation>> analyze(VisionFrame frame) async {
    final error = this.error;
    if (error != null) throw error;
    return objects;
  }

  @override
  Future<void> close() async {}
}

FaceObservation face({double yaw = 0, double pitch = 0, double size = 100}) =>
    FaceObservation(
      box: Rect.fromLTWH(0, 0, size, size),
      yaw: yaw,
      pitch: pitch,
    );

/// Everything a module reports.
List<ProctorEvent> record(ProctorModule module) {
  final events = <ProctorEvent>[];
  module.eventStream.listen(events.add);
  return events;
}

extension Types on List<ProctorEvent> {
  List<ProctorEventType> get types => [for (final event in this) event.type];
}

/// The phone: camera permission, and the native side of the package.
class FakePhone {
  FakePhone() {
    messenger.setMockMethodCallHandler(_permissions, (call) async {
      if (call.method == 'checkPermissionStatus') return cameraStatus;
      if (call.method == 'requestPermissions') {
        return {for (final p in call.arguments as List) p: cameraStatus};
      }
      return null;
    });
    messenger.setMockMethodCallHandler(_methods, (call) async {
      calls.add(call);
      return switch (call.method) {
        'getEnvironment' => environment,
        'setOverlaysHidden' => true,
        'encodeJpeg' => Uint8List.fromList([1, 2, 3]),
        'hasBundle' => bundles.contains(call.arguments),
        _ => null,
      };
    });
    messenger.setMockStreamHandler(
      _events,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          listens++;
          this.sink = sink;
        },
        onCancel: (_) {
          cancels++;
          sink = null;
        },
      ),
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(_permissions, null);
      messenger.setMockMethodCallHandler(_methods, null);
      messenger.setMockStreamHandler(_events, null);
    });
  }

  static const _permissions = MethodChannel(
    'flutter.baseflow.com/permissions/methods',
  );
  static const _methods = MethodChannel('proctor_lens');
  static const _events = EventChannel('proctor_lens/device_events');

  static const granted = 1;
  static const denied = 0;
  static const permanentlyDenied = 4;

  TestDefaultBinaryMessenger get messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  int cameraStatus = granted;
  Map<String, bool> environment = {};

  /// The models in the app, for iOS.
  Set<String> bundles = {};
  final List<MethodCall> calls = [];
  MockStreamHandlerEventSink? sink;
  int listens = 0;
  int cancels = 0;

  Future<void> signal(String name, {required bool isActive}) async {
    sink!.success({'signal': name, 'active': isActive});
    await settle();
  }
}

/// Lets everything that waits its turn go on.
Future<void> settle() => pumpEventQueue(times: 50);
