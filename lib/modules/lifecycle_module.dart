import 'package:flutter/widgets.dart';

import '../core/proctor_module.dart';
import '../events/event_types.dart';
import '../src/util/elapsed_clock.dart';

/// Reports when the app leaves the screen, loses the focus, and comes back,
/// with how long it was away.
class LifecycleModule extends ProctorModule with WidgetsBindingObserver {
  LifecycleModule({
    @visibleForTesting this._clock = systemElapsed,
    @visibleForTesting this._now = DateTime.now,
  });

  final ElapsedClock _clock;
  final DateTime Function() _now;

  @override
  String get name => 'LifecycleModule';

  bool _isStarted = false;
  _Away? _background;
  _Away? _inactive;

  @override
  void start() {
    if (_isStarted) return;
    _isStarted = true;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void stop() {
    _isStarted = false;
    _background = null;
    _inactive = null;
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  /// The longer of the two clocks: one stands still while the phone sleeps,
  /// the other can be set back by the person.
  int _millisecondsSince(_Away away) {
    final elapsed = (_clock() - away.elapsed).inMilliseconds;
    final onTheWall = _now().difference(away.time).inMilliseconds;
    return elapsed > onTheWall ? elapsed : onTheWall;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        // hidden and paused follow each other: that is one time away
        if (_background != null) return;
        _background = _Away(_clock(), _now());
        emit(
          ProctorEventType.appBackgrounded,
          message: 'App moved to background',
        );
      case AppLifecycleState.inactive:
        // On the way back from the background it passes here as well
        if (_background != null || _inactive != null) return;
        _inactive = _Away(_clock(), _now());
        emit(ProctorEventType.appInactive, message: 'App became inactive');
      case AppLifecycleState.resumed:
        final background = _background;
        final inactive = _inactive;
        if (background == null && inactive == null) return;
        _background = null;
        _inactive = null;
        emit(
          ProctorEventType.appResumed,
          message: background != null
              ? 'App resumed to foreground'
              : 'App has the focus again',
          metadata: background != null
              ? {
                  'background_duration_ms': _millisecondsSince(background),
                  'duration_ms': _millisecondsSince(background),
                }
              : {
                  'inactive_duration_ms': _millisecondsSince(inactive!),
                  'duration_ms': _millisecondsSince(inactive),
                },
        );
    }
  }
}

class _Away {
  const _Away(this.elapsed, this.time);

  final Duration elapsed;
  final DateTime time;
}
