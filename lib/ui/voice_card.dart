import 'package:flutter/material.dart';

import '../services/voice_service.dart';
import '../tts/voice_pack.dart';

/// Download progress for the selected voice; disappears once it's installed
/// unless [showWhenInstalled].
class VoiceCard extends StatelessWidget {
  final VoiceService voice;
  final bool showWhenInstalled;

  const VoiceCard(
      {super.key, required this.voice, this.showWhenInstalled = false});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: voice,
      builder: (context, _) {
        if (voice.installed && !showWhenInstalled) {
          return const SizedBox.shrink();
        }
        final v = voice.voice;
        final busy = voice.installing.containsKey(v.pack.id);
        final theme = Theme.of(context);
        return Card(
          color: theme.colorScheme.primaryContainer.withValues(alpha: 0.55),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(Icons.record_voice_over_rounded,
                      color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Narrator: ${v.name}',
                        style: theme.textTheme.titleMedium),
                  ),
                ]),
                const SizedBox(height: 4),
                Text(v.description, style: theme.textTheme.bodySmall),
                const SizedBox(height: 8),
                if (busy) ...[
                  LinearProgressIndicator(
                      value: voice.stage == InstallStage.extracting
                          ? null
                          : voice.fraction),
                  const SizedBox(height: 8),
                  Text(voice.stage == InstallStage.extracting
                      ? 'Unpacking…'
                      : 'Downloading… ${(voice.fraction * 100).toStringAsFixed(0)}%'),
                ] else if (voice.installed)
                  const Text('Downloaded')
                else ...[
                  Text('One-time ${v.pack.sizeMb} MB download. Use Wi-Fi.'),
                  const SizedBox(height: 8),
                  FilledButton.tonal(
                      onPressed: voice.install,
                      child: const Text('Download voice')),
                ],
                if (voice.error != null) ...[
                  const SizedBox(height: 8),
                  Text(voice.error!,
                      style: TextStyle(color: theme.colorScheme.error)),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
