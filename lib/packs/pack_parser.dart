/// Turns a set of in-memory files into a validated [LoadedPack], or throws a
/// [PackException]. This is the only door a pack goes through, whether it
/// comes from an import (zip) or from the installed folder at start-up, so
/// disk contents are re-verified (hash and schema) on every load.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'limits.dart';
import 'manifest.dart';
import 'pack_archive.dart';
import 'pack_error.dart';
import 'schemas.dart';

class LoadedPack {
  LoadedPack(this.manifest, this.payload, this.files);

  final PackManifest manifest;
  final PackPayload payload;

  /// All files by path (including `manifest.json`), verified.
  final Map<String, Uint8List> files;

  String get id => manifest.id;
  PackType get type => manifest.type;
}

Object? _json(Uint8List bytes, String what) {
  try {
    return jsonDecode(utf8.decode(bytes));
  } on FormatException {
    throw PackException(PackFailure.badManifest, '$what is not valid JSON.');
  }
}

LoadedPack parsePack(Map<String, Uint8List> files, {required String appVersion}) {
  checkTotals(files.values.map((b) => b.length));
  for (final e in files.entries) {
    checkPackPath(e.key);
    checkFileSize(e.key, e.value.length);
  }
  final manifestBytes = files['manifest.json'];
  if (manifestBytes == null) {
    throw PackException(PackFailure.badManifest, 'The pack has no manifest.json.');
  }
  final manifest = PackManifest.parse(_json(manifestBytes, 'manifest.json'));

  final declared = manifest.files.toSet();
  if (declared.length != manifest.files.length) {
    throw PackException(PackFailure.badManifest, 'The manifest lists a file twice.');
  }
  for (final f in declared) {
    checkPackPath(f);
  }
  final actual = files.keys.where((k) => k != 'manifest.json').toSet();
  if (declared.difference(actual).isNotEmpty || actual.difference(declared).isNotEmpty) {
    throw PackException(PackFailure.badManifest,
        'The files in the pack do not match the manifest file list.');
  }
  if (!declared.contains('data.json')) {
    throw PackException(PackFailure.badManifest, 'The pack has no data.json.');
  }

  // Integrity first: nothing below runs on bytes that do not match.
  if (payloadSha256(files) != manifest.sha256) {
    throw PackException(PackFailure.hashMismatch,
        'The pack files do not match their checksum, so the pack was not installed.');
  }
  if (compareVersions(manifest.minAppVersion, appVersion) > 0) {
    throw PackException(PackFailure.unsupported,
        'This pack needs app version ${manifest.minAppVersion} or newer.');
  }

  final payload = parsePayload(
    manifest.type,
    _json(files['data.json']!, 'data.json'),
    hasFile: declared.contains,
    readText: (p) {
      final b = files[p];
      if (b == null || !declared.contains(p)) return null;
      if (!p.toLowerCase().endsWith('.svg')) return null;
      return utf8.decode(b, allowMalformed: true);
    },
  );
  _checkUnusedFileTypes(manifest, files);
  return LoadedPack(manifest, payload, files);
}

/// Only cover sets may carry SVG/PNG, only text presets fonts; a theme
/// with a font in it is not a theme.
void _checkUnusedFileTypes(PackManifest m, Map<String, Uint8List> files) {
  for (final name in m.files) {
    final ext = name.split('.').last.toLowerCase();
    final ok = switch (ext) {
      'json' => true,
      'svg' || 'png' => m.type == PackType.coverSet,
      'ttf' || 'otf' => m.type == PackType.textPreset,
      _ => false,
    };
    if (!ok) {
      throw PackException(PackFailure.badFileType,
          '"$name" is not allowed in a ${m.type.wire} pack.');
    }
  }
  if (m.files.length > maxPackFiles) {
    throw PackException(PackFailure.tooManyFiles, 'Too many files.');
  }
}
