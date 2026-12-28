/// What a sample did to a [SignalGate].
enum GateChange { none, raised, cleared }

/// Turns a flickering yes/no signal into steady "it started" / "it is over".
///
/// One camera frame proves little: a face is missed for a moment when someone
/// scratches their nose. The signal has to hold for [raiseAfter], in at least
/// [minSamples] samples and most of those taken, before it counts, and has to
/// be gone for [clearAfter] before it is over. A single missed frame then
/// neither ends a real alarm nor starts the wait again.
class SignalGate {
  SignalGate({
    required this.raiseAfter,
    required this.clearAfter,
    this.minSamples = 2,
  });

  final Duration raiseAfter;
  final Duration clearAfter;
  final int minSamples;

  static const double _minShare = 0.65;

  /// Older samples weigh less, or a long flicker would hide what follows.
  static const int _memory = 20;

  Duration? _since;
  Duration? _lastActive;
  int _activeSamples = 0;
  int _samples = 0;
  bool _isRaised = false;

  bool get isRaised => _isRaised;

  /// How long the signal has held, from the first to the last active sample.
  Duration get activeFor {
    final since = _since;
    final last = _lastActive;
    return since == null || last == null ? Duration.zero : last - since;
  }

  /// How long the period lasted that ended with [GateChange.cleared].
  Duration get lastDuration => _lastDuration;
  Duration _lastDuration = Duration.zero;

  /// Takes one sample, at [now] on a clock that only moves forward.
  GateChange update(bool isActive, Duration now) {
    if (_samples >= _memory) {
      _samples ~/= 2;
      _activeSamples ~/= 2;
    }
    if (isActive) {
      _since ??= now;
      _lastActive = now;
      _samples++;
      _activeSamples++;
      if (!_isRaised &&
          _activeSamples >= minSamples &&
          _activeSamples / _samples >= _minShare &&
          activeFor >= raiseAfter) {
        _isRaised = true;
        return GateChange.raised;
      }
      return GateChange.none;
    }

    final last = _lastActive;
    if (last == null) return GateChange.none;
    _samples++;
    if (now - last < clearAfter) return GateChange.none;

    final wasRaised = _isRaised;
    final duration = activeFor;
    reset();
    if (!wasRaised) return GateChange.none;
    _lastDuration = duration;
    return GateChange.cleared;
  }

  /// The samples have stopped, so nothing more can be said. True when that
  /// ends a period that had been raised; [lastDuration] says how long it was.
  bool end() {
    final wasRaised = _isRaised;
    if (wasRaised) _lastDuration = activeFor;
    reset();
    return wasRaised;
  }

  /// Starts afresh.
  void reset() {
    _since = null;
    _lastActive = null;
    _samples = 0;
    _activeSamples = 0;
    _isRaised = false;
  }
}
