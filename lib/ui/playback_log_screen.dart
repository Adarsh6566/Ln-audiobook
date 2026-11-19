import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_services.dart';
import 'theme.dart';

/// The playback log, newest first, with Copy so it can be pasted into a
/// message. (A Share button would need share_plus, a new dependency, so it
/// stays deferred.)
class PlaybackLogScreen extends StatefulWidget {
  const PlaybackLogScreen({super.key});

  @override
  State<PlaybackLogScreen> createState() => _PlaybackLogScreenState();
}

enum _Filter {
  all('All'),
  errors('Errors'),
  focus('Audio focus'),
  network('Network');

  const _Filter(this.label);
  final String label;
}

bool _matches(String line, _Filter filter) {
  switch (filter) {
    case _Filter.all:
      return true;
    case _Filter.errors:
      return line.toLowerCase().contains('error');
    case _Filter.focus:
      final l = line.toLowerCase();
      return l.contains('focus') || l.contains('audio');
    case _Filter.network:
      final l = line.toLowerCase();
      return l.contains('network') ||
          l.contains('http') ||
          l.contains('fetch') ||
          l.contains('offline');
  }
}

class _PlaybackLogScreenState extends State<PlaybackLogScreen> {
  final _log = AppServices.instance.playbackLog;
  _Filter _filter = _Filter.all;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final newestFirst = _log.lines.reversed.toList();
    final shown =
        newestFirst.where((line) => _matches(line, _filter)).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Playback log'),
        actions: [
          IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy),
            onPressed: () async {
              await Clipboard.setData(
                  ClipboardData(text: _log.lines.join('\n')));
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
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text('Use this to find out why playback stopped.'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in _Filter.values)
                  ChoiceChip(
                    label: Text(f.label),
                    selected: _filter == f,
                    onSelected: (v) {
                      if (v) setState(() => _filter = f);
                    },
                  ),
              ],
            ),
          ),
          Expanded(
            child: _log.lines.isEmpty
                ? const Center(child: Text('Nothing logged yet.'))
                : shown.isEmpty
                    ? const Center(child: Text('No matching entries.'))
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                        itemCount: shown.length,
                        itemBuilder: (context, i) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Text(shown[i],
                              style: mono(theme.textTheme.bodyMedium,
                                  size: 12.5)),
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}
