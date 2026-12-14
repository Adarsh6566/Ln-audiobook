/// Reader fonts: the built-in faces, the fonts you imported, and the import
/// button. Each imported font shows a preview in its own face and can be
/// selected, renamed or deleted. Only the reading screen uses these.
library;

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../reader/custom_fonts.dart';
import '../../reader/font_validation.dart';
import '../../services/app_services.dart';
import '../../services/settings.dart';
import '../theme.dart';

const _previewText = 'The quick brown fox · వేమన పద్యం · “…” 123';

class FontManagerSheet extends StatefulWidget {
  /// Supplies the font file; defaults to the system file picker. Tests pass
  /// their own so no dialog is needed.
  final Future<({String name, Uint8List bytes})?> Function()? pickFile;
  final Settings? settings;
  final CustomFontStore? fonts;

  const FontManagerSheet({super.key, this.pickFile, this.settings, this.fonts});

  static Future<void> show(
    BuildContext context, {
    Settings? settings,
    CustomFontStore? fonts,
  }) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => FontManagerSheet(settings: settings, fonts: fonts),
  );

  @override
  State<FontManagerSheet> createState() => _FontManagerSheetState();
}

class _FontManagerSheetState extends State<FontManagerSheet> {
  Settings get _settings => widget.settings ?? AppServices.instance.settings;
  CustomFontStore get _fonts => widget.fonts ?? AppServices.instance.fonts;
  bool _busy = false;

  Future<({String name, Uint8List bytes})?> _pick() async {
    final custom = widget.pickFile;
    if (custom != null) return custom();
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['ttf', 'otf'],
    );
    if (picked == null) return null;
    return (name: picked.name, bytes: await picked.readAsBytes());
  }

  Future<void> _import() async {
    setState(() => _busy = true);
    try {
      final file = await _pick();
      if (file == null) return;
      final font = await _fonts.import(file.bytes, file.name);
      await _settings.update(readerFont: font.settingValue);
      _say('Added "${font.name}" and selected it.');
    } on FontImportError catch (e) {
      _say(e.message);
    } catch (_) {
      // A picker or disk failure must not crash the sheet.
      _say('That file could not be read.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _rename(CustomFont f) async {
    final controller = TextEditingController(text: f.name);
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Rename font'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 60,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    // Not disposed here: the dialog is still animating out and draws the
    // field once more. It has no listeners, so it is simply collected.
    if (name != null) await _fonts.rename(f.id, name);
  }

  Future<void> _delete(CustomFont f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete "${f.name}"?'),
        content: const Text(
          'The font file is removed from this app. '
          'Your original file is not touched.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    // Deleting the face in use puts the default back.
    if (_settings.readerFont == f.settingValue) {
      await _settings.update(readerFont: readerFontOptions.first.id);
    }
    await _fonts.delete(f.id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([_settings, _fonts]),
        builder: (context, _) {
          final current = _settings.readerFont;
          for (final f in _fonts.fonts) {
            _fonts.ensureLoaded(f.id);
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Fonts', style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  'Used for the chapter text only. Telugu and symbols fall '
                  'back to the built-in fonts, so they never show as boxes.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                RadioGroup<String>(
                  groupValue: current,
                  onChanged: (v) {
                    if (v != null) _settings.update(readerFont: v);
                  },
                  child: Column(
                    children: [
                      for (final o in readerFontOptions)
                        RadioListTile<String>(
                          contentPadding: EdgeInsets.zero,
                          value: o.id,
                          title: Text(o.name),
                          subtitle: Text(
                            _previewText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: reading(
                              theme.textTheme.bodyMedium,
                              family: o.family,
                              size: 15,
                            ),
                          ),
                          secondary: o.id == readerFontOptions.first.id
                              ? const Chip(label: Text('Default'))
                              : null,
                        ),
                      for (final f in _fonts.fonts) _customTile(theme, f),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _import,
                  icon: const Icon(Icons.upload_file_outlined),
                  label: Text(_busy ? 'Adding…' : 'Add a font (.ttf or .otf)'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _customTile(ThemeData theme, CustomFont f) {
    final broken = _fonts.isBroken(f.id);
    final ready = _fonts.isLoaded(f.id);
    return RadioListTile<String>(
      key: ValueKey('font-${f.id}'),
      contentPadding: EdgeInsets.zero,
      value: f.settingValue,
      enabled: !broken,
      title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: broken
          ? const Text('This font could not be loaded. Delete it.')
          : Text(
              _previewText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ready
                  ? reading(
                      theme.textTheme.bodyMedium,
                      family: f.family,
                      size: 15,
                    )
                  : null,
            ),
      secondary: PopupMenuButton<String>(
        tooltip: 'Font options',
        onSelected: (v) => v == 'rename' ? _rename(f) : _delete(f),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'rename', child: Text('Rename')),
          PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
    );
  }
}
