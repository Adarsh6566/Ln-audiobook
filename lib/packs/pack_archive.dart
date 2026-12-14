/// Archive and file-name checks (Section 10.3 rules 2 and 3). Packs are read
/// into memory as `path -> bytes`; nothing is ever extracted by trusting a
/// name from the archive, and nothing is decompressed before the declared
/// sizes pass the caps (zip-bomb guard).
library;

import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

import 'limits.dart';
import 'pack_error.dart';

final RegExp _safeName = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');

/// Throws unless [name] is a relative, ASCII, traversal-free path made of
/// safe segments with an allowed extension.
void checkPackPath(String name) {
  if (name.isEmpty || name.length > maxPathLength) {
    throw PackException(PackFailure.unsafePath, 'A file name in this pack is invalid.');
  }
  if (name.startsWith('/') ||
      name.contains('\\') ||
      name.contains(':') ||
      RegExp(r'[^\x21-\x7E]').hasMatch(name)) {
    throw PackException(PackFailure.unsafePath,
        'The pack contains an unsafe file name ("${_shown(name)}").');
  }
  final segments = name.split('/');
  for (final s in segments) {
    if (s == '..' || s == '.' || s.isEmpty || !_safeName.hasMatch(s) || s.endsWith('.')) {
      throw PackException(PackFailure.unsafePath,
          'The pack contains an unsafe file name ("${_shown(name)}").');
    }
  }
  final dot = segments.last.lastIndexOf('.');
  final ext = dot < 0 ? '' : segments.last.substring(dot + 1).toLowerCase();
  if (!allowedExtensions.contains(ext)) {
    throw PackException(PackFailure.badFileType,
        'The pack contains a file type that is not allowed ("${_shown(name)}").');
  }
}

String _shown(String s) {
  final clean = s.replaceAll(RegExp(r'[^\x20-\x7E]'), '?');
  return clean.length > 40 ? '${clean.substring(0, 40)}...' : clean;
}

/// Size cap for one file by type.
void checkFileSize(String name, int size) {
  final ext = name.split('.').last.toLowerCase();
  if (ext == 'svg' && size > maxSvgBytes) {
    throw PackException(PackFailure.tooLarge,
        '"$name" is larger than ${maxSvgBytes ~/ 1024} KB.');
  }
  if ((ext == 'ttf' || ext == 'otf') && size > maxFontBytes) {
    throw PackException(PackFailure.tooLarge,
        '"$name" is larger than ${maxFontBytes ~/ (1024 * 1024)} MB.');
  }
}

/// Total-size and count caps over declared sizes.
void checkTotals(Iterable<int> sizes) {
  var n = 0, total = 0;
  for (final s in sizes) {
    n++;
    total += s;
    if (n > maxPackFiles) {
      throw PackException(PackFailure.tooManyFiles,
          'The pack has more than $maxPackFiles files.');
    }
    if (total > maxPackBytes) {
      throw PackException(PackFailure.tooLarge,
          'The pack is larger than ${maxPackBytes ~/ (1024 * 1024)} MB.');
    }
  }
}

/// Reads a zip into memory after vetting every entry name and declared size.
Map<String, Uint8List> readPackZip(Uint8List zipBytes) {
  if (zipBytes.length > maxPackBytes) {
    throw PackException(PackFailure.tooLarge,
        'The pack is larger than ${maxPackBytes ~/ (1024 * 1024)} MB.');
  }
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(zipBytes);
  } catch (_) {
    throw PackException(PackFailure.badArchive, 'This file is not a valid pack archive.');
  }
  final entries = archive.files.where((f) => f.isFile).toList();
  // Names first, then sizes, then (and only then) decompress.
  for (final f in entries) {
    checkPackPath(f.name);
  }
  if (entries.map((f) => f.name).toSet().length != entries.length) {
    throw PackException(PackFailure.badArchive, 'The pack lists a file twice.');
  }
  checkTotals(entries.map((f) => f.size));
  for (final f in entries) {
    checkFileSize(f.name, f.size);
  }
  final out = <String, Uint8List>{};
  for (final f in entries) {
    final bytes = Uint8List.fromList(f.content);
    if (bytes.length != f.size) {
      throw PackException(PackFailure.badArchive, 'The pack archive is damaged.');
    }
    out[f.name] = bytes;
  }
  return out;
}

/// SHA-256 over the payload: every file except `manifest.json`, sorted by
/// path, each contributing `path`, a NUL, its byte length, a NUL and its
/// bytes. The manifest is excluded because it carries the hash itself.
String payloadSha256(Map<String, Uint8List> files) {
  final paths = files.keys.where((k) => k != 'manifest.json').toList()..sort();
  final sink = _DigestSink();
  final conv = sha256.startChunkedConversion(sink);
  for (final p in paths) {
    final b = files[p]!;
    conv.add(Uint8List.fromList([...p.codeUnits, 0, ...'${b.length}'.codeUnits, 0]));
    conv.add(b);
  }
  conv.close();
  return sink.value.toString();
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
