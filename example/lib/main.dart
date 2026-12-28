import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:proctor_lens/proctor_lens.dart';
import 'package:permission_handler/permission_handler.dart';

void main() => runApp(const ExampleApp());

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Proctor Lens',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: Colors.indigo),
    darkTheme: ThemeData(
      colorSchemeSeed: Colors.indigo,
      brightness: Brightness.dark,
    ),
    home: const MonitorPage(),
  );
}

class MonitorPage extends StatefulWidget {
  const MonitorPage({super.key});

  @override
  State<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends State<MonitorPage> {
  final ProctorLens _detector = ProctorLens.exam();
  late ProctorSessionLog _log = ProctorSessionLog(_detector.events);

  /// What is going on right now, with a label for objects.
  final Set<(ProctorEventType, Object?)> _ongoing = {};
  String? _problem;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _detector.events.listen(_onEvent);
  }

  @override
  void dispose() {
    _log.dispose();
    _detector.dispose();
    super.dispose();
  }

  void _onEvent(ProctorEvent event) {
    if (!mounted) return;
    setState(() {
      final label = event.metadata?['label'];
      if (event.type == ProctorEventType.monitoringStopped) {
        _ongoing.clear();
      } else if (event.type.endedBy != null) {
        _ongoing.add((event.type, label));
      } else {
        _ongoing.removeWhere(
          (e) => e.$1.endedBy == event.type && e.$2 == label,
        );
      }
    });
  }

  Future<void> _start() async {
    setState(() {
      _isBusy = true;
      _problem = null;
    });
    try {
      final permission = await _detector.requestPermissions();
      if (!permission.isGranted) {
        if (permission.isPermanentlyDenied) await openAppSettings();
        _problem = 'The camera permission is needed.';
        return;
      }
      await _log.dispose();
      _log = ProctorSessionLog(_detector.events);
      await _detector.start();
    } on ProctorException catch (e) {
      // Nothing is watched now, so an exam must not begin
      _problem = e.message;
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _stop() async {
    setState(() => _isBusy = true);
    await _detector.stop();
    if (mounted) setState(() => _isBusy = false);
  }

  Future<void> _snapshot() async {
    final Uint8List? jpeg = await _detector.captureSnapshot();
    if (!mounted || jpeg == null) return;
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: Image.memory(jpeg, fit: BoxFit.contain),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isRunning = _detector.isRunning;
    final events = _log.events.reversed.toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Proctor Lens')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 120,
                    height: 160,
                    child: ProctorCameraPreview(
                      detector: _detector,
                      placeholder: ColoredBox(
                        color: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHighest,
                        child: const Icon(Icons.videocam_off_outlined),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FilledButton(
                        onPressed: _isBusy
                            ? null
                            : (isRunning ? _stop : _start),
                        child: Text(isRunning ? 'Stop' : 'Start'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: isRunning ? _snapshot : null,
                        child: const Text('Snapshot'),
                      ),
                      const SizedBox(height: 8),
                      Text(_problem ?? '${_log.total} events'),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (isRunning && _ongoing.isEmpty)
                  const Chip(label: Text('All fine')),
                for (final (type, label) in _ongoing)
                  Chip(
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.errorContainer,
                    label: Text(label == null ? type.name : '$label in view'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            for (final event in events)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(event.message),
                subtitle: Text(
                  [
                    event.type.name,
                    if (event.metadata?['duration_ms'] case final int ms)
                      '${(ms / 1000).toStringAsFixed(1)} s',
                  ].join(' · '),
                ),
                trailing: Text('${event.elapsed!.inSeconds} s'),
              ),
          ],
        ),
      ),
    );
  }
}
