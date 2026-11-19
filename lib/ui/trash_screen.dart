/// Trash: deleted books rest here for 30 days, then disappear.
library;

import 'package:flutter/material.dart';

import '../services/app_services.dart';

class TrashScreen extends StatelessWidget {
  const TrashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Trash')),
      body: ListenableBuilder(
        listenable: s.library,
        builder: (context, _) {
          final trashed = s.library.trashed;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Text(
                'Books stay here 30 days, then disappear.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
              if (trashed.isEmpty) ...[
                const SizedBox(height: 64),
                Icon(Icons.delete_outline,
                    size: 48, color: theme.colorScheme.outline),
                const SizedBox(height: 12),
                const Center(child: Text('Trash is empty')),
                const SizedBox(height: 4),
                Center(
                  child: Text(
                    'Deleted books will rest here for 30 days.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
                ),
              ] else ...[
                const SizedBox(height: 8),
                for (final book in trashed)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(book.title,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(book.deletedAt == null
                        ? ''
                        : 'Deleted ${_date(book.deletedAt!)}'),
                    trailing: TextButton(
                      onPressed: () => s.library.restore(book),
                      child: const Text('Restore'),
                    ),
                  ),
                const Divider(height: 24),
                OutlinedButton.icon(
                  onPressed: () => _emptyTrash(context),
                  icon: const Icon(Icons.delete_forever_outlined),
                  label: const Text('Empty trash now'),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _emptyTrash(BuildContext context) async {
    final s = AppServices.instance;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Empty the trash?'),
        content: const Text('Every deleted book is removed for good, '
            'with its chapters and audio.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Empty trash')),
        ],
      ),
    );
    if (ok != true) return;
    for (final book in List.of(s.library.trashed)) {
      await s.library.remove(book);
    }
  }
}
