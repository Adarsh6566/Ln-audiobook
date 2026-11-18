import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_services.dart';

/// The playback log, newest first, with Copy so it can be pasted into a
/// message.
class PlaybackLogScreen extends StatefulWidget {
  const PlaybackLogScreen({super.key});

  @override
  State<PlaybackLogScreen> createState() => _PlaybackLogScreenState();
}

class _PlaybackLogScreenState extends State<PlaybackLogScreen> {
  final _log = AppServices.instance.playbackLog;

  @override
  Widget build(BuildContext context) {
    final lines = _log.lines.reversed.toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Playback log'),
        actions: [
          IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _log.lines.join('\n')));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Log copied')));
            },
          ),
          IconButton(
            tooltip: 'Clear',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              await _log.clear();
              setState(() {});
            },
          ),
        ],
      ),
      body: lines.isEmpty
          ? const Center(child: Text('Nothing logged yet.'))
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              itemCount: lines.length,
              itemBuilder: (context, i) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(lines[i],
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5)),
              ),
            ),
    );
  }
}
