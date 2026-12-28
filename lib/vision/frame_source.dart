import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

import '../core/exceptions.dart';
import '../src/util/elapsed_clock.dart';
import '../src/util/proctor_log.dart';
import '../utils/device_utils.dart';
import 'vision_frame.dart';

/// Where the pictures come from: the phone's camera ([CameraFrameSource]), or
/// something of your own in a test.
abstract class FrameSource {
  /// Starts giving pictures to [onFrame]. A picture that arrives while
  /// [wantsFrame] says no is dropped before any work is done on it.
  ///
  /// Throws a [ProctorCameraException] when that is not possible.
  Future<void> open({
    required bool Function() wantsFrame,
    required void Function(VisionFrame frame) onFrame,
  });

  /// Lets go of the camera. Safe to call at any time.
  Future<void> close();

  /// For the preview; null while closed, or for a source without a camera.
  ValueListenable<CameraController?> get controller;
}

/// The front camera, without sound.
class CameraFrameSource implements FrameSource {
  CameraFrameSource({this.resolution});

  /// Chosen by the phone's number of processor cores when null.
  final ResolutionPreset? resolution;

  final ValueNotifier<CameraController?> _controller = ValueNotifier(null);

  @override
  ValueListenable<CameraController?> get controller => _controller;

  @override
  Future<void> open({
    required bool Function() wantsFrame,
    required void Function(VisionFrame frame) onFrame,
  }) async {
    await close();
    CameraController? controller;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw const ProctorCameraException('This device has no camera.');
      }
      final camera = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      controller = CameraController(
        camera,
        resolution ??
            DeviceUtils.getRecommendedResolution(Platform.numberOfProcessors),
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );
      await controller.initialize();
      final opened = controller;
      await opened.startImageStream((image) {
        if (!wantsFrame()) return;
        final frame = VisionFrameConverter.convert(
          image,
          camera: camera,
          deviceOrientation: opened.value.deviceOrientation,
          elapsed: systemElapsed(),
        );
        if (frame == null) {
          proctorLog(
            () =>
                'Camera: picture in an unknown format '
                '(${image.format.raw}, ${image.planes.length} planes)',
          );
          return;
        }
        onFrame(frame);
      });
      _controller.value = opened;
    } catch (e) {
      try {
        await controller?.dispose();
      } catch (_) {
        // it never opened
      }
      if (e is ProctorException) rethrow;
      throw ProctorCameraException(
        e is CameraException ? (e.description ?? e.code) : '$e',
      );
    }
  }

  @override
  Future<void> close() async {
    final controller = _controller.value;
    if (controller == null) return;
    // first, so the preview lets go of it before it is disposed
    _controller.value = null;
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } catch (e) {
      proctorLog(() => 'Camera: could not stop the pictures: $e');
    }
    try {
      await controller.dispose();
    } catch (e) {
      proctorLog(() => 'Camera: could not be closed: $e');
    }
  }
}
