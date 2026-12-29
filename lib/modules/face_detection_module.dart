import 'dart:io';
import 'dart:ui' show Rect;

import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import '../core/proctor_module.dart';
import '../core/permission_result.dart';
import '../events/event_types.dart';
import '../src/platform/camera_permission.dart';
import '../src/platform/method_channels.dart';
import '../src/util/failure_watch.dart';
import '../src/util/proctor_log.dart';
import '../src/util/signal_gate.dart';
import '../vision/vision_frame.dart';
import '../vision/vision_streamer.dart';

/// A face in a picture.
class FaceObservation {
  const FaceObservation({required this.box, this.yaw, this.pitch});

  final Rect box;

  /// Degrees the head is turned; positive is to the right of the picture.
  final double? yaw;

  /// Degrees the head is tilted; positive is up.
  final double? pitch;
}

/// Finds the faces in a picture. [MlKitFaceAnalyzer] does it on the phone;
/// give the module another one in a test.
abstract class FaceAnalyzer {
  Future<List<FaceObservation>> analyze(VisionFrame frame);
  Future<void> close();
}

/// Google ML Kit's face detection. The pictures stay on the phone.
class MlKitFaceAnalyzer implements FaceAnalyzer {
  MlKitFaceAnalyzer({required double minFaceSize})
    : _detector = FaceDetector(
        options: FaceDetectorOptions(
          performanceMode: Platform.numberOfProcessors > 6
              ? FaceDetectorMode.accurate
              : FaceDetectorMode.fast,
          minFaceSize: minFaceSize,
        ),
      );

  final FaceDetector _detector;

  @override
  Future<List<FaceObservation>> analyze(VisionFrame frame) async => [
    for (final face in await _detector.processImage(frame.toInputImage()))
      FaceObservation(
        box: face.boundingBox,
        yaw: face.headEulerAngleY,
        pitch: face.headEulerAngleX,
      ),
  ];

  @override
  Future<void> close() => _detector.close();
}

/// Reports whether someone is there, whether they are alone, and whether they
/// look away.
///
/// "Looking away" is the turn of the head, not of the eyes. It is measured
/// from how the person sits at the start ([calibrate]), because a phone flat
/// on a desk sees everyone from below.
class FaceDetectionModule extends ProctorModule with VisionStreamerConsumer {
  FaceDetectionModule({
    this.yawThreshold = 25.0,
    this.pitchThreshold = 20.0,
    this.minFaceSize = 0.1,
    this.calibrate = true,
    Duration faceLostAfter = const Duration(seconds: 2),
    Duration multipleFacesAfter = const Duration(seconds: 1),
    Duration gazeAwayAfter = const Duration(milliseconds: 2500),
    Duration clearAfter = const Duration(seconds: 1),
    Duration? customMinFrameInterval,
    ResolutionPreset? customResolutionPreset,
    this._analyzer,
  }) : requestedFrameInterval = customMinFrameInterval,
       requestedResolution = customResolutionPreset,
       _absent = SignalGate(raiseAfter: faceLostAfter, clearAfter: clearAfter),
       _multiple = SignalGate(
         raiseAfter: multipleFacesAfter,
         clearAfter: clearAfter,
       ),
       _away = SignalGate(raiseAfter: gazeAwayAfter, clearAfter: clearAfter);

  /// Degrees to the side that count as looking away.
  final double yawThreshold;

  /// Degrees up or down that count as looking away.
  final double pitchThreshold;

  /// The smallest face looked for, as a share of the picture's width.
  final double minFaceSize;

  /// Measure from how the person sits in the first moments.
  final bool calibrate;

  @override
  final Duration? requestedFrameInterval;
  @override
  final ResolutionPreset? requestedResolution;

  // How far the starting position can shift the limits. Without a cap,
  // starting while looking at a neighbour would make that "straight ahead".
  static const double _maxYawShift = 12;
  static const double _maxPitchShift = 20;
  static const int _calibrationSamples = 5;

  final SignalGate _absent;
  final SignalGate _multiple;
  final SignalGate _away;
  final FailureWatch _failures = FailureWatch();
  FaceAnalyzer? _analyzer;

  bool _hasSeenFace = false;
  Duration? _lostAt;
  final List<FaceObservation> _calibration = [];
  double _neutralYaw = 0;
  double _neutralPitch = 0;
  List<String> _directions = const [];

  @override
  String get name => 'FaceDetection';

  @override
  Future<PermissionResult> checkPermissions() => CameraPermission.check();

  @override
  Future<PermissionResult> requestPermissions() => CameraPermission.request();

  @override
  Future<void> initialize() async {
    if (_analyzer != null) return;
    await ProctorPlatform.instance.requireModels(
      'GoogleMVFaceDetectorResources',
      module: name,
    );
    _analyzer = MlKitFaceAnalyzer(minFaceSize: minFaceSize);
  }

  @override
  void start() {
    _hasSeenFace = false;
    _lostAt = null;
    _calibration.clear();
    _neutralYaw = 0;
    _neutralPitch = 0;
    _failures.reset();
    onFramesStopped();
  }

  @override
  void stop() => onFramesStopped();

  @override
  Future<void> dispose() async {
    super.dispose();
    await _analyzer?.close();
    _analyzer = null;
  }

  @override
  void onFramesStopped() {
    // A lost face stays lost until one is seen
    _absent.reset();
    if (_multiple.end()) _emitMultipleCleared(isInterrupted: true);
    if (_away.end()) _emitNormalGaze(isInterrupted: true);
  }

  @override
  Future<void> onFrame(VisionFrame frame) async {
    final analyzer = _analyzer;
    if (analyzer == null) return;
    final List<FaceObservation> faces;
    try {
      faces = await analyzer.analyze(frame);
    } catch (e) {
      proctorLog(() => '$name: $e');
      if (_failures.failed()) {
        emit(
          ProctorEventType.moduleError,
          message: 'Faces cannot be detected: $e',
          metadata: {'module': name},
        );
      }
      return;
    }
    if (_failures.succeeded()) {
      emit(
        ProctorEventType.moduleRecovered,
        message: 'Faces are detected again',
        metadata: {'module': name},
      );
    }
    _checkPresence(faces, frame.elapsed);
    _checkCompany(faces, frame.elapsed);
    _checkGaze(faces, frame);
  }

  void _checkPresence(List<FaceObservation> faces, Duration now) {
    final change = _absent.update(faces.isEmpty, now);
    if (change == GateChange.raised && _lostAt == null) {
      _lostAt = now - _absent.activeFor;
      emit(ProctorEventType.faceLost, message: 'No face in view');
      if (_away.end()) _emitNormalGaze(isInterrupted: true);
    }
    if (faces.isEmpty) return;
    final lostAt = _lostAt;
    // One picture with a face does not end a loss, but does start a session
    if (lostAt == null ? _hasSeenFace : _absent.isRaised) return;
    _hasSeenFace = true;
    _lostAt = null;
    emit(
      ProctorEventType.faceDetected,
      message: 'Face in view',
      metadata: {
        'faceCount': faces.length,
        if (lostAt != null) 'duration_ms': (now - lostAt).inMilliseconds,
      },
    );
  }

  void _checkCompany(List<FaceObservation> faces, Duration now) {
    switch (_multiple.update(faces.length > 1, now)) {
      case GateChange.raised:
        emit(
          ProctorEventType.multipleFacesDetected,
          message: '${faces.length} faces in view',
          metadata: {'faceCount': faces.length},
        );
      case GateChange.cleared:
        _emitMultipleCleared();
      case GateChange.none:
        break;
    }
  }

  void _emitMultipleCleared({bool isInterrupted = false}) => emit(
    ProctorEventType.multipleFacesCleared,
    message: 'No longer more than one face in view',
    metadata: {
      'duration_ms': _multiple.lastDuration.inMilliseconds,
      if (isInterrupted) 'interrupted': true,
    },
  );

  void _checkGaze(List<FaceObservation> faces, VisionFrame frame) {
    if (faces.isEmpty) return;
    // The person taking part is the one closest to the camera
    final face = faces.reduce((a, b) => _area(a) >= _area(b) ? a : b);
    final yaw = face.yaw;
    final pitch = face.pitch;
    if (yaw == null || pitch == null) return;

    if (calibrate && _calibration.length < _calibrationSamples) {
      if (faces.length == 1) _calibration.add(face);
      if (_calibration.length == _calibrationSamples) {
        _neutralYaw = _median([
          for (final f in _calibration) f.yaw!,
        ]).clamp(-_maxYawShift, _maxYawShift);
        _neutralPitch = _median([
          for (final f in _calibration) f.pitch!,
        ]).clamp(-_maxPitchShift, _maxPitchShift);
      }
      return;
    }

    final turned = yaw - _neutralYaw;
    final tilted = pitch - _neutralPitch;
    final directions = [
      // The right of an unmirrored picture is the person's left
      if (turned > yawThreshold) frame.isMirrored ? 'Right' : 'Left',
      if (turned < -yawThreshold) frame.isMirrored ? 'Left' : 'Right',
      if (tilted > pitchThreshold) 'Up',
      if (tilted < -pitchThreshold) 'Down',
    ];
    final wasRaised = _away.isRaised;
    final change = _away.update(directions.isNotEmpty, frame.elapsed);
    final metadata = {
      'yaw': turned.round(),
      'pitch': tilted.round(),
      'directions': directions,
    };
    if (change == GateChange.raised) {
      _directions = directions;
      emit(
        ProctorEventType.suspiciousGaze,
        message: 'Looking away: ${directions.join(' and ')}',
        metadata: metadata,
      );
    } else if (change == GateChange.cleared) {
      _emitNormalGaze();
    } else if (wasRaised &&
        directions.isNotEmpty &&
        directions.join() != _directions.join()) {
      _directions = directions;
      emit(
        ProctorEventType.gazeShifted,
        message: 'Now looking: ${directions.join(' and ')}',
        metadata: metadata,
      );
    }
  }

  void _emitNormalGaze({bool isInterrupted = false}) => emit(
    ProctorEventType.normalGaze,
    message: isInterrupted ? 'The face is out of view' : 'Looking ahead again',
    metadata: {
      'duration_ms': _away.lastDuration.inMilliseconds,
      if (isInterrupted) 'interrupted': true,
    },
  );

  static double _area(FaceObservation face) => face.box.width * face.box.height;

  static double _median(List<double> values) =>
      (values..sort())[values.length ~/ 2];
}
