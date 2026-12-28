import 'dart:async';

import '../events/event_types.dart';
import '../events/proctor_event.dart';

/// Keeps what happened in a session, to send to a server when it is over.
///
/// It counts and adds up; it does not judge.
class ProctorSessionLog {
  ProctorSessionLog(Stream<ProctorEvent> events, {this.maxEvents = 500}) {
    _subscription = events.listen(add);
  }

  /// The first this many events are kept in full. After that they are only
  /// counted, so nobody can fill the memory by waving a hand.
  final int maxEvents;

  late final StreamSubscription<ProctorEvent> _subscription;
  final List<ProctorEvent> _events = [];
  final Map<ProctorEventType, int> _counts = {};
  final Map<ProctorEventType, Duration> _durations = {};
  final Map<(ProctorEventType, Object?), Duration> _open = {};
  int _total = 0;

  List<ProctorEvent> get events => List.unmodifiable(_events);

  /// How many events there were, kept or not.
  int get total => _total;

  int count(ProctorEventType type) => _counts[type] ?? 0;

  /// How long something went on, all times together. Ask for what started it,
  /// for example [ProctorEventType.faceLost]. What is still going on is
  /// added when the monitoring stops.
  Duration duration(ProctorEventType type) => _durations[type] ?? Duration.zero;

  void add(ProctorEvent event) {
    _total++;
    _counts[event.type] = count(event.type) + 1;
    if (_events.length < maxEvents) _events.add(event);

    final elapsed = event.elapsed;
    if (event.type == ProctorEventType.monitoringStopped) {
      if (elapsed != null) {
        _open.forEach((key, since) => _addTime(key.$1, elapsed - since));
      }
      _open.clear();
      return;
    }
    // Two objects can be in view at the same time
    final label = event.metadata?['label'] ?? event.metadata?['module'];
    if (event.type.endedBy != null) {
      if (elapsed != null) {
        _open.putIfAbsent((event.type, label), () => elapsed);
      }
      return;
    }
    final started = _startedBy(event);
    if (started == null) return;
    final since = _open.remove((started, label));
    if (event.type == ProctorEventType.appResumed) {
      _open.remove((ProctorEventType.appInactive, label));
    }
    final milliseconds = event.metadata?['duration_ms'];
    if (milliseconds is int) {
      _addTime(started, Duration(milliseconds: milliseconds));
    } else if (since != null && elapsed != null) {
      _addTime(started, elapsed - since);
    }
  }

  void _addTime(ProctorEventType type, Duration time) =>
      _durations[type] = duration(type) + time;

  static ProctorEventType? _startedBy(ProctorEvent event) {
    if (event.type == ProctorEventType.appResumed) {
      return event.metadata?.containsKey('background_duration_ms') ?? false
          ? ProctorEventType.appBackgrounded
          : ProctorEventType.appInactive;
    }
    for (final type in ProctorEventType.values) {
      if (type.endedBy == event.type) return type;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'total': _total,
    'dropped': _total - _events.length,
    'counts': {
      for (final MapEntry(key: type, value: count) in _counts.entries)
        type.name: count,
    },
    'durations_ms': {
      for (final MapEntry(key: type, value: duration) in _durations.entries)
        type.name: duration.inMilliseconds,
    },
    'events': [for (final event in _events) event.toJson()],
  };

  Future<void> dispose() => _subscription.cancel();
}
