/// Confirm, then delete all generated audio. One implementation for Settings
/// and Voice Lab. Returns true when the audio was cleared.
library;

import 'package:flutter/material.dart';

import '../services/app_services.dart';

Future<bool> confirmAndClearAudio(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Clear generated audio?'),
      content: const Text('Only the generated speech goes. Your books and '
          'your place stay, and audio rebuilds as you listen.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Clear')),
      ],
    ),
  );
  if (ok != true) return false;
  final s = AppServices.instance;
  await s.reader.close();
  await s.library.deleteAudio();
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Generated audio cleared')));
  }
  return true;
}
