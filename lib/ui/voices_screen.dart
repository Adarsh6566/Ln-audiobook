/// Voices: every available narrator in one place — download, select, or add
/// one from a Hugging Face link. Benchmarks and thread tuning live in
/// Voice Lab.
library;

import 'package:flutter/material.dart';

import 'voice_lab_screen.dart';
import 'voice_picker.dart';

class VoicesScreen extends StatelessWidget {
  /// Picks the narrator for the open book only (the app-wide voice stays).
  final bool perBook;

  const VoicesScreen({super.key, this.perBook = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(perBook ? 'Voice for this book' : 'Voices')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          const SizedBox(height: 8),
          Text(perBook
              ? 'This voice is remembered for this book only.'
              : 'Tap a voice to download it, tap again to use it.'),
          const SizedBox(height: 8),
          VoicePicker(perBook: perBook),
          const SizedBox(height: 8),
          Text(
            "Voice licences aren't checked by this app.",
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.speed_outlined),
            title: const Text('Benchmarks & threads'),
            subtitle:
                const Text('Speed test and CPU threads live in Voice Lab'),
            onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const VoiceLabScreen())),
          ),
        ],
      ),
    );
  }
}
