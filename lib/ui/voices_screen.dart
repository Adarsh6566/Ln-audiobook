/// Voices: every available narrator in one place — download, select, or add
/// one from a Hugging Face link. Benchmarks and thread tuning live in
/// Voice Lab.
library;

import 'package:flutter/material.dart';

import 'voice_lab_screen.dart';
import 'voice_picker.dart';

class VoicesScreen extends StatelessWidget {
  const VoicesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Voices')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          const SizedBox(height: 8),
          const Text('Tap a voice to download it, tap again to use it.'),
          const SizedBox(height: 8),
          const VoicePicker(),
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
