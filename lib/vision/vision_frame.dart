import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_commons/google_mlkit_commons.dart';

/// One picture from the camera, ready to be looked at by the modules.
class VisionFrame {
  const VisionFrame({
    required this.bytes,
    required this.width,
    required this.height,
    required this.bytesPerRow,
    required this.format,
    required this.rotation,
    required this.isMirrored,
    required this.elapsed,
    required this.brightness,
    required this.contrast,
  });

  /// NV21 on Android, BGRA on iOS.
  final Uint8List bytes;
  final int width;
  final int height;
  final int bytesPerRow;
  final InputImageFormat format;

  /// How to turn the picture for it to be upright.
  final InputImageRotation rotation;

  /// Left and right are swapped, as in a mirror.
  final bool isMirrored;

  /// When it was taken, on a clock that only moves forward.
  final Duration elapsed;

  /// The average, from 0 (black) to 255 (white).
  final double brightness;

  /// How much the picture varies; close to 0 when it is one flat colour.
  final double contrast;

  InputImage toInputImage() => InputImage.fromBytes(
    bytes: bytes,
    metadata: InputImageMetadata(
      size: Size(width.toDouble(), height.toDouble()),
      rotation: rotation,
      format: format,
      bytesPerRow: bytesPerRow,
    ),
  );
}

/// Makes a [VisionFrame] of what the camera plugin hands over.
class VisionFrameConverter {
  const VisionFrameConverter._();

  /// Null when the picture is in a format that cannot be used.
  static VisionFrame? convert(
    CameraImage image, {
    required CameraDescription camera,
    required DeviceOrientation deviceOrientation,
    required Duration elapsed,
    bool? isAndroid,
  }) {
    final android = isAndroid ?? Platform.isAndroid;
    if (image.planes.isEmpty) return null;

    final rotation = InputImageRotationValue.fromRawValue(
      rotationDegrees(
        camera: camera,
        deviceOrientation: deviceOrientation,
        isAndroid: android,
      ),
    );
    if (rotation == null) return null;

    final Uint8List bytes;
    final int bytesPerRow;
    final InputImageFormat format;
    if (android) {
      if (image.planes.length == 1) {
        bytes = image.planes.first.bytes;
        bytesPerRow = image.planes.first.bytesPerRow;
      } else if (image.planes.length == 3) {
        final [y, u, v] = image.planes;
        bytes = yuv420ToNv21(
          width: image.width,
          height: image.height,
          y: y.bytes,
          u: u.bytes,
          v: v.bytes,
          yRowStride: y.bytesPerRow,
          uvRowStride: u.bytesPerRow,
          uvPixelStride: u.bytesPerPixel ?? 1,
        );
        bytesPerRow = image.width;
      } else {
        return null;
      }
      format = InputImageFormat.nv21;
      if (bytes.length < image.width * image.height * 3 ~/ 2) return null;
    } else {
      if (image.planes.length != 1) return null;
      bytes = image.planes.first.bytes;
      bytesPerRow = image.planes.first.bytesPerRow;
      format = InputImageFormat.bgra8888;
      if (bytes.length < bytesPerRow * image.height) return null;
    }

    final (brightness, contrast) = measureLight(
      bytes,
      width: image.width,
      height: image.height,
      bytesPerRow: bytesPerRow,
      // the Y of NV21, or the green of BGRA
      bytesPerPixel: android ? 1 : 4,
      offset: android ? 0 : 1,
    );
    return VisionFrame(
      bytes: bytes,
      width: image.width,
      height: image.height,
      bytesPerRow: bytesPerRow,
      format: format,
      rotation: rotation,
      // the camera plugin mirrors the front camera on iOS only
      isMirrored: !android && camera.lensDirection == CameraLensDirection.front,
      elapsed: elapsed,
      brightness: brightness,
      contrast: contrast,
    );
  }

  static int rotationDegrees({
    required CameraDescription camera,
    required DeviceOrientation deviceOrientation,
    required bool isAndroid,
  }) {
    if (!isAndroid) return camera.sensorOrientation;
    final device = switch (deviceOrientation) {
      DeviceOrientation.portraitUp => 0,
      DeviceOrientation.landscapeLeft => 90,
      DeviceOrientation.portraitDown => 180,
      DeviceOrientation.landscapeRight => 270,
    };
    return camera.lensDirection == CameraLensDirection.front
        ? (camera.sensorOrientation + device) % 360
        : (camera.sensorOrientation - device + 360) % 360;
  }

  /// Three separate planes to NV21 (all Y, then V and U in turns). The rows
  /// of the planes can be longer than the picture is wide; that padding is
  /// left out.
  static Uint8List yuv420ToNv21({
    required int width,
    required int height,
    required Uint8List y,
    required Uint8List u,
    required Uint8List v,
    required int yRowStride,
    required int uvRowStride,
    required int uvPixelStride,
  }) {
    final nv21 = Uint8List(width * height * 3 ~/ 2);
    var out = 0;
    for (var row = 0; row < height; row++) {
      final start = row * yRowStride;
      final end = math.min(start + width, y.length);
      if (start < end) nv21.setRange(out, out + end - start, y, start);
      out += width;
    }
    for (var row = 0; row < height ~/ 2; row++) {
      for (var column = 0; column < width ~/ 2; column++) {
        final index = row * uvRowStride + column * uvPixelStride;
        if (index < v.length && index < u.length) {
          nv21[out] = v[index];
          nv21[out + 1] = u[index];
        }
        out += 2;
      }
    }
    return nv21;
  }

  /// Average and spread of about 1,000 pixels spread over the picture.
  static (double brightness, double contrast) measureLight(
    Uint8List bytes, {
    required int width,
    required int height,
    required int bytesPerRow,
    required int bytesPerPixel,
    int offset = 0,
  }) {
    const perSide = 32;
    var count = 0;
    var sum = 0;
    var sumOfSquares = 0;
    for (var i = 0; i < perSide; i++) {
      final row = (height * (2 * i + 1)) ~/ (2 * perSide);
      for (var j = 0; j < perSide; j++) {
        final column = (width * (2 * j + 1)) ~/ (2 * perSide);
        final index = row * bytesPerRow + column * bytesPerPixel + offset;
        if (index >= bytes.length) continue;
        final value = bytes[index];
        count++;
        sum += value;
        sumOfSquares += value * value;
      }
    }
    if (count == 0) return (0, 0);
    final mean = sum / count;
    final variance = sumOfSquares / count - mean * mean;
    return (mean, math.sqrt(math.max(0, variance)));
  }
}
