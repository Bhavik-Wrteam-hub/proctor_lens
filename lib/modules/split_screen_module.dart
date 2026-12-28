import '../events/event_types.dart';
import '../src/platform/method_channels.dart';
import '../src/util/device_signal_module.dart';

/// Reports split screen and picture-in-picture: another app beside or over
/// this one. On an iPhone neither exists for a whole app; on an iPad every
/// window smaller than the screen counts as split screen.
class SplitScreenModule extends DeviceSignalModule {
  SplitScreenModule({super.clock});

  /// Whether the app shares the screen right now.
  static Future<bool> isSplitScreen() async =>
      (await ProctorPlatform.instance.getEnvironment()).isSplitScreen;

  @override
  String get name => 'SplitScreenModule';

  @override
  Map<DeviceSignal, DeviceSignalEvents> get signals => _signals;

  static final Map<DeviceSignal, DeviceSignalEvents> _signals = {
    DeviceSignal.splitScreen: DeviceSignalEvents(
      started: ProctorEventType.splitScreenEntered,
      stopped: ProctorEventType.splitScreenExited,
      startedMessage: 'Entered split screen',
      stoppedMessage: 'Exited split screen',
      read: (environment) => environment.isSplitScreen,
    ),
    DeviceSignal.pictureInPicture: DeviceSignalEvents(
      started: ProctorEventType.pictureInPictureEntered,
      stopped: ProctorEventType.pictureInPictureExited,
      startedMessage: 'Entered picture-in-picture',
      stoppedMessage: 'Exited picture-in-picture',
      read: (environment) => environment.isPictureInPicture,
    ),
  };
}
