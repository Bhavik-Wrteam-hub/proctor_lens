/// Why monitoring could not start. Nothing is being watched after one of
/// these, so do not let a supervised session begin.
sealed class ProctorException implements Exception {
  const ProctorException(this.message);

  final String message;
}

/// A permission is missing; ask with `ProctorLens.requestPermissions`.
class ProctorPermissionException extends ProctorException {
  const ProctorPermissionException([
    super.message = 'Required permissions not granted.',
  ]);

  @override
  String toString() => 'ProctorPermissionException: $message';
}

/// There is no camera, or another app is using it.
class ProctorCameraException extends ProctorException {
  const ProctorCameraException([
    super.message = 'The camera could not be opened.',
  ]);

  @override
  String toString() => 'ProctorCameraException: $message';
}

/// A module could not get ready, for example because its model is missing.
class ProctorModuleException extends ProctorException {
  const ProctorModuleException(this.module, super.message);

  final String module;

  @override
  String toString() => 'ProctorModuleException($module): $message';
}
