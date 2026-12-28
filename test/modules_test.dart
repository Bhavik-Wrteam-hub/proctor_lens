import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proctor_lens/proctor_lens.dart';

import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('faces', () {
    late FakeFaceAnalyzer analyzer;
    late FaceDetectionModule module;
    late List<ProctorEvent> events;
    late FakeClock clock;
    var isMirrored = false;

    Future<void> show(List<FaceObservation> faces, {int seconds = 1}) async {
      analyzer.faces = faces;
      for (var i = 0; i < seconds * 2; i++) {
        await module.onFrame(frameAt(clock.now, isMirrored: isMirrored));
        clock.advance(500);
      }
    }

    Future<void> begin({bool calibrate = true}) async {
      isMirrored = false;
      clock = FakeClock();
      analyzer = FakeFaceAnalyzer();
      module = FaceDetectionModule(analyzer: analyzer, calibrate: calibrate);
      events = record(module);
      await module.initialize();
      module.start();
    }

    setUp(begin);

    test('someone sitting still gives one event', () async {
      await show([face(yaw: 3)], seconds: 60);
      expect(events.types, [ProctorEventType.faceDetected]);
    });

    test('a face lost and found, with the time', () async {
      await show([face()], seconds: 5);
      await show([], seconds: 10);
      await show([face()], seconds: 5);
      expect(events.types, [
        ProctorEventType.faceDetected,
        ProctorEventType.faceLost,
        ProctorEventType.faceDetected,
      ]);
      expect(
        events.last.metadata!['duration_ms'],
        inInclusiveRange(9500, 11500),
      );
    });

    test('a blink of the detector is not a lost face', () async {
      await show([face()], seconds: 5);
      for (var i = 0; i < 10; i++) {
        await show([], seconds: 1);
        await show([face()], seconds: 2);
      }
      expect(events.types, [ProctorEventType.faceDetected]);
    });

    test('nobody there from the start', () async {
      await show([], seconds: 5);
      expect(events.types, [ProctorEventType.faceLost]);
      // a glimpse does not end it
      await module.onFrame(frameAt(clock.now));
      analyzer.faces = [face()];
      await module.onFrame(frameAt(clock.now));
      expect(events.types, [ProctorEventType.faceLost]);
      await show([face()], seconds: 3);
      expect(events.types.last, ProctorEventType.faceDetected);
      expect(events, hasLength(2));
    });

    test('a second person', () async {
      await show([face()], seconds: 5);
      await show([face(), face(size: 60)], seconds: 4);
      await show([face()], seconds: 3);
      expect(events.types, [
        ProctorEventType.faceDetected,
        ProctorEventType.multipleFacesDetected,
        ProctorEventType.multipleFacesCleared,
      ]);
      expect(events[1].metadata!['faceCount'], 2);
    });

    test('left and right are the person\'s own, mirrored or not', () async {
      Future<Object?> direction({
        required double yaw,
        required bool mirrored,
      }) async {
        await begin();
        isMirrored = mirrored;
        await show([face()], seconds: 5);
        await show([face(yaw: yaw)], seconds: 5);
        return events
            .singleWhere((e) => e.type == ProctorEventType.suspiciousGaze)
            .metadata!['directions'];
      }

      expect(await direction(yaw: 40, mirrored: false), ['Left']);
      expect(await direction(yaw: -40, mirrored: false), ['Right']);
      expect(await direction(yaw: 40, mirrored: true), ['Right']);
      expect(await direction(yaw: -40, mirrored: true), ['Left']);
    });

    test('up is up, and the way back is told', () async {
      await show([face()], seconds: 5);
      await show([face(pitch: 30)], seconds: 5);
      await show([face(pitch: -30)], seconds: 2);
      await show([face()], seconds: 3);
      expect(events.types, [
        ProctorEventType.faceDetected,
        ProctorEventType.suspiciousGaze,
        ProctorEventType.gazeShifted,
        ProctorEventType.normalGaze,
      ]);
      expect(events[1].metadata!['directions'], ['Up']);
      expect(events[2].metadata!['directions'], ['Down']);
    });

    test('a quick look aside is nothing', () async {
      await show([face()], seconds: 5);
      for (var i = 0; i < 5; i++) {
        await show([face(yaw: 45)], seconds: 1);
        await show([face()], seconds: 3);
      }
      expect(events.types, [ProctorEventType.faceDetected]);
    });

    test('a phone flat on the desk sees people from below', () async {
      await show([face(pitch: 18)], seconds: 5);
      await show([face(pitch: 25)], seconds: 5);
      expect(events.types, [ProctorEventType.faceDetected]);
    });

    test('starting with the head turned does not become normal', () async {
      await show([face(yaw: 50)], seconds: 10);
      expect(events.types, [
        ProctorEventType.faceDetected,
        ProctorEventType.suspiciousGaze,
      ]);
    });

    test('the closest person is the one who counts', () async {
      await show([face()], seconds: 5);
      await show([face(yaw: 60, size: 30), face(size: 100)], seconds: 5);
      expect(events.types, isNot(contains(ProctorEventType.suspiciousGaze)));
    });

    test('looking away ends when the camera closes, marked as such', () async {
      await show([face()], seconds: 5);
      await show([face(yaw: 40)], seconds: 5);
      module.onFramesStopped();
      expect(events.last.type, ProctorEventType.normalGaze);
      expect(events.last.metadata!['interrupted'], isTrue);
    });

    test('a detector that does not work is reported once', () async {
      analyzer.error = StateError('no model');
      await show([], seconds: 10);
      expect(events.types, [ProctorEventType.moduleError]);
      analyzer.error = null;
      await show([face()]);
      expect(events.types, [
        ProctorEventType.moduleError,
        ProctorEventType.moduleRecovered,
        ProctorEventType.faceDetected,
      ]);
    });

    test('an answer after the end is harmless', () async {
      await module.dispose();
      expect(analyzer.isClosed, isTrue);
      await module.onFrame(frameAt(clock.now));
    });
  });

  group('objects', () {
    late FakeObjectAnalyzer analyzer;
    late ObjectDetectionModule module;
    late List<ProctorEvent> events;
    late FakeClock clock;

    Future<void> show(Map<String, double> labels, {int seconds = 2}) async {
      analyzer.objects = [
        for (final MapEntry(:key, :value) in labels.entries)
          ObjectObservation(key, value),
      ];
      for (var i = 0; i < seconds * 2; i++) {
        await module.onFrame(frameAt(clock.now));
        clock.advance(500);
      }
    }

    Future<void> begin({Map<String, double>? targetObjects}) async {
      clock = FakeClock();
      analyzer = FakeObjectAnalyzer();
      module = ObjectDetectionModule(
        analyzer: analyzer,
        targetObjects: targetObjects,
      );
      events = record(module);
      await module.initialize();
      module.start();
    }

    setUp(begin);

    test('a phone, under any of its names', () async {
      await show({'Mobile phone': 0.9});
      await show({'Telephone': 0.8});
      await show({}, seconds: 3);
      expect(events.types, [
        ProctorEventType.objectDetected,
        ProctorEventType.objectLost,
      ]);
      expect(events.first.metadata, {'label': 'phone', 'confidence': 0.9});
      expect(events.last.metadata!['duration_ms'], 3500);
    });

    test('a book on the desk does not hide a phone', () async {
      await show({'Book': 0.95}, seconds: 10);
      await show({'Book': 0.95, 'Mobile phone': 0.7});
      expect(
        [for (final event in events) event.metadata!['label']],
        ['book', 'phone'],
      );
    });

    test('unsure, or something else, is nothing', () async {
      await show({'Mobile phone': 0.4, 'Chair': 0.99, 'Book': 0.65});
      expect(events, isEmpty);
    });

    test('the short way to choose objects', () async {
      await begin(targetObjects: {'Calculator': 0.5, 'Camera': 0.8});
      expect(analyzer.minConfidence, 0.5);
      await show({'calculator': 0.55, 'camera': 0.6});
      expect(
        [for (final event in events) event.metadata!['label']],
        ['Calculator'],
      );
    });

    test('a detector that does not work is reported', () async {
      analyzer.error = StateError('broken');
      await show({}, seconds: 5);
      expect(events.types, [ProctorEventType.moduleError]);
      expect(events.single.metadata!['module'], 'ObjectDetection');
    });
  });

  group('covered camera', () {
    test('covered, then free again', () async {
      final clock = FakeClock();
      final module = CameraBlockedModule()..start();
      final events = record(module);
      Future<void> show(double brightness, double contrast) async {
        for (var i = 0; i < 8; i++) {
          await module.onFrame(
            frameAt(clock.now, brightness: brightness, contrast: contrast),
          );
          clock.advance(500);
        }
      }

      await show(120, 50);
      expect(events, isEmpty);
      await show(4, 2);
      await show(120, 50);
      // light tape: bright, but one flat colour
      await show(190, 3);
      module.stop();
      expect(events.types, [
        ProctorEventType.cameraBlocked,
        ProctorEventType.cameraCleared,
        ProctorEventType.cameraBlocked,
        ProctorEventType.cameraCleared,
      ]);
      expect(events[1].metadata!.containsKey('interrupted'), isFalse);
      expect(events[3].metadata!['interrupted'], isTrue);
    });
  });

  group('leaving the app', () {
    late FakeClock clock;
    late DateTime wall;
    late LifecycleModule module;
    late List<ProctorEvent> events;

    setUp(() {
      clock = FakeClock();
      wall = DateTime(2026, 12, 28, 10);
      module = LifecycleModule(clock: clock.call, now: () => wall);
      events = record(module);
      module
        ..start()
        ..start();
      addTearDown(module.stop);
    });

    void go(List<AppLifecycleState> states) =>
        states.forEach(module.didChangeAppLifecycleState);

    void leave() => go([
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);

    void comeBack() => go([
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);

    test('one time away is one pair', () {
      leave();
      clock.advance(30000);
      wall = wall.add(const Duration(seconds: 30));
      comeBack();
      expect(events.types, [
        ProctorEventType.appInactive,
        ProctorEventType.appBackgrounded,
        ProctorEventType.appResumed,
      ]);
      expect(events.last.metadata!['background_duration_ms'], 30000);
    });

    test('setting the clock back does not hide the time away', () {
      leave();
      clock.advance(30000);
      wall = wall.subtract(const Duration(hours: 1));
      comeBack();
      expect(events.last.metadata!['background_duration_ms'], 30000);
    });

    test('time asleep counts, though the inner clock stands still', () {
      leave();
      wall = wall.add(const Duration(minutes: 5));
      comeBack();
      expect(events.last.metadata!['background_duration_ms'], 300000);
    });

    test('the notification shade is less than leaving', () {
      go([AppLifecycleState.inactive]);
      clock.advance(2000);
      go([AppLifecycleState.resumed]);
      expect(events.types, [
        ProctorEventType.appInactive,
        ProctorEventType.appResumed,
      ]);
      expect(events.last.metadata!['inactive_duration_ms'], 2000);
      expect(
        events.last.metadata!.containsKey('background_duration_ms'),
        isFalse,
      );
    });
  });

  group('the device', () {
    test('split screen during and before the session', () async {
      final phone = FakePhone();
      final clock = FakeClock();
      final module = SplitScreenModule(clock: clock.call);
      final events = record(module);
      await module.start();
      await settle();
      expect(events, isEmpty);
      await phone.signal('splitScreen', isActive: true);
      await phone.signal('splitScreen', isActive: true);
      clock.advance(4000);
      await phone.signal('splitScreen', isActive: false);
      expect(events.types, [
        ProctorEventType.splitScreenEntered,
        ProctorEventType.splitScreenExited,
      ]);
      expect(events.last.metadata!['duration_ms'], 4000);

      await module.stop();
      events.clear();
      phone.environment = {'splitScreen': false, 'isSplitScreen': true};
      await module.start();
      expect(events.types, [ProctorEventType.splitScreenEntered]);
      await module.dispose();
    });

    test('two modules share the phone, and let go of it', () async {
      final phone = FakePhone();
      final split = SplitScreenModule();
      final capture = ScreenCaptureModule();
      final splitEvents = record(split);
      final captureEvents = record(capture);
      await split.start();
      await capture.start();
      await settle();
      final listens = phone.listens;
      await phone.signal('screenshot', isActive: true);
      await phone.signal('screenshot', isActive: true);
      await phone.signal('screenCapture', isActive: true);
      await phone.signal('pictureInPicture', isActive: true);
      await phone.signal('somethingNew', isActive: true);
      expect(captureEvents.types, [
        ProctorEventType.screenshotTaken,
        ProctorEventType.screenshotTaken,
        ProctorEventType.screenCaptureStarted,
      ]);
      expect(splitEvents.types, [ProctorEventType.pictureInPictureEntered]);

      await split.stop();
      await settle();
      expect(phone.sink, isNotNull, reason: 'the other still listens');
      await capture.stop();
      await settle();
      expect(phone.sink, isNull, reason: 'nothing runs on after the session');

      await capture.start();
      await settle();
      expect(phone.listens, listens + 1);
      await phone.signal('externalDisplay', isActive: true);
      expect(
        captureEvents.types.last,
        ProctorEventType.externalDisplayConnected,
      );
      await split.dispose();
      await capture.dispose();
      await settle();
    });

    test('floating windows are kept away during the session only', () async {
      final phone = FakePhone();
      final module = OverlayGuardModule();
      await module.start();
      await module.stop();
      expect([for (final call in phone.calls) call.arguments], [true, false]);
    });

    test('the environment is read from the phone', () async {
      FakePhone().environment = {'isEmulator': true, 'isUsbDebuggingOn': true};
      final environment = await ProctorLens.checkEnvironment();
      expect(environment.isEmulator, isTrue);
      expect(environment.isUsbDebuggingOn, isTrue);
      expect(environment.isSplitScreen, isFalse);
      expect(environment.toJson(), hasLength(7));
    });
  });
}
