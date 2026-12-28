import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proctor_lens/vision/vision_frame.dart';

void main() {
  test('row padding does not end up in the picture', () {
    // 4 x 2 pixels, rows of 6 bytes; 9 is padding
    final nv21 = VisionFrameConverter.yuv420ToNv21(
      width: 4,
      height: 2,
      y: Uint8List.fromList([1, 2, 3, 4, 9, 9, 5, 6, 7, 8]),
      u: Uint8List.fromList([20, 21, 9]),
      v: Uint8List.fromList([30, 31, 9]),
      yRowStride: 6,
      uvRowStride: 3,
      uvPixelStride: 1,
    );
    expect(nv21, [1, 2, 3, 4, 5, 6, 7, 8, 30, 20, 31, 21]);
  });

  test('colour planes that share their memory are read right', () {
    final nv21 = VisionFrameConverter.yuv420ToNv21(
      width: 4,
      height: 2,
      y: Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]),
      u: Uint8List.fromList([20, 30, 21]),
      v: Uint8List.fromList([30, 21, 31]),
      yRowStride: 4,
      uvRowStride: 4,
      uvPixelStride: 2,
    );
    expect(nv21.sublist(8), [30, 20, 31, 21]);
  });

  test('light: black, grey and a real picture', () {
    (double, double) light(List<int> Function(int i) pixel) =>
        VisionFrameConverter.measureLight(
          Uint8List.fromList([for (var i = 0; i < 64 * 64; i++) ...pixel(i)]),
          width: 64,
          height: 64,
          bytesPerRow: 64,
          bytesPerPixel: 1,
        );
    expect(light((_) => [0]), (0, 0));
    expect(light((_) => [128]), (128, 0));
    final (brightness, contrast) = light((i) => [(i % 64) * 4]);
    expect(brightness, closeTo(126, 6));
    expect(contrast, greaterThan(60));
  });

  test('how to turn a picture, for every way of holding the phone', () {
    CameraDescription camera(CameraLensDirection lens, int sensor) =>
        CameraDescription(
          name: 'c',
          lensDirection: lens,
          sensorOrientation: sensor,
        );
    List<int> degrees(CameraDescription camera, {required bool isAndroid}) => [
      for (final orientation in DeviceOrientation.values)
        VisionFrameConverter.rotationDegrees(
          camera: camera,
          deviceOrientation: orientation,
          isAndroid: isAndroid,
        ),
    ];
    // portraitUp, landscapeLeft, portraitDown, landscapeRight
    expect(degrees(camera(CameraLensDirection.front, 270), isAndroid: true), [
      270,
      0,
      90,
      180,
    ]);
    expect(degrees(camera(CameraLensDirection.back, 90), isAndroid: true), [
      90,
      0,
      270,
      180,
    ]);
    expect(
      degrees(camera(CameraLensDirection.front, 90), isAndroid: false).toSet(),
      {90},
    );
  });
}
