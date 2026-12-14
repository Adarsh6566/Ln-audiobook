/// Sleep timer sheet: presets, a custom length, "after this chapter", and a
/// live countdown with Cancel.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/app_services.dart';

/// "1:05:09" or "4:09" for a countdown.
String formatCountdown(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

const sleepPresets = [15, 30, 45, 60];

class SleepSheet extends StatefulWidget {
  const SleepSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => const SleepSheet(),
      );

  @override
  State<SleepSheet> createState() => _SleepSheetState();
}

class _SleepSheetState extends State<SleepSheet> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(
        const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _custom(BuildContext context) async {
    final reader = AppServices.instance.reader;
    final controller = TextEditingController();
    final minutes = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Custom timer'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
              labelText: 'Minutes', hintText: '1 to 600'),
          onSubmitted: (v) => Navigator.pop(c, int.tryParse(v.trim())),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
              onPressed: () =>
                  Navigator.pop(c, int.tryParse(controller.text.trim())),
              child: const Text('Start')),
        ],
      ),
    );
    controller.dispose();
    if (minutes == null || minutes < 1 || minutes > 600) return;
    reader.setSleepTimer(Duration(minutes: minutes));
    if (context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final reader = AppServices.instance.reader;
    final theme = Theme.of(context);
    final left = reader.sleepRemaining;
    final status = reader.sleepAtChapterEnd
        ? 'Stops when this chapter ends'
        : left != null
            ? 'Stops in ${formatCountdown(left)}'
            : 'Off';
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sleep timer', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(status, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in sleepPresets)
                  ActionChip(
                    label: Text('$m min'),
                    onPressed: () {
                      reader.setSleepTimer(Duration(minutes: m));
                      Navigator.pop(context);
                    },
                  ),
                ActionChip(
                  avatar: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Custom'),
                  onPressed: () => _custom(context),
                ),
                ActionChip(
                  avatar: const Icon(Icons.menu_book_outlined, size: 18),
                  label: const Text('After this chapter'),
                  onPressed: () {
                    reader.sleepAfterChapter();
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
            if (reader.sleepActive) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                icon: const Icon(Icons.timer_off_outlined),
                label: const Text('Cancel timer'),
                onPressed: () {
                  reader.cancelSleep();
                  Navigator.pop(context);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
