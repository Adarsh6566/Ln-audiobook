/// Neutral kind marker: icon + text in a muted outlined chip.
///
/// Unlike [KindChip] (a coloured badge), this never uses semantic colours —
/// no red anywhere except errors and destructive confirms (see
/// docs/design-rationale.md). Rows and tiles use this; the coloured dot
/// badge stays on screens that already use it.
library;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'kind_chip.dart';

/// Muted outlined chip identifying a book's kind. Pass a [BookKind] name
/// ('web', 'epub', 'pdf', 'photos').
class KindMarker extends StatelessWidget {
  final String kindName;

  const KindMarker(this.kindName, {super.key});

  /// Icon for a kind name, shared with tiles that need the icon alone.
  static IconData iconFor(String kindName) {
    switch (kindName) {
      case 'web':
        return Icons.language;
      case 'epub':
        return Icons.menu_book_outlined;
      case 'pdf':
        return Icons.picture_as_pdf_outlined;
      case 'photos':
        return Icons.photo_outlined;
      default:
        return Icons.book_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(AppRadius.chip),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(iconFor(kindName),
              size: 14, color: scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Text(kindLabel(kindName),
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}
