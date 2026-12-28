import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/device_environment.dart';
import '../../core/proctor_module.dart';
import '../../events/event_types.dart';
import '../platform/method_channels.dart';
import 'elapsed_clock.dart';

/// How one on/off signal of the phone is reported.
class DeviceSignalEvents {
  const DeviceSignalEvents({
    required this.started,
    required this.stopped,
    required this.startedMessage,
    required this.stoppedMessage,
    required this.read,
  });

  final ProctorEventType started;
  final ProctorEventType stopped;
  final String startedMessage;
  final String stoppedMessage;

  /// Whether it is on already when monitoring starts.
  final bool Function(DeviceEnvironment environment) read;
}

/// A module that reports signals of the phone, each only when it changes.
abstract class DeviceSignalModule extends ProctorModule {
  DeviceSignalModule({@visibleForTesting this._clock = systemElapsed});

  final ElapsedClock _clock;

  Map<DeviceSignal, DeviceSignalEvents> get signals;

  /// For signals that are a moment, not a state.
  void onMoment(DeviceSignal signal) {}

  StreamSubscription<DeviceEvent>? _subscription;
  final Map<DeviceSignal, Duration> _activeSince = {};

  @override
  Future<void> start() async {
    if (_subscription != null) return;
    final platform = ProctorPlatform.instance;
    _subscription = platform.deviceEvents.listen(
      (event) => _handle(event.signal, event.isActive),
      onError: (Object e) => emit(
        ProctorEventType.moduleError,
        message: '$name cannot watch the device: $e',
        metadata: {'module': name},
      ),
    );
    // What is on already when monitoring starts counts too
    final environment = await platform.getEnvironment();
    if (_subscription == null) return;
    signals.forEach((signal, events) {
      if (events.read(environment)) _handle(signal, true);
    });
  }

  void _handle(DeviceSignal signal, bool isActive) {
    final events = signals[signal];
    if (events == null) {
      if (isActive) onMoment(signal);
      return;
    }
    final since = _activeSince[signal];
    if (isActive && since == null) {
      _activeSince[signal] = _clock();
      emit(events.started, message: events.startedMessage);
    } else if (!isActive && since != null) {
      _activeSince.remove(signal);
      emit(
        events.stopped,
        message: events.stoppedMessage,
        metadata: {'duration_ms': (_clock() - since).inMilliseconds},
      );
    }
  }

  @override
  Future<void> stop() async {
    final subscription = _subscription;
    _subscription = null;
    _activeSince.clear();
    await subscription?.cancel();
  }

  @override
  Future<void> dispose() async {
    await stop();
    super.dispose();
  }
}
