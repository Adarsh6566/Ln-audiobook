/// Listening statistics: total time, finished chapters and books, and the
/// last seven days. All numbers come from [ListeningStats] on this device.
library;

import 'package:flutter/material.dart';

import '../services/app_services.dart';

String formatListening(double seconds) {
  final total = seconds.round();
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  if (h > 0) return '${h}h ${m}m';
  if (m > 0) return '$m min';
  return '${total}s';
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final stats = AppServices.instance.stats;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Listening statistics')),
      body: ListenableBuilder(
        listenable: stats,
        builder: (context, _) {
          final days = stats.recent(DateTime.now());
          final most = days.fold<double>(0, (m, d) => d.$2 > m ? d.$2 : m);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(children: [
                _Tile('Total listening', formatListening(stats.totalSeconds)),
                _Tile('Books finished', '${stats.booksCompleted}'),
                _Tile('Chapters finished', '${stats.chaptersCompleted}'),
              ]),
              const SizedBox(height: 24),
              Text('Last 7 days', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              for (final (day, secs) in days)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    SizedBox(
                        width: 44,
                        child: Text(_weekdays[day.weekday - 1])),
                    Expanded(
                      child: LinearProgressIndicator(
                          value: most == 0 ? 0 : secs / most,
                          minHeight: 10,
                          borderRadius: BorderRadius.circular(5)),
                    ),
                    SizedBox(
                        width: 72,
                        child: Text(secs == 0 ? '–' : formatListening(secs),
                            textAlign: TextAlign.end)),
                  ]),
                ),
              const SizedBox(height: 16),
              Text(
                'Counts only time audio was actually playing. Kept on this '
                'device.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final String label;
  final String value;

  const _Tile(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(label, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}
