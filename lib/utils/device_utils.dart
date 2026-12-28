import 'package:camera/camera.dart';

/// How much work a phone is given, by its number of processor cores.
class DeviceUtils {
  const DeviceUtils._();

  static ResolutionPreset getRecommendedResolution(int cores) =>
      cores <= 4 ? ResolutionPreset.low : ResolutionPreset.medium;

  /// The time between two pictures that are looked at.
  static Duration getRecommendedFrameInterval(int cores) => Duration(
    milliseconds: switch (cores) {
      <= 4 => 1500,
      <= 6 => 1000,
      _ => 500,
    },
  );
}
