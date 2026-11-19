/// Small kind badge: coloured dot + label. Colour only, never the whole
/// tile (see theme.dart kindColor).
library;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Human label for a BookKind name.
String kindLabel(String kindName) {
  switch (kindName) {
    case 'web':
      return 'Web novel';
    case 'epub':
      return 'EPUB';
    case 'pdf':
      return 'PDF';
    case 'photos':
      return 'Photos';
    default:
      return kindName;
  }
}

class KindChip extends StatelessWidget {
  final String kindName;

  const KindChip(this.kindName, {super.key});

  @override
  Widget build(BuildContext context) {
    final color = kindColor(kindName);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadius.chip),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(kindLabel(kindName),
              style: Theme.of(context).textTheme.labelMedium),
        ],
      ),
    );
  }
}
