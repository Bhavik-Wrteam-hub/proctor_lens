import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proctor_lens/proctor_lens.dart';

import 'fakes.dart';

class _Part extends ProctorModule {
  _Part(this.name, this.diary, {this.startError});

  @override
  final String name;
  final List<String> diary;
  Object? startError;

  @override
  Future<void> initialize() async => diary.add('$name initialize');

  @override
  Future<void> start() async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    diary.add('$name start');
    final error = startError;
    if (error != null) throw error;
  }

  @override
  void stop() => diary.add('$name stop');

  @override
  void dispose() {
    diary.add('$name dispose');
    super.dispose();
  }

  void report() => emit(ProctorEventType.unknown);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakePhone phone;
  late List<String> diary;

  setUp(() {
    phone = FakePhone();
    diary = [];
  });

  test('starting twice at the same time starts once', () async {
    final detector = ProctorLens(modules: [_Part('a', diary)]);
    await Future.wait([detector.start(), detector.start()]);
    expect(diary, ['a initialize', 'a start']);
    expect(detector.isRunning, isTrue);
    await detector.dispose();
  });

  test('stop, start and dispose wait for each other', () async {
    final detector = ProctorLens(modules: [_Part('a', diary)]);
    final done = Future.wait([
      detector.start(),
      detector.stop(),
      detector.start(),
      detector.dispose(),
      detector.dispose(),
    ]);
    await done;
    expect(diary, [
      'a initialize',
      'a start',
      'a stop',
      'a start',
      'a stop',
      'a dispose',
    ]);
    expect(detector.isRunning, isFalse);
    await expectLater(detector.start(), throwsStateError);
  });

  test('all or nothing: a part that fails stops the rest', () async {
    final bad = _Part('b', diary, startError: StateError('no'));
    final detector = ProctorLens(modules: [_Part('a', diary), bad]);
    await expectLater(
      detector.start(),
      throwsA(
        isA<ProctorModuleException>().having((e) => e.module, 'module', 'b'),
      ),
    );
    expect(detector.isRunning, isFalse);
    expect(diary, contains('a stop'));
    bad.startError = null;
    await detector.start();
    expect(detector.isRunning, isTrue);
    await detector.dispose();
  });

  test('a camera that does not open stops the start', () async {
    final camera = FakeFrameSource()..isBroken = true;
    final detector = ProctorLens(
      modules: [CameraBlockedModule()],
      visionStreamer: VisionStreamer(source: camera),
    );
    await expectLater(detector.start(), throwsA(isA<ProctorCameraException>()));
    expect(detector.isRunning, isFalse);
    camera.isBroken = false;
    await detector.start();
    expect(camera.isOpen, isTrue);
    await detector.dispose();
    expect(camera.isOpen, isFalse);
  });

  test('no camera permission, no start', () async {
    final camera = FakeFrameSource();
    final detector = ProctorLens(
      modules: [ObjectDetectionModule(analyzer: FakeObjectAnalyzer())],
      visionStreamer: VisionStreamer(source: camera),
    );
    phone.cameraStatus = FakePhone.permanentlyDenied;
    final result = await detector.requestPermissions();
    expect(result.isGranted, isFalse);
    expect(result.isPermanentlyDenied, isTrue);
    expect(result.deniedPermission, 'Camera');
    await expectLater(
      detector.start(),
      throwsA(isA<ProctorPermissionException>()),
    );
    expect(camera.opened, 0);
    phone.cameraStatus = FakePhone.granted;
    await detector.start();
    await detector.dispose();
  });

  test('events are numbered, timed and safe after the end', () async {
    final clock = FakeClock()..advance(5000);
    final part = _Part('a', diary);
    final detector = ProctorLens(modules: [part], clock: clock.call);
    final events = <ProctorEvent>[];
    detector.events.listen(events.add);
    await detector.start();
    clock.advance(1500);
    part.report();
    await detector.stop();
    await detector.dispose();
    part.report();
    await settle();
    expect(events.types, [
      ProctorEventType.monitoringStarted,
      ProctorEventType.unknown,
      ProctorEventType.monitoringStopped,
    ]);
    expect([for (final event in events) event.sequence], [1, 2, 3]);
    expect(events[1].elapsed, const Duration(milliseconds: 1500));
    expect(events.first.metadata!['modules'], ['a']);
  });

  for (final (name, module, bundle) in [
    ('faces', FaceDetectionModule.new, 'GoogleMVFaceDetectorResources'),
    (
      'objects',
      ObjectDetectionModule.new,
      'MLKitObjectDetectionCommonResources',
    ),
  ]) {
    test('on iOS it does not start without the models for $name', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final camera = FakeFrameSource();
      final detector = ProctorLens(
        modules: [module()],
        visionStreamer: VisionStreamer(source: camera),
      );
      await expectLater(
        detector.start(),
        throwsA(
          isA<ProctorModuleException>().having(
            (e) => e.message,
            'message',
            contains('$bundle.bundle'),
          ),
        ),
      );
      expect(detector.isRunning, isFalse);
      await detector.dispose();
    });
  }

  test('a snapshot is the last picture, and nothing without one', () async {
    final camera = FakeFrameSource();
    final detector = ProctorLens(
      modules: [CameraBlockedModule()],
      visionStreamer: VisionStreamer(source: camera),
    );
    expect(await detector.captureSnapshot(), isNull);
    await detector.start();
    camera.send(frameAt(Duration.zero));
    expect(await detector.captureSnapshot(maxSide: 320), [1, 2, 3]);
    final call = phone.calls.lastWhere((c) => c.method == 'encodeJpeg');
    expect(call.arguments, containsPair('rotation', 270));
    expect(call.arguments, containsPair('maxSide', 320));
    phone.messenger.setMockMethodCallHandler(
      const MethodChannel('proctor_lens'),
      (call) async => throw PlatformException(code: 'encode_failed'),
    );
    expect(await detector.captureSnapshot(), isNull);
    await detector.dispose();
  });

  test('a whole session, ready to send', () async {
    final camera = FakeFrameSource();
    final clock = FakeClock();
    final faces = FakeFaceAnalyzer()..faces = [face()];
    final objects = FakeObjectAnalyzer();
    final detector = ProctorLens(
      modules: [
        LifecycleModule(clock: clock.call),
        SplitScreenModule(clock: clock.call),
        ScreenCaptureModule(clock: clock.call),
        OverlayGuardModule(),
        CameraBlockedModule(),
        FaceDetectionModule(analyzer: faces),
        ObjectDetectionModule(analyzer: objects),
      ],
      visionStreamer: VisionStreamer(
        source: camera,
        frameInterval: const Duration(milliseconds: 500),
        clock: clock.call,
      ),
      clock: clock.call,
    );
    final log = ProctorSessionLog(detector.events, maxEvents: 5);
    await detector.start();

    Future<void> film(int seconds) async {
      for (var i = 0; i < seconds * 2; i++) {
        camera.send(frameAt(clock.now));
        await settle();
        clock.advance(500);
      }
    }

    await film(5);
    objects.objects = const [ObjectObservation('Mobile phone', 0.9)];
    await film(4);
    objects.objects = const [];
    await film(3);
    await phone.signal('screenshot', isActive: true);
    await phone.signal('splitScreen', isActive: true);
    clock.advance(10000);
    faces.faces = [];
    await film(20);
    await detector.stop();
    await settle();

    expect(log.count(ProctorEventType.objectDetected), 1);
    expect(log.count(ProctorEventType.screenshotTaken), 1);
    expect(
      log.duration(ProctorEventType.objectDetected).inMilliseconds,
      inInclusiveRange(3000, 4500),
    );
    // both were still going on at the end
    expect(
      log.duration(ProctorEventType.splitScreenEntered),
      const Duration(seconds: 30),
    );
    expect(
      log.duration(ProctorEventType.faceLost).inSeconds,
      inInclusiveRange(17, 20),
    );
    final json = jsonDecode(jsonEncode(log.toJson())) as Map<String, dynamic>;
    expect(json['events'], hasLength(5));
    expect(json['dropped'], json['total'] - 5);
    expect(json['counts'], containsPair('faceLost', 1));
    expect((json['events'] as List).first['type'], 'monitoringStarted');
    await log.dispose();
    await detector.dispose();
  });

  test('every event that starts something has one that ends it', () {
    for (final type in ProctorEventType.values) {
      final end = type.endedBy;
      if (end != null) expect(end.endedBy, isNull, reason: type.name);
    }
  });

  testWidgets('without modules for the camera there is no camera', (
    tester,
  ) async {
    final detector = ProctorLens(modules: [LifecycleModule()]);
    expect(detector.visionStreamer, isNull);
    await tester.pumpWidget(ProctorCameraPreview(detector: detector));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the preview shows its placeholder while closed', (tester) async {
    final detector = ProctorLens(modules: [CameraBlockedModule()]);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ProctorCameraPreview(
          detector: detector,
          placeholder: const Text('off'),
        ),
      ),
    );
    expect(find.text('off'), findsOneWidget);
  });
}
