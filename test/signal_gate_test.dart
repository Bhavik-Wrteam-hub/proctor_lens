import 'package:flutter_test/flutter_test.dart';
import 'package:proctor_lens/src/util/failure_watch.dart';
import 'package:proctor_lens/src/util/signal_gate.dart';

void main() {
  SignalGate gate() => SignalGate(
    raiseAfter: const Duration(seconds: 2),
    clearAfter: const Duration(seconds: 1),
  );
  Duration at(int milliseconds) => Duration(milliseconds: milliseconds);

  test('one picture proves nothing', () {
    final g = gate();
    expect(g.update(true, at(0)), GateChange.none);
    expect(g.update(false, at(500)), GateChange.none);
    expect(g.update(false, at(1500)), GateChange.none);
    expect(g.update(true, at(9000)), GateChange.none);
    expect(g.isRaised, isFalse);
  });

  test('raises once when it holds, clears once when it is gone', () {
    final g = gate();
    expect(
      [
        for (var t = 0; t <= 4000; t += 500) g.update(true, at(t)),
      ].where((c) => c != GateChange.none),
      [GateChange.raised],
    );
    expect(g.update(false, at(4500)), GateChange.none);
    expect(g.update(false, at(5000)), GateChange.cleared);
    expect(g.lastDuration, at(4000));
    expect(g.update(false, at(5500)), GateChange.none);
  });

  test('a missed picture neither ends it nor starts the wait again', () {
    final g = gate();
    g.update(true, at(0));
    g.update(true, at(500));
    g.update(false, at(1000));
    g.update(true, at(1500));
    expect(g.update(true, at(2000)), GateChange.raised);
    g.update(false, at(2500));
    expect(g.update(true, at(3000)), GateChange.none);
    expect(g.isRaised, isTrue);
  });

  test('a signal that is mostly off does not raise', () {
    final g = gate();
    var t = 0;
    for (; t <= 90000; t += 900) {
      expect(g.update((t ~/ 900).isEven, at(t)), GateChange.none);
    }
    // and it does not hide what comes after it
    final changes = [
      for (final end = t + 6000; t < end; t += 500) g.update(true, at(t)),
    ];
    expect(changes, contains(GateChange.raised));
  });

  test('end reports only what had been raised', () {
    final g = gate()..update(true, at(0));
    expect(g.end(), isFalse);
    g
      ..update(true, at(1000))
      ..update(true, at(3000));
    expect(g.isRaised, isTrue);
    expect(g.end(), isTrue);
    expect(g.lastDuration, at(2000));
    expect(g.end(), isFalse);
  });

  test('failures count only in a row, and are told once', () {
    final watch = FailureWatch(limit: 3);
    expect([watch.failed(), watch.failed()], [false, false]);
    expect(watch.succeeded(), isFalse);
    expect(
      [watch.failed(), watch.failed(), watch.failed(), watch.failed()],
      [false, false, true, false],
    );
    expect(watch.succeeded(), isTrue);
    expect(watch.succeeded(), isFalse);
  });
}
