/// Reader text settings sheet: face, size with live EN+TE preview,
/// background theme. (Line spacing, margins and highlight intensity come
/// with the chapter scrubber pass.)
library;

import 'package:flutter/material.dart';

import '../../services/app_services.dart';
import '../theme.dart';

class TextSettingsSheet extends StatelessWidget {
  const TextSettingsSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => const TextSettingsSheet(),
      );

  @override
  Widget build(BuildContext context) {
    final settings = AppServices.instance.settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final palette = readerPaletteFor(settings.readerBackground);
        final theme = Theme.of(context);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Text', style: theme.textTheme.titleLarge),
                const SizedBox(height: 16),
                // Live preview in the chosen face and background.
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: palette.background,
                    borderRadius: BorderRadius.circular(AppRadius.card),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: Text.rich(
                    TextSpan(
                      style: reading(
                          theme.textTheme.bodyLarge,
                          family: readerFamilyFor(settings.readerFont),
                          size: settings.textSize),
                      children: [
                        TextSpan(
                            style: reading(theme.textTheme.bodyLarge,
                                    family: readerFamilyFor(
                                        settings.readerFont),
                                    size: settings.textSize + 6)
                                .copyWith(color: palette.text),
                            text: 'Chapter One\n'),
                        TextSpan(
                            text:
                                'The door gave way with a crack like thunder. ',
                            style: TextStyle(color: palette.text)),
                        TextSpan(
                            text: 'వేమన పద్యం చదవడం సులభం.\n',
                            style: TextStyle(color: palette.text)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text('Face'),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: settings.readerFont,
                  decoration:
                      const InputDecoration(labelText: 'Reading face'),
                  items: [
                    for (final f in readerFontOptions)
                      DropdownMenuItem(value: f.id, child: Text(f.name)),
                  ],
                  onChanged: (v) {
                    if (v != null) settings.update(readerFont: v);
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Text('Size'),
                    Expanded(
                      child: Slider(
                        min: 14,
                        max: 30,
                        divisions: 16,
                        value: settings.textSize,
                        label: settings.textSize.round().toString(),
                        onChanged: (v) => settings.update(textSize: v),
                      ),
                    ),
                    Text('${settings.textSize.round()}',
                        style: theme.textTheme.bodyMedium),
                  ],
                ),
                const SizedBox(height: 8),
                const Text('Background'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in readerBackgroundOptions)
                      ChoiceChip(
                        avatar: Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: p.background,
                            shape: BoxShape.circle,
                            border: Border.all(
                                color: theme.colorScheme.outline),
                          ),
                        ),
                        label: Text(p.name),
                        selected: settings.readerBackground == p.id,
                        onSelected: (v) {
                          if (v) {
                            settings.update(readerBackground: p.id);
                          }
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
