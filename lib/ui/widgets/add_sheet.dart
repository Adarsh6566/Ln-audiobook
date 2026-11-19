/// Add sheet: the four ways to add a book, plus a paste-a-link chip when
/// the clipboard already holds a link.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/share_intents.dart';
import '../library_screen.dart';
import '../theme.dart';

/// Shows the "add a book" bottom sheet. Each option dismisses the sheet
/// first, then navigates using the helpers in `library_screen.dart`.
Future<void> showAddSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius:
          BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
    ),
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ClipboardPasteRow(sheetContext: sheet, outerContext: context),
            _AddTile(
              icon: Icons.search,
              title: 'Find a book',
              subtitle: 'Search free libraries and web novels',
              onTap: () {
                Navigator.pop(sheet);
                openFindBook(context);
              },
            ),
            _AddTile(
              icon: Icons.link,
              title: 'Add web link',
              subtitle: 'Paste a chapter page',
              onTap: () {
                Navigator.pop(sheet);
                openAddLink(context);
              },
            ),
            _AddTile(
              icon: Icons.description_outlined,
              title: 'Import PDF or EPUB',
              subtitle: 'From your phone',
              onTap: () {
                Navigator.pop(sheet);
                importFile(context);
              },
            ),
            _AddTile(
              icon: Icons.camera_alt_outlined,
              title: 'Photos of pages',
              subtitle: Platform.isAndroid
                  ? 'Camera or gallery, works offline for English'
                  : 'Choose photos, works offline for English',
              onTap: () {
                Navigator.pop(sheet);
                openPhotoImport(context);
              },
            ),
          ],
        ),
      ),
    ),
  );
}

/// "Paste from clipboard" chip row. Only appears when the clipboard holds
/// an http(s) URL; tapping it opens the add-link screen with that URL.
class _ClipboardPasteRow extends StatelessWidget {
  final BuildContext sheetContext;
  final BuildContext outerContext;

  const _ClipboardPasteRow({
    required this.sheetContext,
    required this.outerContext,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ClipboardData?>(
      future: Clipboard.getData('text/plain'),
      builder: (context, snapshot) {
        final link = firstLink(snapshot.data?.text);
        if (link == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
          child: Row(
            children: [
              ActionChip(
                avatar: const Icon(Icons.content_paste, size: 18),
                label: const Text('Paste from clipboard'),
                tooltip: 'Add the copied link',
                onPressed: () {
                  Navigator.pop(sheetContext);
                  openAddLink(outerContext, url: link);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One big add option: tinted icon circle, title, one-line subtitle,
/// trailing chevron. At least 48 dp tall for comfortable tapping.
class _AddTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _AddTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppTouch.min),
      child: ListTile(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        leading: CircleAvatar(
          backgroundColor: scheme.primaryContainer,
          foregroundColor: scheme.onPrimaryContainer,
          child: Icon(icon),
        ),
        title: Text(title,
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle,
            maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: Icon(Icons.chevron_right,
            color: scheme.onSurfaceVariant),
        onTap: onTap,
      ),
    );
  }
}
