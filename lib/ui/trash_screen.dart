/// Trash: deleted books rest here for 30 days, then disappear.
///
/// NOTE: at the time of writing the library model has no trashed collection
/// (no moveToTrash/restore/purgeExpiredTrash), so this screen only shows the
/// empty state. When that model lands, wire its list here (title + deleted
/// date + Restore), add an "Empty trash" row that deletes per book with the
/// existing Library.remove loop, and keep the 30-day note below.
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
      // Listens to the library so the list appears here with no further
      // wiring once trashed books exist in the model.
      body: ListenableBuilder(
        listenable: s.library,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Text(
              'Books stay here 30 days, then disappear.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
            // TODO: replace with the trashed-book list when the
            // library model gains moveToTrash/restore support.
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
          ],
        ),
      ),
    );
  }
}
