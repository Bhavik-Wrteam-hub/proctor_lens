import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proctor_lens/proctor_lens.dart';

import 'fakes.dart';

class _Looker extends ProctorModule with VisionStreamerConsumer {
  _Looker({this.requestedFrameInterval});

  @override
  final Duration? requestedFrameInterval;
  int seen = 0;
  int stopped = 0;
  Completer<void>? hold;

  @override
  String get name => 'Looker';

  @override
  Future<void> onFrame(VisionFrame frame) async {
    seen++;
    await hold?.future;
  }

  @override
  void onFramesStopped() => stopped++;

  @override
  void start() {}

  @override
  void stop() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeFrameSource camera;
  late _Looker looker;
  late VisionStreamer streamer;
  late List<String> notes;

  /// Runs [body] with a clock that follows the fake time.
  void watch(
    void Function(FakeAsync async, void Function(int seconds) film) body,
  ) => fakeAsync((async) {
    camera = FakeFrameSource();
    looker = _Looker(requestedFrameInterval: const Duration(milliseconds: 500));
    notes = [];
    streamer = VisionStreamer(source: camera, clock: () => async.elapsed)
      ..addConsumer(looker)
      ..onInterrupted = ((_) => notes.add('interrupted'))
      ..onResumed = ((time) => notes.add('resumed ${time.inSeconds}'));
    streamer.start();
    async.flushMicrotasks();

    // The camera takes ten pictures a second
    void film(int seconds) {
      for (var i = 0; i < seconds * 10; i++) {
        camera.send(frameAt(async.elapsed));
        async.elapse(const Duration(milliseconds: 100));
      }
    }

    body(async, film);
    looker.hold?.complete();
    streamer.dispose();
    async.flushMicrotasks();
    expect(async.pendingTimers, isEmpty, reason: 'nothing runs on');
    expect(camera.isOpen, isFalse);
  });

  void go(FakeAsync async, List<AppLifecycleState> states) {
    states.forEach(streamer.didChangeAppLifecycleState);
    async.flushMicrotasks();
  }

  test('looks as often as asked, not at every picture', () {
    watch((async, film) {
      film(10);
      expect(looker.seen, 20);
      expect(notes, isEmpty);
    });
  });

  test('a slow phone looks less often instead of falling behind', () {
    watch((async, film) {
      looker.hold = Completer();
      film(3);
      expect(looker.seen, 1);
      looker.hold!.complete();
      looker.hold = null;
      async.flushMicrotasks();
      film(1);
      expect(looker.seen, 3);
    });
  });

  test('the camera closes in the background and opens on return', () {
    watch((async, film) {
      film(2);
      go(async, [AppLifecycleState.inactive]);
      expect(camera.isOpen, isTrue, reason: 'the shade is not leaving');
      go(async, [AppLifecycleState.hidden, AppLifecycleState.paused]);
      expect(camera.isOpen, isFalse);
      expect(streamer.lastFrame, isNull);
      expect(looker.stopped, greaterThan(0));
      async.elapse(const Duration(minutes: 5));
      go(async, [AppLifecycleState.hidden, AppLifecycleState.inactive]);
      expect(camera.isOpen, isFalse);
      go(async, [AppLifecycleState.resumed]);
      expect(camera.isOpen, isTrue);
      final before = looker.seen;
      film(2);
      expect(looker.seen, before + 4);
      expect(notes, isEmpty, reason: 'the time away is not a camera failure');
    });
  });

  test('a camera that falls silent is reported and opened again', () {
    watch((async, film) {
      film(3);
      async.elapse(const Duration(seconds: 7));
      expect(notes, ['interrupted']);
      expect(streamer.isInterrupted, isTrue);
      expect(camera.opened, greaterThan(1));
      film(1);
      expect(notes, hasLength(2));
      expect(notes.last, startsWith('resumed'));
      expect(streamer.isInterrupted, isFalse);
    });
  });

  test('a camera taken by another app is asked for until it is back', () {
    watch((async, film) {
      film(1);
      camera
        ..isBroken = true
        ..isOpen = false;
      // two hours: the wait between two tries must never run out of hand
      async.elapse(const Duration(hours: 2));
      expect(notes, ['interrupted']);
      camera.isBroken = false;
      async.elapse(const Duration(seconds: 31));
      expect(camera.isOpen, isTrue);
      final opened = camera.opened;
      film(1);
      expect(camera.opened, opened);
      expect(notes, ['interrupted', startsWith('resumed 72')]);
    });
  });

  test('a camera that opens slowly is not a silent one', () {
    fakeAsync((async) {
      final slow = FakeFrameSource()..openingTime = const Duration(seconds: 7);
      final notes = <String>[];
      final streamer = VisionStreamer(source: slow, clock: () => async.elapsed)
        ..addConsumer(_Looker())
        ..onInterrupted = notes.add;
      streamer.start();
      async.elapse(const Duration(seconds: 9));
      expect(slow.isOpen, isTrue);
      expect(notes, isEmpty);

      // The same after a time in the background: nothing is watched for 7
      // seconds, so that is told, but the camera is not opened twice for it
      streamer.didChangeAppLifecycleState(AppLifecycleState.paused);
      async.flushMicrotasks();
      streamer.didChangeAppLifecycleState(AppLifecycleState.resumed);
      async.elapse(const Duration(seconds: 8));
      expect(notes, hasLength(1));
      expect(slow.opened, 2);
      slow.send(frameAt(async.elapsed));
      async.flushMicrotasks();
      expect(streamer.isInterrupted, isFalse);
      streamer.dispose();
      async.flushMicrotasks();
    });
  });

  test('a camera that is gone after the background is reported', () {
    watch((async, film) {
      film(1);
      go(async, [AppLifecycleState.hidden, AppLifecycleState.paused]);
      camera.isBroken = true;
      go(async, [AppLifecycleState.resumed]);
      expect(notes, ['interrupted']);
      camera.isBroken = false;
      async.elapse(const Duration(seconds: 13));
      film(1);
      expect(notes, hasLength(2));
    });
  });

  test('a module that hangs does not end the monitoring', () {
    watch((async, film) {
      looker.hold = Completer();
      film(8);
      expect(notes, ['interrupted']);
      looker.hold = null;
      film(13);
      expect(notes, hasLength(2));
    });
  });

  test('leaving and returning quickly ends with an open camera', () {
    watch((async, film) {
      for (var i = 0; i < 10; i++) {
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          streamer.didChangeAppLifecycleState(state);
        }
      }
      async.flushMicrotasks();
      expect(camera.isOpen, isTrue);
      final before = looker.seen;
      film(1);
      expect(looker.seen, before + 2);
    });
  });
}
