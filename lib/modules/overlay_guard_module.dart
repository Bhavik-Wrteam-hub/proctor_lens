import '../core/proctor_module.dart';
import '../src/platform/method_channels.dart';

/// Keeps other apps' floating windows (chat heads, bubbles, assistants) off
/// the screen while a session runs. Android 12 and later; on iOS apps cannot
/// float over each other, so there is nothing to do.
///
/// It reports nothing. On an older Android such a window stays, and shows up
/// as `appInactive` when the person types in it.
class OverlayGuardModule extends ProctorModule {
  @override
  String get name => 'OverlayGuardModule';

  @override
  Future<void> start() => ProctorPlatform.instance.setOverlaysHidden(true);

  @override
  Future<void> stop() => ProctorPlatform.instance.setOverlaysHidden(false);
}
