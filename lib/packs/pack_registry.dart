/// Installed packs: `packs/<id>/<version>/` folders plus `packs.json`
/// (enabled flags, order, safe mode), written to `.tmp` then renamed like the
/// rest of the app's files. A pack that fails validation on load is skipped
/// with a readable reason and the default behaviour is used; safe mode turns
/// every pack off at once.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'manifest.dart';
import 'pack_archive.dart';
import 'pack_effects.dart';
import 'pack_error.dart';
import 'pack_parser.dart';
import 'schemas.dart';

class PackEntry {
  PackEntry({required this.id, required this.version, required this.type, this.enabled = false});

  final String id;
  final String version;
  final PackType type;
  bool enabled;

  Map<String, Object?> toJson() =>
      {'id': id, 'version': version, 'type': type.wire, 'enabled': enabled};
}

class SkippedPack {
  const SkippedPack(this.id, this.reason);
  final String id;
  final String reason;
}

class PackRegistry {
  PackRegistry._(this.root, this.appVersion);

  final Directory root;
  final String appVersion;

  /// Entries in the user-visible order (earlier wins for same-type packs).
  final List<PackEntry> entries = [];
  final Map<String, LoadedPack> _loaded = {};
  final List<SkippedPack> skipped = [];

  /// Disables every pack without uninstalling anything.
  bool safeMode = false;

  File get _file => File(p.join(root.path, 'packs.json'));
  Directory _dir(String id, String version) =>
      Directory(p.join(root.path, 'packs', id, version));

  /// Opens the registry. Never throws for a bad pack or a bad registry file:
  /// they land in [skipped] and the defaults apply.
  static Future<PackRegistry> load(Directory root, {required String appVersion}) async {
    final r = PackRegistry._(root, appVersion);
    var raw = <String, dynamic>{};
    try {
      if (await r._file.exists()) {
        final j = jsonDecode(await r._file.readAsString());
        if (j is Map<String, dynamic>) raw = j;
      }
    } catch (_) {
      r.skipped.add(const SkippedPack('packs.json',
          'The pack list could not be read, so all packs are off until you re-enable them.'));
    }
    r.safeMode = raw['safe_mode'] == true; // default: off
    final list = raw['packs'];
    if (list is List) {
      for (final e in list) {
        if (e is! Map) continue;
        final id = e['id'], version = e['version'];
        final type = PackType.fromWire(e['type']);
        if (id is! String || version is! String || type == null) continue;
        final entry = PackEntry(
            id: id, version: version, type: type, enabled: e['enabled'] == true);
        try {
          r._loaded[id] = await r._readFromDisk(entry);
          r.entries.add(entry);
        } on PackException catch (ex) {
          r.skipped.add(SkippedPack(id, ex.message));
        } on FileSystemException {
          r.skipped.add(SkippedPack(id, 'The pack files are missing.'));
        }
      }
    }
    r._enforceOneTheme();
    return r;
  }

  Future<LoadedPack> _readFromDisk(PackEntry e) async {
    final dir = _dir(e.id, e.version);
    final files = <String, Uint8List>{};
    await for (final f in dir.list(recursive: true, followLinks: false)) {
      if (f is! File) continue;
      files[p.posix.joinAll(p.split(p.relative(f.path, from: dir.path)))] =
          await f.readAsBytes();
    }
    final pack = parsePack(files, appVersion: appVersion);
    if (pack.id != e.id || pack.manifest.version != e.version) {
      throw PackException(PackFailure.badManifest,
          'The pack folder does not match its manifest.');
    }
    return pack;
  }

  Future<void> _save() async {
    await root.create(recursive: true);
    final tmp = File('${_file.path}.tmp');
    await tmp.writeAsString(jsonEncode({
      'version': 1,
      'safe_mode': safeMode,
      'packs': [for (final e in entries) e.toJson()],
    }), flush: true);
    await tmp.rename(_file.path);
  }

  /// Validates and installs a zip. The pack starts disabled: the user reads
  /// [PackType.summary] and then enables it. Throws [PackException].
  Future<PackEntry> install(Uint8List zipBytes) async {
    final files = readPackZip(zipBytes);
    final pack = parsePack(files, appVersion: appVersion);
    final id = pack.id, version = pack.manifest.version;

    final dest = _dir(id, version);
    final stage = Directory(p.join(root.path, 'staging', '$id-$version'));
    if (await stage.exists()) await stage.delete(recursive: true);
    for (final e in files.entries) {
      // Names were vetted by checkPackPath; still confirm containment.
      final out = File(p.join(stage.path, e.key));
      if (!p.isWithin(stage.path, out.path)) {
        throw PackException(PackFailure.unsafePath, 'The pack contains an unsafe file name.');
      }
      await out.parent.create(recursive: true);
      await out.writeAsBytes(e.value, flush: true);
    }
    final existing = entries.indexWhere((e) => e.id == id);
    var enabled = false;
    if (existing >= 0) {
      enabled = entries[existing].enabled;
      await _removeFolder(id);
    }
    if (await dest.exists()) await dest.delete(recursive: true);
    await dest.parent.create(recursive: true);
    await stage.rename(dest.path);

    final entry = PackEntry(id: id, version: version, type: pack.type, enabled: enabled);
    if (existing >= 0) {
      entries[existing] = entry;
    } else {
      entries.add(entry);
    }
    _loaded[id] = pack;
    skipped.removeWhere((s) => s.id == id);
    _enforceOneTheme(prefer: enabled ? entry : null);
    await _save();
    return entry;
  }

  Future<void> _removeFolder(String id) async {
    final d = Directory(p.join(root.path, 'packs', id));
    if (await d.exists()) await d.delete(recursive: true);
  }

  /// Uninstall: files go, behaviour reverts (Section 10.3 rule 13).
  Future<void> remove(String id) async {
    entries.removeWhere((e) => e.id == id);
    _loaded.remove(id);
    skipped.removeWhere((s) => s.id == id);
    await _removeFolder(id);
    await _save();
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final e = entries.firstWhere((e) => e.id == id);
    e.enabled = enabled;
    // Rule 11: one active theme at a time; the newly enabled one wins.
    if (enabled && e.type == PackType.theme) _enforceOneTheme(prefer: e);
    await _save();
  }

  Future<void> setSafeMode(bool on) async {
    safeMode = on;
    await _save();
  }

  /// Moves a pack to [newIndex] in the order shown to the user.
  Future<void> move(String id, int newIndex) async {
    final i = entries.indexWhere((e) => e.id == id);
    if (i < 0) return;
    final e = entries.removeAt(i);
    entries.insert(newIndex.clamp(0, entries.length), e);
    await _save();
  }

  void _enforceOneTheme({PackEntry? prefer}) {
    final themes = entries.where((e) => e.type == PackType.theme && e.enabled).toList();
    if (themes.length < 2) return;
    final keep = prefer ?? themes.first;
    for (final t in themes) {
      if (t != keep) t.enabled = false;
    }
  }

  LoadedPack? loaded(String id) => _loaded[id];

  bool isActive(PackEntry e) => !safeMode && e.enabled && _loaded.containsKey(e.id);

  Iterable<LoadedPack> _active(PackType t) => entries
      .where((e) => e.type == t && isActive(e))
      .map((e) => _loaded[e.id]!);

  /// The one active theme, or null for the built-in look.
  ThemePayload? get activeTheme =>
      _active(PackType.theme).map((l) => l.payload as ThemePayload).firstOrNull;

  /// Phrases to mute from all enabled skip-rule packs. Mute only.
  List<String> get mutedPhrases => [
        for (final l in _active(PackType.skipRules))
          ...(l.payload as SkipRulesPayload).phrases
      ];

  Map<String, String> get pronunciations => mergePronunciations(
      _active(PackType.pronunciation).map((l) => l.payload as PronunciationPayload));

  /// Identity of everything enabled that can change speech: pack id,
  /// version, payload hash and order. Fold it into the audio cache key so
  /// toggling a pack invalidates stale audio (AGENTS rule 1 for packs).
  /// Empty when nothing speech-affecting is active, including safe mode.
  String cacheIdentity() {
    final parts = <String>[
      for (final e in entries)
        if (e.type.affectsSpeech && isActive(e))
          '${e.id}@${e.version}#${_loaded[e.id]!.manifest.sha256}'
    ];
    if (parts.isEmpty) return '';
    return sha256.convert(utf8.encode(parts.join('|'))).toString().substring(0, 16);
  }
}
