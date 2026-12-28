/// Tells a part that fails now and then from one that does not work.
class FailureWatch {
  FailureWatch({this.limit = 5});

  /// This many failures in a row mean it does not work.
  final int limit;

  int _failures = 0;

  /// True once, when the limit is reached.
  bool failed() => ++_failures == limit;

  /// True once, when it works again after that.
  bool succeeded() {
    final wasBroken = _failures >= limit;
    _failures = 0;
    return wasBroken;
  }

  void reset() => _failures = 0;
}
