/// "Filter & sort" bottom sheet: kind + sort single-selects.
///
/// Kind uses single-select [SegmentedButton] (All kinds + Telugu language
/// filter, matching the old radio sheet); sort offers Recent/Title/Progress
/// and persists through settings (see Settings.shelfSort).
library;

import 'package:flutter/material.dart';

import 'kind_chip.dart';

/// Kind segment ids; 'all' maps to a null filter.
const shelfKindOptions = ['all', 'web', 'epub', 'pdf', 'photos', 'telugu'];

/// Sort ids; persisted via Settings.update(shelfSort:).
const shelfSortOptions = ['recent', 'added', 'title', 'progress'];

String shelfSortLabel(String sort) {
  switch (sort) {
    case 'title':
      return 'Title';
    case 'progress':
      return 'Progress';
    case 'added':
      return 'Date added';
    default:
      return 'Recent';
  }
}

String _kindSegmentLabel(String option) {
  if (option == 'all') return 'All';
  if (option == 'telugu') return 'Telugu';
  return kindLabel(option);
}

/// Shows the sheet. Both callbacks fire before the sheet closes, so callers
/// can setState / persist directly in them.
Future<void> showFilterSortSheet({
  required BuildContext context,
  required String? kind,
  required ValueChanged<String?> onKindChanged,
  required String sort,
  required ValueChanged<String> onSortChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Show', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<String?>(
                segments: [
                  for (final o in shelfKindOptions)
                    ButtonSegment(
                      value: o == 'all' ? null : o,
                      label: Text(_kindSegmentLabel(o)),
                    ),
                ],
                selected: {kind},
                onSelectionChanged: (selected) {
                  onKindChanged(selected.first);
                  Navigator.pop(c);
                },
                showSelectedIcon: false,
                multiSelectionEnabled: false,
                emptySelectionAllowed: false,
              ),
            ),
            const SizedBox(height: 16),
            Text('Sort by', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: [
                for (final o in shelfSortOptions)
                  ButtonSegment(value: o, label: Text(shelfSortLabel(o))),
              ],
              selected: {sort},
              onSelectionChanged: (selected) {
                onSortChanged(selected.first);
                Navigator.pop(c);
              },
              showSelectedIcon: false,
              multiSelectionEnabled: false,
              emptySelectionAllowed: false,
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}
