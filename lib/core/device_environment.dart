/// What the phone looks like right now. Read it before a session starts, with
/// `ProctorLens.checkEnvironment`.
///
/// These are signs, not proof: a changed phone can hide any of them, and many
/// honest people have developer options switched on.
class DeviceEnvironment {
  const DeviceEnvironment({
    this.isEmulator = false,
    this.isDeveloperModeOn = false,
    this.isUsbDebuggingOn = false,
    this.isSplitScreen = false,
    this.isPictureInPicture = false,
    this.isScreenCaptured = false,
    this.hasExternalDisplay = false,
  });

  factory DeviceEnvironment.fromMap(Map<Object?, Object?> map) {
    bool read(String key) => map[key] == true;
    return DeviceEnvironment(
      isEmulator: read('isEmulator'),
      isDeveloperModeOn: read('isDeveloperModeOn'),
      isUsbDebuggingOn: read('isUsbDebuggingOn'),
      isSplitScreen: read('isSplitScreen'),
      isPictureInPicture: read('isPictureInPicture'),
      isScreenCaptured: read('isScreenCaptured'),
      hasExternalDisplay: read('hasExternalDisplay'),
    );
  }

  final bool isEmulator;

  /// Android only; always false on iOS.
  final bool isDeveloperModeOn;

  /// Android only; always false on iOS.
  final bool isUsbDebuggingOn;

  final bool isSplitScreen;
  final bool isPictureInPicture;

  /// The screen is being recorded or mirrored. Android tells this from
  /// version 15.
  final bool isScreenCaptured;
  final bool hasExternalDisplay;

  Map<String, dynamic> toJson() => {
    'isEmulator': isEmulator,
    'isDeveloperModeOn': isDeveloperModeOn,
    'isUsbDebuggingOn': isUsbDebuggingOn,
    'isSplitScreen': isSplitScreen,
    'isPictureInPicture': isPictureInPicture,
    'isScreenCaptured': isScreenCaptured,
    'hasExternalDisplay': hasExternalDisplay,
  };

  @override
  String toString() => 'DeviceEnvironment(${toJson()})';
}
