/// Playback speed sheet: slider plus presets, applies instantly.
library;

import 'package:flutter/material.dart';

import '../../services/app_services.dart';
import '../theme.dart';

class SpeedSheet extends StatelessWidget {
  const SpeedSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => const SpeedSheet(),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([s.settings, s.reader]),
      builder: (context, _) {
        final speed = s.speed;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Speed', style: theme.textTheme.titleLarge),
                    const Spacer(),
                    Text('${speed.toStringAsFixed(2)}×',
                        style: theme.textTheme.titleLarge?.copyWith(
                            color: theme.colorScheme.primary)),
                  ],
                ),
                Slider(
                  min: 0.5,
                  max: 2.0,
                  divisions: 30,
                  value: speed.clamp(0.5, 2.0),
                  label: '${speed.toStringAsFixed(2)}×',
                  onChanged: (v) => _setSpeed(s, v),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in readerSpeeds)
                      ChoiceChip(
                        label: Text('$preset×'),
                        selected: speed == preset,
                        showCheckmark: false,
                        onSelected: (_) => _setSpeed(s, preset),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                    s.reader.book == null
                        ? 'Applies instantly, even mid-sentence.'
                        : 'Saved for this book. The default stays in Settings.',
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        );
      },
    );
  }

  void _setSpeed(AppServices s, double value) {
    s.setSpeed(value);
  }
}
