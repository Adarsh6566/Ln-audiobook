/// Reader text settings, grouped: Font, Size and spacing, Layout, Theme and
/// Highlight, with a live EN+TE preview on top. Everything here is display
/// only; changing it never alters sentences, highlight offsets or audio.
library;

import 'package:flutter/material.dart';

import '../../reader/custom_fonts.dart';
import '../../services/app_services.dart';
import '../../services/settings.dart';
import '../reader_typography.dart';
import '../theme.dart';
import 'font_manager_sheet.dart';

class TextSettingsSheet extends StatelessWidget {
  /// Default to the app's own; tests pass fakes.
  final Settings? settings;
  final CustomFontStore? fonts;

  const TextSettingsSheet({super.key, this.settings, this.fonts});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => const TextSettingsSheet(),
  );

  @override
  Widget build(BuildContext context) {
    final settings = this.settings ?? AppServices.instance.settings;
    final fontStore = fonts ?? AppServices.instance.fonts;
    return ListenableBuilder(
      listenable: Listenable.merge([settings, fontStore]),
      builder: (context, _) {
        final palette = readerPaletteFor(settings.readerBackground);
        final theme = Theme.of(context);
        final typo = ReaderTypography.from(settings, fontStore);
        final id = customFontId(settings.readerFont);
        if (id.isNotEmpty) fontStore.ensureLoaded(id);
        final font = id.isNotEmpty
            ? fontStore.byId(id)?.name ?? 'Default'
            : readerFontOptions
                  .firstWhere(
                    (o) => o.id == settings.readerFont,
                    orElse: () => readerFontOptions.first,
                  )
                  .name;
        TextStyle body(double size) => reading(
          theme.textTheme.bodyLarge,
          family: typo.family,
          size: size,
          height: 1.55 * typo.lineSpacing,
        ).copyWith(color: palette.text);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: palette.background,
                    borderRadius: BorderRadius.circular(AppRadius.card),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: Text.rich(
                    textAlign: typo.align,
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'Chapter One\n',
                          style: body(typo.size + 6),
                        ),
                        TextSpan(
                          text:
                              'The door gave way with a crack like thunder. '
                              'వేమన పద్యం చదవడం సులభం.',
                          style: body(typo.size),
                        ),
                      ],
                    ),
                  ),
                ),
                const _Group('Font'),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(font),
                  subtitle: const Text('Choose, add or remove fonts'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => FontManagerSheet.show(
                    context,
                    settings: settings,
                    fonts: fontStore,
                  ),
                ),
                const _Group('Size and spacing'),
                _SliderRow(
                  label: 'Size',
                  min: 14,
                  max: 30,
                  divisions: 16,
                  value: settings.textSize,
                  text: settings.textSize.round().toString(),
                  onChanged: (v) => settings.update(textSize: v),
                ),
                _SliderRow(
                  label: 'Lines',
                  min: 0.8,
                  max: 1.4,
                  divisions: 6,
                  value: settings.lineSpacing,
                  text: settings.lineSpacing.toStringAsFixed(1),
                  onChanged: (v) => settings.update(lineSpacing: v),
                ),
                _SliderRow(
                  label: 'Paragraphs',
                  min: 0.5,
                  max: 2.0,
                  divisions: 6,
                  value: settings.paragraphSpacing,
                  text: '${settings.paragraphSpacing.toStringAsFixed(2)}×',
                  onChanged: (v) => settings.update(paragraphSpacing: v),
                ),
                const _Group('Layout'),
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: [
                    for (var i = 0; i < readerMarginNames.length; i++)
                      ButtonSegment(
                        value: i,
                        label: Text(readerMarginNames[i]),
                      ),
                  ],
                  selected: {settings.readerMargin},
                  onSelectionChanged: (v) =>
                      settings.update(readerMargin: v.first),
                ),
                const SizedBox(height: 4),
                Text(
                  'Margins and reading width',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: 'start',
                      icon: Icon(Icons.format_align_left),
                      label: Text('Left'),
                    ),
                    ButtonSegment(
                      value: 'justify',
                      icon: Icon(Icons.format_align_justify),
                      label: Text('Justified'),
                    ),
                  ],
                  selected: {settings.textAlign},
                  onSelectionChanged: (v) =>
                      settings.update(textAlign: v.first),
                ),
                const _Group('Theme'),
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
                              color: theme.colorScheme.outline,
                            ),
                          ),
                        ),
                        label: Text(p.name),
                        selected: settings.readerBackground == p.id,
                        onSelected: (v) {
                          if (v) settings.update(readerBackground: p.id);
                        },
                      ),
                  ],
                ),
                const _Group('Highlight'),
                _SliderRow(
                  label: 'Strength',
                  min: 0.5,
                  max: 1.5,
                  divisions: 10,
                  value: settings.highlightStrength,
                  text: settings.highlightStrength.toStringAsFixed(1),
                  onChanged: (v) => settings.update(highlightStrength: v),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => settings.update(
                      textSize: 18,
                      lineSpacing: 1.0,
                      paragraphSpacing: 1.0,
                      readerMargin: 1,
                      textAlign: 'start',
                      highlightStrength: 1.0,
                      readerFont: readerFontOptions.first.id,
                      readerBackground: 'night',
                    ),
                    child: const Text('Reset to defaults'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Group extends StatelessWidget {
  final String text;
  const _Group(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 4),
      child: Text(
        text.toUpperCase(),
        style: theme.textTheme.labelMedium?.copyWith(
          letterSpacing: 1.2,
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  final String label;
  final double min, max, value;
  final int divisions;
  final String text;
  final ValueChanged<double> onChanged;

  const _SliderRow({
    required this.label,
    required this.min,
    required this.max,
    required this.divisions,
    required this.value,
    required this.text,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 88, child: Text(label)),
        Expanded(
          child: Slider(
            min: min,
            max: max,
            divisions: divisions,
            value: value.clamp(min, max),
            label: text,
            onChanged: onChanged,
          ),
        ),
        SizedBox(width: 44, child: Text(text, textAlign: TextAlign.end)),
      ],
    );
  }
}
