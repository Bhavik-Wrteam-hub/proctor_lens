import 'event_types.dart';

/// Something that happened during a monitored session.
class ProctorEvent {
  ProctorEvent({
    required this.type,
    DateTime? timestamp,
    this.message = '',
    this.metadata,
    this.sequence,
    this.elapsed,
  }) : timestamp = timestamp ?? DateTime.now();

  /// The phone's own date and time. The person can change it; order events by
  /// [sequence] and measure with [elapsed] instead.
  final DateTime timestamp;
  final ProctorEventType type;

  /// In English, for logs. Show the user a text of your own, by [type].
  final String message;
  final Map<String, dynamic>? metadata;

  /// 1, 2, 3… within one detector. A gap means an event went missing.
  final int? sequence;

  /// Time since the detector was first started, which does not follow changes
  /// of the phone's clock.
  final Duration? elapsed;

  ProctorEvent stamped({required int sequence, required Duration elapsed}) =>
      ProctorEvent(
        type: type,
        timestamp: timestamp,
        message: message,
        metadata: metadata,
        sequence: sequence,
        elapsed: elapsed,
      );

  /// Ready for `jsonEncode`: the type by name, the time in UTC.
  Map<String, dynamic> toJson() => {
    'type': type.name,
    'timestamp': timestamp.toUtc().toIso8601String(),
    if (sequence != null) 'sequence': sequence,
    if (elapsed != null) 'elapsed_ms': elapsed!.inMilliseconds,
    'message': message,
    if (metadata != null) 'metadata': metadata,
  };

  @override
  String toString() =>
      'ProctorEvent(type: ${type.name}, timestamp: $timestamp, '
      'message: $message, metadata: $metadata)';
}
