import 'package:permission_handler/permission_handler.dart';

import '../../core/permission_result.dart';

/// The one permission every module that looks at pictures needs.
class CameraPermission {
  const CameraPermission._();

  static const String name = 'Camera';

  static Future<PermissionResult> check() async =>
      _result(await Permission.camera.status);

  static Future<PermissionResult> request() async =>
      _result(await Permission.camera.request());

  static PermissionResult _result(PermissionStatus status) => status.isGranted
      ? const PermissionResult.granted()
      : PermissionResult.denied(
          name,
          isPermanentlyDenied:
              status.isPermanentlyDenied || status.isRestricted,
        );
}
