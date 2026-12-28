/// On-device monitoring for exams and other supervised sessions.
///
/// The package answers one question: *what happened?* It watches the camera,
/// the app and the device, and reports events. What an event means (a warning,
/// a strike, a note to the teacher) is up to the app that uses it.
library;

export 'core/detector.dart';
export 'core/device_environment.dart';
export 'core/exceptions.dart';
export 'core/proctor_module.dart';
export 'core/permission_result.dart';

export 'events/event_types.dart';
export 'events/proctor_event.dart';

export 'modules/camera_blocked_module.dart';
export 'modules/face_detection_module.dart';
export 'modules/lifecycle_module.dart';
export 'modules/object_detection_module.dart';
export 'modules/overlay_guard_module.dart';
export 'modules/screen_capture_module.dart';
export 'modules/split_screen_module.dart';

export 'session/proctor_session_log.dart';

export 'vision/frame_source.dart';
export 'vision/proctor_camera_preview.dart';
export 'vision/vision_frame.dart' hide VisionFrameConverter;
export 'vision/vision_streamer.dart';
