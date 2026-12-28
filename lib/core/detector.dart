import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_commons/google_mlkit_commons.dart';

import '../events/event_types.dart';
import '../events/proctor_event.dart';
import '../modules/camera_blocked_module.dart';
import '../modules/face_detection_module.dart';
import '../modules/lifecycle_module.dart';
import '../modules/object_detection_module.dart';
import '../modules/overlay_guard_module.dart';
import '../modules/screen_capture_module.dart';
import '../modules/split_screen_module.dart';
import '../src/platform/method_channels.dart';
import '../src/util/elapsed_clock.dart';
import '../src/util/proctor_log.dart';
import '../vision/vision_streamer.dart';
import 'device_environment.dart';
import 'exceptions.dart';
import 'proctor_module.dart';
import 'permission_result.dart';

/// Watches a session and reports what happens, on [events].
///
/// ```dart
/// final detector = ProctorLens.exam();
/// detector.events.listen((event) => print(event));
///
/// final permission = await detector.requestPermissions();
/// if (permission.isGranted) await detector.start();
/// ```
class ProctorLens {
  /// Watches with the [modules] you choose. Those that look at pictures share
  /// one camera; give your own [visionStreamer] to set it up yourself.
  ProctorLens({
    required List<ProctorModule> modules,
    VisionStreamer? visionStreamer,
    @visibleForTesting this._clock = systemElapsed,
  }) : _modules = List.unmodifiable(modules) {
    final consumers = _modules.whereType<VisionStreamerConsumer>();
    if (consumers.isNotEmpty) {
      final streamer = _visionStreamer = visionStreamer ?? VisionStreamer();
      for (final consumer in consumers) {
        streamer
          ..addConsumer(consumer)
          ..customResolutionPreset ??= consumer.requestedResolution;
      }
      streamer
        ..onInterrupted = _reportInterrupted
        ..onResumed = _reportResumed;
    }
    for (final module in _modules) {
      _subscriptions.add(module.eventStream.listen(_report));
    }
  }

  /// Watches with every module, set up for an exam.
  factory ProctorLens.exam({List<ObjectTarget> objects = ObjectTarget.exam}) =>
      ProctorLens(
        modules: [
          LifecycleModule(),
          SplitScreenModule(),
          ScreenCaptureModule(),
          OverlayGuardModule(),
          CameraBlockedModule(),
          FaceDetectionModule(),
          if (objects.isNotEmpty) ObjectDetectionModule(targets: objects),
        ],
      );

  /// Where the package writes notes for developers. Nothing is written by
  /// default, in debug builds neither.
  static void Function(String message)? get logger => proctorLogger;
  static set logger(void Function(String message)? value) =>
      proctorLogger = value;

  /// Whether the phone has a camera at all, without opening it.
  static Future<bool> isCameraAvailable() async {
    try {
      return (await availableCameras()).isNotEmpty;
    } on CameraException {
      return false;
    }
  }

  /// How the phone is set up right now, to read before a session starts.
  static Future<DeviceEnvironment> checkEnvironment() =>
      ProctorPlatform.instance.getEnvironment();

  final List<ProctorModule> _modules;
  final ElapsedClock _clock;
  final List<StreamSubscription<ProctorEvent>> _subscriptions = [];
  final StreamController<ProctorEvent> _eventController =
      StreamController<ProctorEvent>.broadcast();
  final Set<ProctorModule> _initialized = {};

  VisionStreamer? _visionStreamer;
  Future<void> _queue = Future.value();
  bool _isRunning = false;
  bool _hasBegun = false;
  bool _isDisposed = false;
  int _sequence = 0;
  Duration? _startedAt;

  /// The shared camera; null when no module looks at pictures.
  VisionStreamer? get visionStreamer => _visionStreamer;

  bool get isRunning => _isRunning;

  /// Everything that happens. Listen before [start]: what is wrong at the
  /// start, split screen for example, is reported at once.
  Stream<ProctorEvent> get events => _eventController.stream;

  Future<PermissionResult> checkPermissions() =>
      _firstDenied((module) => module.checkPermissions());

  Future<PermissionResult> requestPermissions() =>
      _firstDenied((module) => module.requestPermissions());

  Future<PermissionResult> _firstDenied(
    Future<PermissionResult> Function(ProctorModule module) ask,
  ) async {
    for (final module in _modules) {
      final result = await ask(module);
      if (!result.isGranted) return result;
    }
    return const PermissionResult.granted();
  }

  /// Starts watching. Does nothing when it is on already.
  ///
  /// It is all or nothing: when a part cannot start, everything is stopped
  /// again and a [ProctorException] says why.
  Future<void> start() => _inTurn(() async {
    if (_isDisposed) throw StateError('The detector was disposed.');
    if (_isRunning) return;
    final permission = await checkPermissions();
    if (!permission.isGranted) {
      throw ProctorPermissionException(
        'Required permission "${permission.deniedPermission}" not '
        'granted. Call requestPermissions() first.',
      );
    }
    _startedAt ??= _clock();
    _report(
      ProctorEvent(
        type: ProctorEventType.monitoringStarted,
        message: 'Monitoring starts',
        metadata: {
          'modules': [for (final module in _modules) module.name],
        },
      ),
    );
    _hasBegun = true;
    try {
      for (final module in _modules) {
        await _run(module, () async {
          if (!_initialized.contains(module)) {
            await module.initialize();
            _initialized.add(module);
          }
          await module.start();
        });
      }
      await _visionStreamer?.start();
      _isRunning = true;
    } catch (_) {
      await _stopAll();
      rethrow;
    }
  });

  Future<void> _run(
    ProctorModule module,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } on ProctorException {
      rethrow;
    } on MissingPluginException {
      throw ProctorModuleException(
        module.name,
        'Not supported on this platform.',
      );
    } catch (e) {
      throw ProctorModuleException(module.name, '$e');
    }
  }

  /// Stops watching and lets go of the camera. [start] can follow.
  Future<void> stop() => _inTurn(_stopAll);

  Future<void> _stopAll() async {
    _isRunning = false;
    // The camera first: what it had going on is reported as over
    await _visionStreamer?.stop();
    for (final module in _modules) {
      try {
        await module.stop();
      } catch (e) {
        proctorLog(() => '${module.name}: could not be stopped: $e');
      }
    }
    if (!_hasBegun) return;
    _hasBegun = false;
    _report(
      ProctorEvent(
        type: ProctorEventType.monitoringStopped,
        message: 'Monitoring stops',
      ),
    );
  }

  /// Stops for good and frees everything.
  Future<void> dispose() => _inTurn(() async {
    if (_isDisposed) return;
    _isDisposed = true;
    await _stopAll();
    for (final module in _modules) {
      try {
        await module.dispose();
      } catch (e) {
        proctorLog(() => '${module.name}: could not be disposed: $e');
      }
    }
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _eventController.close();
  });

  /// The last picture the camera took, as an upright JPEG, for whoever
  /// reviews the session. Null while the camera is closed.
  ///
  /// The package never stores or sends pictures. Ask for consent before you
  /// do: it is a picture of a person, often of a child.
  Future<Uint8List?> captureSnapshot({
    int maxSide = 640,
    int quality = 70,
  }) async {
    final frame = _visionStreamer?.lastFrame;
    if (frame == null) return null;
    return ProctorPlatform.instance.encodeJpeg(
      bytes: frame.bytes,
      width: frame.width,
      height: frame.height,
      bytesPerRow: frame.bytesPerRow,
      // iOS hands its pictures over upright
      rotation: defaultTargetPlatform == TargetPlatform.iOS
          ? 0
          : frame.rotation.rawValue,
      isMirrored: frame.isMirrored,
      maxSide: maxSide,
      quality: quality,
    );
  }

  /// Starting and stopping take time and must not overlap.
  Future<void> _inTurn(Future<void> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  void _report(ProctorEvent event) {
    if (_eventController.isClosed) return;
    final startedAt = _startedAt;
    _eventController.add(
      event.stamped(
        sequence: ++_sequence,
        elapsed: startedAt == null ? Duration.zero : _clock() - startedAt,
      ),
    );
  }

  void _reportInterrupted(String reason) => _report(
    ProctorEvent(type: ProctorEventType.monitoringInterrupted, message: reason),
  );

  void _reportResumed(Duration duration) => _report(
    ProctorEvent(
      type: ProctorEventType.monitoringResumed,
      message: 'The camera is back',
      metadata: {'duration_ms': duration.inMilliseconds},
    ),
  );
}
