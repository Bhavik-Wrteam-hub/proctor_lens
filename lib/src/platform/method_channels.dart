import 'dart:async';

import 'package:flutter/services.dart';

import '../../core/device_environment.dart';
import '../util/proctor_log.dart';

/// The native side: what the phone knows about windows, screens and capture.
class ProctorPlatform {
  ProctorPlatform({
    this._methods = const MethodChannel('proctor_lens'),
    this._events = const EventChannel('proctor_lens/device_events'),
  });

  /// Replaceable, for tests.
  static ProctorPlatform instance = ProctorPlatform();

  final MethodChannel _methods;
  final EventChannel _events;

  /// One stream for all modules: the native side knows one listener. It
  /// starts watching with the first and stops with the last.
  late final Stream<DeviceEvent> deviceEvents = _events
      .receiveBroadcastStream()
      .map(DeviceEvent.parse)
      .where((event) => event != null)
      .cast<DeviceEvent>();

  Future<DeviceEnvironment> getEnvironment() async {
    final map = await _methods.invokeMapMethod<Object?, Object?>(
      'getEnvironment',
    );
    return DeviceEnvironment.fromMap(map ?? const {});
  }

  /// Keeps other apps' floating windows off this one. False when the phone
  /// cannot do that.
  Future<bool> setOverlaysHidden(bool isHidden) async =>
      await _methods.invokeMethod<bool>('setOverlaysHidden', isHidden) ?? false;

  /// A camera picture as an upright JPEG, at most [maxSide] pixels long.
  Future<Uint8List?> encodeJpeg({
    required Uint8List bytes,
    required int width,
    required int height,
    required int bytesPerRow,
    required int rotation,
    required bool isMirrored,
    required int maxSide,
    required int quality,
  }) async {
    try {
      return await _methods.invokeMethod<Uint8List>('encodeJpeg', {
        'bytes': bytes,
        'width': width,
        'height': height,
        'bytesPerRow': bytesPerRow,
        'rotation': rotation,
        'isMirrored': isMirrored,
        'maxSide': maxSide,
        'quality': quality,
      });
    } on PlatformException catch (e) {
      proctorLog(() => 'Snapshot failed: ${e.message}');
      return null;
    }
  }
}

enum DeviceSignal {
  splitScreen,
  pictureInPicture,
  screenCapture,
  externalDisplay,
  screenshot,
}

/// Something changed on the phone.
class DeviceEvent {
  const DeviceEvent(this.signal, this.isActive);

  final DeviceSignal signal;

  /// It started, or it is over. Always true for a screenshot.
  final bool isActive;

  static DeviceEvent? parse(Object? raw) {
    if (raw is! Map) return null;
    final signal = DeviceSignal.values.asNameMap()[raw['signal']];
    return signal == null ? null : DeviceEvent(signal, raw['active'] == true);
  }
}
