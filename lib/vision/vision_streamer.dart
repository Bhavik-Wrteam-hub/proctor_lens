import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../core/proctor_module.dart';
import '../src/util/elapsed_clock.dart';
import '../src/util/proctor_log.dart';
import '../utils/device_utils.dart';
import 'frame_source.dart';
import 'vision_frame.dart';

/// Shares one camera between all modules that look at pictures.
///
/// * One picture at a time: the next one is taken when every module is done
///   with the last, so a slow phone looks less often instead of falling
///   behind.
/// * The camera is let go of when the app leaves the screen and opened again
///   when it comes back.
/// * If the pictures stop while the app is in front (another app took the
///   camera, or it crashed), [onInterrupted] is called and the camera is
///   opened again, until it works and [onResumed] is called.
class VisionStreamer with WidgetsBindingObserver {
  VisionStreamer({
    this._source,
    this._frameInterval,
    this.stallTimeout = const Duration(seconds: 6),
    @visibleForTesting this._clock = systemElapsed,
  });

  final ElapsedClock _clock;
  FrameSource? _source;
  Duration? _frameInterval;

  /// How long the camera may be silent before that counts as an interruption.
  final Duration stallTimeout;

  /// Used when the first module asks for a camera without naming a source.
  ResolutionPreset? customResolutionPreset;

  FrameSource get source =>
      _source ??= CameraFrameSource(resolution: customResolutionPreset);

  void Function(String reason)? onInterrupted;
  void Function(Duration duration)? onResumed;

  final List<VisionStreamerConsumer> _consumers = [];

  bool _isStarted = false;
  bool _isInForeground = true;
  bool _isBusy = false;
  bool _isOpening = false;
  int _session = 0;
  Duration? _lastTaken;
  Duration _lastDone = Duration.zero;
  Duration? _interruptedAt;
  int _failedAttempts = 0;
  Duration _nextAttempt = Duration.zero;
  Timer? _watchdog;
  Future<void> _queue = Future.value();

  bool get isStarted => _isStarted;

  bool get isInterrupted => _interruptedAt != null;

  /// The last picture looked at, for a snapshot. In memory only.
  VisionFrame? get lastFrame => _lastFrame;
  VisionFrame? _lastFrame;

  ValueListenable<CameraController?> get controller => source.controller;

  /// The time between two pictures: the shortest any module asks for.
  Duration get frameInterval =>
      _frameInterval ??
      DeviceUtils.getRecommendedFrameInterval(Platform.numberOfProcessors);

  void addConsumer(VisionStreamerConsumer consumer) {
    _consumers.add(consumer);
    final wanted = consumer.requestedFrameInterval;
    if (wanted != null &&
        (_frameInterval == null || wanted < _frameInterval!)) {
      _frameInterval = wanted;
    }
  }

  /// Opens the camera. Throws when it cannot be opened, so that a session
  /// never starts unwatched.
  Future<void> start() => _inTurn(() async {
    if (_isStarted) return;
    await _open();
    _isStarted = true;
    WidgetsBinding.instance.addObserver(this);
    _isInForeground = _isVisible(WidgetsBinding.instance.lifecycleState);
    _watchdog = Timer.periodic(const Duration(seconds: 1), (_) => _check());
  });

  Future<void> stop() => _inTurn(() async {
    _isStarted = false;
    _watchdog?.cancel();
    _watchdog = null;
    WidgetsBinding.instance.removeObserver(this);
    _interruptedAt = null;
    _failedAttempts = 0;
    await _close();
  });

  Future<void> dispose() => stop();

  /// Opening and closing a camera takes time and must not overlap.
  Future<void> _inTurn(Future<void> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _open() async {
    final session = ++_session;
    _isBusy = false;
    _lastTaken = null;
    _isOpening = true;
    try {
      await source.open(
        wantsFrame: () {
          if (session != _session || _isBusy) return false;
          final last = _lastTaken;
          return last == null || _clock() - last >= frameInterval;
        },
        onFrame: (frame) => _look(frame, session),
      );
    } finally {
      _isOpening = false;
      // A slow phone takes seconds to open its camera; that is no silence
      _lastDone = _clock();
    }
  }

  Future<void> _close() async {
    _session++;
    _isBusy = false;
    _lastFrame = null;
    for (final consumer in _consumers) {
      consumer.onFramesStopped();
    }
    await source.close();
  }

  Future<void> _look(VisionFrame frame, int session) async {
    if (session != _session || _isBusy) return;
    _isBusy = true;
    _lastTaken = _clock();
    _lastFrame = frame;
    try {
      await Future.wait([
        for (final consumer in _consumers) consumer.onFrame(frame),
      ]);
    } catch (e) {
      proctorLog(() => 'Camera: a module failed on a picture: $e');
    }
    // Something may have been stopped or restarted meanwhile
    if (session != _session) return;
    _isBusy = false;
    _lastDone = _clock();
    final interruptedAt = _interruptedAt;
    if (interruptedAt != null) {
      _interruptedAt = null;
      _failedAttempts = 0;
      onResumed?.call(_lastDone - interruptedAt);
    }
  }

  void _check() {
    if (!_isStarted || !_isInForeground) return;
    final now = _clock();
    if (now - _lastDone < stallTimeout) return;
    if (_interruptedAt == null) {
      _interruptedAt = _lastDone;
      _nextAttempt = now;
      onInterrupted?.call('No pictures from the camera');
    }
    if (_isOpening || now < _nextAttempt) return;
    // 6, 12, 24, then every 30 seconds
    _failedAttempts++;
    _nextAttempt =
        now +
        Duration(
          // the shift is kept small: a large one would run over to zero
          seconds: math.min(
            30,
            stallTimeout.inSeconds << math.min(_failedAttempts - 1, 5),
          ),
        );
    unawaited(_reopen());
  }

  Future<void> _reopen() => _inTurn(() async {
    if (!_isStarted || !_isInForeground) return;
    await _close();
    final lastDone = _lastDone;
    try {
      await _open();
      // Time for a first picture, before it would be closed again
      final earliest = _clock() + stallTimeout;
      if (_nextAttempt < earliest) _nextAttempt = earliest;
    } catch (e) {
      proctorLog(() => 'Camera: still not available: $e');
      if (_interruptedAt == null) {
        // Back from the background, and the camera is gone
        _interruptedAt = _clock();
        _nextAttempt = _clock() + stallTimeout;
        onInterrupted?.call('The camera could not be opened again');
      }
    } finally {
      // Only a picture counts as a sign of life
      if (_interruptedAt != null) _lastDone = lastDone;
    }
  });

  static bool _isVisible(AppLifecycleState? state) =>
      state == null ||
      state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isVisible = _isVisible(state);
    if (isVisible) {
      // On the way out and on the way back in the app is "inactive" for a
      // moment; the camera is opened once it is really in front again
      if (state != AppLifecycleState.resumed || _isInForeground) return;
      _isInForeground = true;
      _failedAttempts = 0;
      // The time away is not a silence of the camera
      _lastDone = _clock();
      unawaited(_reopen());
    } else if (_isInForeground) {
      _isInForeground = false;
      unawaited(
        _inTurn(() async {
          if (_isStarted && !_isInForeground) await _close();
        }),
      );
    }
  }
}

/// For a module that looks at the camera's pictures.
mixin VisionStreamerConsumer on ProctorModule {
  /// How often the module would like a picture; null leaves it to the phone.
  Duration? get requestedFrameInterval => null;

  /// The resolution the module would like; null leaves it to the phone.
  ResolutionPreset? get requestedResolution => null;

  /// Looks at one picture. The next comes when all modules are done.
  Future<void> onFrame(VisionFrame frame);

  /// The camera was closed: what was seen before says nothing about now.
  void onFramesStopped() {}
}
