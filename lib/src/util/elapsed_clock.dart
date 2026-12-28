/// Time that only moves forward, whatever happens to the phone's clock.
typedef ElapsedClock = Duration Function();

final Stopwatch _stopwatch = Stopwatch()..start();

Duration systemElapsed() => _stopwatch.elapsed;
