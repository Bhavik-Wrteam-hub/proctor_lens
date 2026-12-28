/// What a [ProctorEvent] reports.
///
/// Most come in pairs: one when something starts, one when it is over. The
/// second carries how long it lasted, as `duration_ms` in its metadata, and
/// `interrupted: true` when it is over only because the camera was closed.
enum ProctorEventType {
  /// The session was started and stopped by the app. A session without
  /// [monitoringStopped] was cut off: the app was closed or crashed.
  monitoringStarted,
  monitoringStopped,

  /// The app left the screen: home button, another app, or a locked phone.
  appBackgrounded,

  /// The app is back in front. After [appBackgrounded] it carries
  /// `background_duration_ms`, after [appInactive] `inactive_duration_ms`.
  appResumed,

  /// The app is visible but something is over it or has the focus: the
  /// notification shade, Control Centre, a call, a floating window.
  appInactive,

  splitScreenEntered,
  splitScreenExited,

  pictureInPictureEntered,
  pictureInPictureExited,

  /// The screen is being recorded, mirrored or shared.
  screenCaptureStarted,
  screenCaptureStopped,
  screenshotTaken,

  /// A second display (cable, casting) shows or can show the screen.
  externalDisplayConnected,
  externalDisplayDisconnected,

  /// A face is in view: once at the start, and again after [faceLost].
  faceDetected,
  faceLost,

  /// More than one person is in view.
  multipleFacesDetected,
  multipleFacesCleared,

  /// The head is turned well away from the screen. `directions` in the
  /// metadata says where to, seen from the person: Left, Right, Up, Down.
  suspiciousGaze,

  /// Still looking away, now in another direction.
  gazeShifted,
  normalGaze,

  /// One of the objects looked for is in view; `label` says which.
  objectDetected,
  objectLost,

  /// The camera sees next to nothing: covered, taped over, or a dark room.
  cameraBlocked,
  cameraCleared,

  /// The camera gives no pictures although the app is in front, so nothing
  /// is being watched. The package keeps trying to get it back.
  monitoringInterrupted,
  monitoringResumed,

  /// A part of the monitoring does not work; `module` says which. Treat it
  /// as "not watched", not as "nothing happened".
  moduleError,
  moduleRecovered,

  unknown;

  /// The event that ends what this one started, or null when it stands alone.
  ProctorEventType? get endedBy => switch (this) {
    appBackgrounded || appInactive => appResumed,
    splitScreenEntered => splitScreenExited,
    pictureInPictureEntered => pictureInPictureExited,
    screenCaptureStarted => screenCaptureStopped,
    externalDisplayConnected => externalDisplayDisconnected,
    faceLost => faceDetected,
    multipleFacesDetected => multipleFacesCleared,
    suspiciousGaze => normalGaze,
    objectDetected => objectLost,
    cameraBlocked => cameraCleared,
    monitoringInterrupted => monitoringResumed,
    moduleError => moduleRecovered,
    _ => null,
  };
}
