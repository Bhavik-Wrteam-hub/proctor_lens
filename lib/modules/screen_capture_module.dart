import '../events/event_types.dart';
import '../src/platform/method_channels.dart';
import '../src/util/device_signal_module.dart';

/// Reports screenshots, screen recording or mirroring, and a second display.
///
/// It only reports. To keep the screen out of pictures and recordings, block
/// them as well (on Android with `FLAG_SECURE`).
///
/// Android tells of screenshots from version 14 and of recording from
/// version 15. A second display is reported on every version, and iOS
/// reports all three.
class ScreenCaptureModule extends DeviceSignalModule {
  ScreenCaptureModule({super.clock});

  @override
  String get name => 'ScreenCaptureModule';

  @override
  Map<DeviceSignal, DeviceSignalEvents> get signals => _signals;

  @override
  void onMoment(DeviceSignal signal) {
    if (signal == DeviceSignal.screenshot) {
      emit(ProctorEventType.screenshotTaken, message: 'Screenshot taken');
    }
  }

  static final Map<DeviceSignal, DeviceSignalEvents> _signals = {
    DeviceSignal.screenCapture: DeviceSignalEvents(
      started: ProctorEventType.screenCaptureStarted,
      stopped: ProctorEventType.screenCaptureStopped,
      startedMessage: 'The screen is being recorded or mirrored',
      stoppedMessage: 'The screen is no longer recorded or mirrored',
      read: (environment) => environment.isScreenCaptured,
    ),
    DeviceSignal.externalDisplay: DeviceSignalEvents(
      started: ProctorEventType.externalDisplayConnected,
      stopped: ProctorEventType.externalDisplayDisconnected,
      startedMessage: 'A second display is connected',
      stoppedMessage: 'The second display is gone',
      read: (environment) => environment.hasExternalDisplay,
    ),
  };
}
