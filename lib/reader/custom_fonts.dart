/// Fonts the user imported for the reading screen: copied into the app's
/// private folder, registered with Flutter's [FontLoader] under a unique
/// family name, and listed in a small index file.
///
/// Why not `settings.json`: the font list is data with files behind it, so it
/// lives next to the files (`fonts/index.json`). Settings only holds which
/// face is selected, as `readerFont = 'custom:<id>'`; an id that no longer
/// resolves quietly falls back to the default face.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'font_validation.dart';

/// Prefix of a reader-font setting that points at an imported font.
const customFontPrefix = 'custom:';

String customFontId(String readerFont) =>
    readerFont.startsWith(customFontPrefix)
    ? readerFont.substring(customFontPrefix.length)
    : '';

class CustomFont {
  final String id;
  String name;
  final String file;
  CustomFont(this.id, this.name, this.file);

  /// The family name registered with the engine. Unique per import, so a
  /// re-imported or renamed font never collides with a cached one.
  String get family => 'custom_$id';

  String get settingValue => '$customFontPrefix$id';

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'file': file};
}

typedef FontRegistrar = Future<void> Function(String family, Uint8List bytes);

Future<void> _registerWithFlutter(String family, Uint8List bytes) async {
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
}

class CustomFontStore extends ChangeNotifier {
  final Directory dir;
  final FontRegistrar _register;
  final List<CustomFont> fonts = [];
  final Set<String> _loaded = {};
  final Set<String> _loading = {};
  final Set<String> _broken = {};

  CustomFontStore._(this.dir, this._register);

  /// Reads the index. A missing or damaged index is an empty list; entries
  /// whose file vanished are dropped.
  static Future<CustomFontStore> open(
    Directory dir, {
    FontRegistrar register = _registerWithFlutter,
  }) async {
    final s = CustomFontStore._(dir, register);
    final index = File(p.join(dir.path, 'index.json'));
    if (await index.exists()) {
      try {
        for (final e in jsonDecode(await index.readAsString()) as List) {
          final m = e as Map;
          final font = CustomFont(
            m['id'] as String,
            m['name'] as String,
            m['file'] as String,
          );
          if (await File(p.join(dir.path, font.file)).exists()) {
            s.fonts.add(font);
          }
        }
      } on FormatException {
        s.fonts.clear();
      } on TypeError {
        s.fonts.clear();
      }
    }
    return s;
  }

  CustomFont? byId(String id) {
    for (final f in fonts) {
      if (f.id == id) return f;
    }
    return null;
  }

  /// The family to draw with for a `readerFont` setting, or null when it is
  /// not an imported font, was deleted, failed to load, or is still loading.
  String? familyForSetting(String readerFont) {
    final id = customFontId(readerFont);
    if (id.isEmpty) return null;
    final f = byId(id);
    if (f == null || !_loaded.contains(id)) return null;
    return f.family;
  }

  bool isBroken(String id) => _broken.contains(id);
  bool isLoaded(String id) => _loaded.contains(id);

  /// Registers the font with the engine once. Safe to call every build.
  Future<void> ensureLoaded(String id) async {
    final f = byId(id);
    if (f == null ||
        _loaded.contains(id) ||
        _loading.contains(id) ||
        _broken.contains(id)) {
      return;
    }
    _loading.add(id);
    try {
      final bytes = await File(p.join(dir.path, f.file)).readAsBytes();
      await _register(f.family, bytes);
      _loaded.add(id);
    } catch (_) {
      // Unreadable or rejected by the engine: mark it so the list can say so
      // and the reader keeps its default face.
      _broken.add(id);
    } finally {
      _loading.remove(id);
      notifyListeners();
    }
  }

  /// Validates, copies and registers a font. Throws [FontImportError].
  Future<CustomFont> import(Uint8List bytes, String fileName) async {
    final info = validateFontBytes(bytes);
    final id = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final file = '$id.${info.format}';
    await dir.create(recursive: true);
    final target = File(p.join(dir.path, file));
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(target.path);
    final name = (info.family != null && info.family!.length <= 60)
        ? info.family!
        : fontNameFromFile(fileName);
    final font = CustomFont(id, name, file);
    try {
      await _register(font.family, bytes);
    } catch (_) {
      await target.delete();
      throw const FontImportError(
        'This font could not be loaded, so it was not added.',
      );
    }
    fonts.add(font);
    _loaded.add(id);
    await _saveIndex();
    notifyListeners();
    return font;
  }

  Future<void> rename(String id, String name) async {
    final f = byId(id);
    final clean = name.trim();
    if (f == null || clean.isEmpty) return;
    f.name = clean.length > 60 ? clean.substring(0, 60) : clean;
    await _saveIndex();
    notifyListeners();
  }

  /// Removes the file and the entry. The engine keeps the family in memory
  /// until the app restarts; nothing refers to it any more.
  Future<void> delete(String id) async {
    final f = byId(id);
    if (f == null) return;
    fonts.remove(f);
    _loaded.remove(id);
    final file = File(p.join(dir.path, f.file));
    if (await file.exists()) await file.delete();
    await _saveIndex();
    notifyListeners();
  }

  Future<void> _saveIndex() async {
    await dir.create(recursive: true);
    final index = File(p.join(dir.path, 'index.json'));
    final tmp = File('${index.path}.tmp');
    await tmp.writeAsString(jsonEncode([for (final f in fonts) f.toJson()]));
    await tmp.rename(index.path);
  }
}
