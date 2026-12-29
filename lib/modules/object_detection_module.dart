import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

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

/// A kind of object to look for, under every name the model may give it.
class ObjectTarget {
  const ObjectTarget(this.name, this.labels, {this.minConfidence = 0.6});

  /// Reported as `label`.
  final String name;

  /// Names from the model's list of labels; case does not matter.
  final Set<String> labels;

  /// How sure the model has to be, from 0 to 1.
  final double minConfidence;

  static const ObjectTarget phone = ObjectTarget('phone', {
    'mobile phone',
    'telephone',
    'corded phone',
    // What the model often makes of a phone held sideways
    'handheld video game console',
  });
  static const ObjectTarget computer = ObjectTarget('computer', {
    'laptop',
    'tablet computer',
  });
  static const ObjectTarget book = ObjectTarget('book', {
    'book',
    'notebook',
    'magazine',
  }, minConfidence: 0.7);
  static const ObjectTarget headphones = ObjectTarget('headphones', {
    'headphones',
  }, minConfidence: 0.7);

  /// What does not belong in most exams.
  static const List<ObjectTarget> exam = [phone, computer, book, headphones];
}

/// A name the model gives something in the picture.
class ObjectObservation {
  const ObjectObservation(this.label, this.confidence);

  final String label;
  final double confidence;
}

/// Names what is in a picture. [MlKitObjectAnalyzer] does it on the phone;
/// give the module another one in a test.
abstract class ObjectAnalyzer {
  Future<void> open(double minConfidence);
  Future<List<ObjectObservation>> analyze(VisionFrame frame);
  Future<void> close();
}

/// Google ML Kit with the model that comes with this package. The pictures
/// stay on the phone.
class MlKitObjectAnalyzer implements ObjectAnalyzer {
  static const String _modelAsset =
      'packages/proctor_lens/assets/models/'
      'mobile_object_labeler_v1.tflite';

  ObjectDetector? _detector;

  @override
  Future<void> open(double minConfidence) async {
    if (_detector != null) return;
    await ProctorPlatform.instance.requireModels(
      'MLKitObjectDetectionCommonResources',
      module: 'ObjectDetection',
    );
    _detector = ObjectDetector(
      options: LocalObjectDetectorOptions(
        mode: DetectionMode.single,
        modelPath: await _copyModel(),
        classifyObjects: true,
        multipleObjects: true,
        confidenceThreshold: minConfidence,
      ),
    );
  }

  /// ML Kit reads the model from a file. A copy that is not complete, or from
  /// another version of the package, is replaced.
  static Future<String> _copyModel() async {
    final directory = await getApplicationSupportDirectory();
    final file = File(
      p.join(directory.path, 'proctor_lens', p.basename(_modelAsset)),
    );
    final data = await rootBundle.load(_modelAsset);
    if (await file.exists() && await file.length() == data.lengthInBytes) {
      return file.path;
    }
    await file.parent.create(recursive: true);
    final partial = File('${file.path}.part');
    await partial.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
    await partial.rename(file.path);
    return file.path;
  }

  @override
  Future<List<ObjectObservation>> analyze(VisionFrame frame) async => [
    for (final object in await _detector!.processImage(frame.toInputImage()))
      for (final label in object.labels)
        ObjectObservation(label.text, label.confidence),
  ];

  @override
  Future<void> close() async {
    await _detector?.close();
    _detector = null;
  }
}

/// Reports objects that do not belong in the session, such as a phone. Each
/// [targets] entry is followed by itself: a book that lies there all the time
/// does not hide a phone that comes in later.
class ObjectDetectionModule extends ProctorModule with VisionStreamerConsumer {
  ObjectDetectionModule({
    List<ObjectTarget> targets = ObjectTarget.exam,
    Map<String, double>? targetObjects,
    Duration raiseAfter = const Duration(milliseconds: 800),
    Duration cooldownDuration = const Duration(milliseconds: 1500),
    Duration? customMinFrameInterval,
    ResolutionPreset? customResolutionPreset,
    ObjectAnalyzer? analyzer,
  }) : targets = targetObjects == null
           ? targets
           : [
               for (final MapEntry(key: label, value: confidence)
                   in targetObjects.entries)
                 ObjectTarget(label, {label}, minConfidence: confidence),
             ],
       requestedFrameInterval = customMinFrameInterval,
       requestedResolution = customResolutionPreset,
       _analyzer = analyzer ?? MlKitObjectAnalyzer() {
    for (final target in this.targets) {
      _watches.add(
        _TargetWatch(
          target,
          SignalGate(raiseAfter: raiseAfter, clearAfter: cooldownDuration),
        ),
      );
    }
  }

  /// What is looked for. `targetObjects` is the short way to give them: the
  /// model's label, and how sure it has to be.
  final List<ObjectTarget> targets;

  @override
  final Duration? requestedFrameInterval;
  @override
  final ResolutionPreset? requestedResolution;

  final ObjectAnalyzer _analyzer;
  final List<_TargetWatch> _watches = [];
  final FailureWatch _failures = FailureWatch();

  @override
  String get name => 'ObjectDetection';

  @override
  Future<PermissionResult> checkPermissions() => CameraPermission.check();

  @override
  Future<PermissionResult> requestPermissions() => CameraPermission.request();

  @override
  Future<void> initialize() => _analyzer.open(
    targets.fold(1, (least, t) => math.min(least, t.minConfidence)),
  );

  @override
  void start() {
    _failures.reset();
    for (final watch in _watches) {
      watch.gate.reset();
    }
  }

  @override
  void stop() => onFramesStopped();

  @override
  Future<void> dispose() async {
    super.dispose();
    await _analyzer.close();
  }

  @override
  void onFramesStopped() {
    for (final watch in _watches) {
      if (watch.gate.end()) _emitLost(watch, isInterrupted: true);
    }
  }

  @override
  Future<void> onFrame(VisionFrame frame) async {
    final List<ObjectObservation> objects;
    try {
      objects = await _analyzer.analyze(frame);
    } catch (e) {
      proctorLog(() => '$name: $e');
      if (_failures.failed()) {
        emit(
          ProctorEventType.moduleError,
          message: 'Objects cannot be detected: $e',
          metadata: {'module': name},
        );
      }
      return;
    }
    if (_failures.succeeded()) {
      emit(
        ProctorEventType.moduleRecovered,
        message: 'Objects are detected again',
        metadata: {'module': name},
      );
    }
    for (final watch in _watches) {
      final confidence = watch.bestIn(objects);
      switch (watch.gate.update(confidence != null, frame.elapsed)) {
        case GateChange.raised:
          emit(
            ProctorEventType.objectDetected,
            message:
                '${watch.target.name} in view '
                '(${(confidence! * 100).round()}% sure)',
            metadata: {
              'label': watch.target.name,
              'confidence': double.parse(confidence.toStringAsFixed(2)),
            },
          );
        case GateChange.cleared:
          _emitLost(watch);
        case GateChange.none:
          break;
      }
    }
  }

  void _emitLost(_TargetWatch watch, {bool isInterrupted = false}) => emit(
    ProctorEventType.objectLost,
    message: '${watch.target.name} no longer in view',
    metadata: {
      'label': watch.target.name,
      'duration_ms': watch.gate.lastDuration.inMilliseconds,
      if (isInterrupted) 'interrupted': true,
    },
  );
}

class _TargetWatch {
  _TargetWatch(this.target, this.gate)
    : _labels = {for (final label in target.labels) label.toLowerCase()};

  final ObjectTarget target;
  final SignalGate gate;
  final Set<String> _labels;

  /// How sure the model is that it sees the target, or null when it does not.
  double? bestIn(List<ObjectObservation> objects) {
    double? best;
    for (final object in objects) {
      if (object.confidence < target.minConfidence) continue;
      if (!_labels.contains(object.label.toLowerCase())) continue;
      if (best == null || object.confidence > best) best = object.confidence;
    }
    return best;
  }
}
