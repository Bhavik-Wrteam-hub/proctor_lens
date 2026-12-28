import 'dart:async';

import 'package:flutter/foundation.dart';

import '../events/event_types.dart';
import '../events/proctor_event.dart';
import 'permission_result.dart';

/// Watches one thing and reports it as events.
///
/// Extend it to add your own. The detector calls [initialize] once, then
/// [start] and [stop] in turns, and [dispose] at the end.
abstract class ProctorModule {
  String get name;

  // At once, so that what a module reports while it stops is not lost
  final StreamController<ProctorEvent> _events =
      StreamController<ProctorEvent>.broadcast(sync: true);

  Stream<ProctorEvent> get eventStream => _events.stream;

  /// Reports an event. Does nothing after [dispose], so an answer that comes
  /// in late (from the camera, say) is harmless.
  @protected
  void emit(
    ProctorEventType type, {
    String message = '',
    Map<String, dynamic>? metadata,
  }) {
    if (_events.isClosed) return;
    _events.add(ProctorEvent(type: type, message: message, metadata: metadata));
  }

  /// Whether the module has the permissions it needs.
  Future<PermissionResult> checkPermissions() async =>
      const PermissionResult.granted();

  /// Asks for the permissions the module needs.
  Future<PermissionResult> requestPermissions() async =>
      const PermissionResult.granted();

  Future<void> initialize() async {}

  FutureOr<void> start();

  FutureOr<void> stop();

  @mustCallSuper
  FutureOr<void> dispose() {
    _events.close();
  }
}
