import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../core/detector.dart';

/// What the camera sees, so people know they are being watched, and can sit
/// where they can be seen. Fills the space it is given without distorting the
/// picture, and shows [placeholder] while the camera is closed.
class ProctorCameraPreview extends StatelessWidget {
  const ProctorCameraPreview({
    super.key,
    required this.detector,
    this.placeholder = const SizedBox.shrink(),
  });

  final ProctorLens detector;
  final Widget placeholder;

  @override
  Widget build(BuildContext context) {
    final streamer = detector.visionStreamer;
    if (streamer == null) return placeholder;
    return ValueListenableBuilder<CameraController?>(
      valueListenable: streamer.controller,
      builder: (context, controller, _) {
        final size = controller?.value.previewSize;
        if (controller == null ||
            !controller.value.isInitialized ||
            size == null) {
          return placeholder;
        }
        // The camera measures itself lying on its side
        final isPortrait =
            MediaQuery.orientationOf(context) == Orientation.portrait;
        return SizedBox.expand(
          child: FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: isPortrait ? size.shortestSide : size.longestSide,
              height: isPortrait ? size.longestSide : size.shortestSide,
              child: CameraPreview(controller),
            ),
          ),
        );
      },
    );
  }
}
