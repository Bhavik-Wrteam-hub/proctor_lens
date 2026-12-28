import 'package:camera/camera.dart';

import '../core/proctor_module.dart';
import '../core/permission_result.dart';
import '../events/event_types.dart';
import '../src/platform/camera_permission.dart';
import '../src/util/signal_gate.dart';
import '../vision/vision_frame.dart';
import '../vision/vision_streamer.dart';

/// Reports a camera that sees next to nothing: a finger or tape over it, the
/// phone lying on its face, or a dark room.
class CameraBlockedModule extends ProctorModule with VisionStreamerConsumer {
  CameraBlockedModule({
    this.minBrightness = 18,
    this.minContrast = 7,
    Duration raiseAfter = const Duration(seconds: 2),
    Duration clearAfter = const Duration(seconds: 1),
    this.requestedFrameInterval,
    this.requestedResolution,
  }) : _gate = SignalGate(raiseAfter: raiseAfter, clearAfter: clearAfter);

  /// Darker than this on average (0 to 255) is too dark to see anyone.
  final double minBrightness;

  /// Flatter than this is one colour from edge to edge.
  final double minContrast;

  @override
  final Duration? requestedFrameInterval;
  @override
  final ResolutionPreset? requestedResolution;

  final SignalGate _gate;

  @override
  String get name => 'CameraBlockedModule';

  @override
  Future<PermissionResult> checkPermissions() => CameraPermission.check();

  @override
  Future<PermissionResult> requestPermissions() => CameraPermission.request();

  @override
  void start() => _gate.reset();

  @override
  void stop() => onFramesStopped();

  @override
  void onFramesStopped() {
    if (_gate.end()) _emitCleared(isInterrupted: true);
  }

  void _emitCleared({bool isInterrupted = false}) => emit(
    ProctorEventType.cameraCleared,
    message: isInterrupted ? 'The camera was closed' : 'The camera sees again',
    metadata: {
      'duration_ms': _gate.lastDuration.inMilliseconds,
      if (isInterrupted) 'interrupted': true,
    },
  );

  @override
  Future<void> onFrame(VisionFrame frame) async {
    final isBlocked =
        frame.brightness < minBrightness || frame.contrast < minContrast;
    switch (_gate.update(isBlocked, frame.elapsed)) {
      case GateChange.raised:
        emit(
          ProctorEventType.cameraBlocked,
          message: 'The camera is covered or the room is dark',
          metadata: {
            'brightness': frame.brightness.round(),
            'contrast': frame.contrast.round(),
          },
        );
      case GateChange.cleared:
        _emitCleared();
      case GateChange.none:
        break;
    }
  }
}
