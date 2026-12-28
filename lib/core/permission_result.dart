class PermissionResult {
  const PermissionResult.granted()
    : isGranted = true,
      isPermanentlyDenied = false,
      deniedPermission = null;

  const PermissionResult.denied(
    this.deniedPermission, {
    this.isPermanentlyDenied = false,
  }) : isGranted = false;

  final bool isGranted;

  /// The system will not ask again: send the user to the phone's settings.
  final bool isPermanentlyDenied;

  /// For example `Camera`.
  final String? deniedPermission;
}
