/// Checks that bytes picked by the user really are a usable TrueType or
/// OpenType font before they are copied into the app and handed to
/// Flutter's font loader. Pure Dart (no Flutter, no IO) so corrupt and
/// unsupported files can be tested without a device.
///
/// This is a structural check: magic number, table directory inside the
/// file, the tables a renderer needs, and the `head` magic. It cannot prove
/// every glyph is sound, which is why [CustomFontStore] also treats a failed
/// load as "this font is broken" instead of crashing.
library;

import 'dart:convert';
import 'dart:typed_data';

/// Fonts bigger than this are refused (a CJK face can be tens of MB; the
/// reader loads the whole file into memory).
const maxFontBytes = 16 * 1024 * 1024;

/// Shown to the user as-is.
class FontImportError implements Exception {
  final String message;
  const FontImportError(this.message);

  @override
  String toString() => message;
}

class FontInfo {
  /// 'ttf' (TrueType outlines) or 'otf' (CFF outlines).
  final String format;

  /// The family name inside the file, when it could be read.
  final String? family;
  const FontInfo(this.format, this.family);
}

/// Returns what the file is, or throws [FontImportError] saying why not.
FontInfo validateFontBytes(Uint8List bytes) {
  if (bytes.isEmpty) throw const FontImportError('That file is empty.');
  if (bytes.length > maxFontBytes) {
    throw FontImportError(
      'That font is too large (over ${maxFontBytes ~/ (1024 * 1024)} MB).',
    );
  }
  if (bytes.length < 12)
    throw const FontImportError('That is not a font file.');
  final data = ByteData.sublistView(bytes);
  final tag = data.getUint32(0);
  final String format;
  switch (tag) {
    case 0x00010000:
    case 0x74727565: // 'true'
      format = 'ttf';
    case 0x4F54544F: // 'OTTO'
      format = 'otf';
    case 0x74746366: // 'ttcf'
      throw const FontImportError(
        'Font collections (.ttc) are not supported. Pick a single .ttf or .otf.',
      );
    case 0x774F4646: // 'wOFF'
    case 0x774F4632: // 'wOF2'
      throw const FontImportError(
        'Web fonts (.woff) are not supported. Pick a .ttf or .otf.',
      );
    default:
      throw const FontImportError('That is not a TrueType or OpenType font.');
  }

  final numTables = data.getUint16(4);
  if (numTables == 0 || numTables > 200) {
    throw const FontImportError('That font file is damaged.');
  }
  final dirEnd = 12 + numTables * 16;
  if (dirEnd > bytes.length) {
    throw const FontImportError('That font file is damaged (cut short).');
  }
  final tables = <String, ({int offset, int length})>{};
  for (var i = 0; i < numTables; i++) {
    final at = 12 + i * 16;
    final name = String.fromCharCodes(bytes.sublist(at, at + 4));
    final offset = data.getUint32(at + 8);
    final length = data.getUint32(at + 12);
    if (offset < dirEnd ||
        offset > bytes.length ||
        length > bytes.length - offset) {
      throw const FontImportError('That font file is damaged (cut short).');
    }
    tables[name] = (offset: offset, length: length);
  }

  final needed = format == 'ttf'
      ? const ['head', 'cmap', 'maxp', 'glyf', 'loca']
      : const ['head', 'cmap', 'maxp', 'CFF '];
  for (final t in needed) {
    if (!tables.containsKey(t)) {
      throw const FontImportError(
        'That font file is incomplete, so it cannot be used.',
      );
    }
  }
  final head = tables['head']!;
  if (head.length < 54 || data.getUint32(head.offset + 12) != 0x5F0F3CF5) {
    throw const FontImportError('That font file is damaged.');
  }
  return FontInfo(format, _familyName(bytes, data, tables['name']));
}

/// Family name from the `name` table (typographic family, else family).
/// Any trouble reading it just means "no name": the file name is used.
String? _familyName(
  Uint8List bytes,
  ByteData data,
  ({int offset, int length})? table,
) {
  if (table == null || table.length < 6) return null;
  try {
    final base = table.offset;
    final count = data.getUint16(base + 2);
    final strings = base + data.getUint16(base + 4);
    String? family;
    for (final wanted in const [16, 1]) {
      for (var i = 0; i < count; i++) {
        final r = base + 6 + i * 12;
        if (r + 12 > base + table.length) break;
        final platform = data.getUint16(r);
        final id = data.getUint16(r + 6);
        if (id != wanted || (platform != 3 && platform != 1 && platform != 0)) {
          continue;
        }
        final len = data.getUint16(r + 8);
        final start = strings + data.getUint16(r + 10);
        if (start + len > bytes.length || len == 0) continue;
        final raw = bytes.sublist(start, start + len);
        final text = platform == 1
            ? latin1.decode(raw, allowInvalid: true)
            : _utf16be(raw);
        if (text.trim().isNotEmpty) {
          family = text.trim();
          break;
        }
      }
      if (family != null) break;
    }
    return family;
  } catch (_) {
    return null;
  }
}

String _utf16be(Uint8List raw) {
  final units = <int>[
    for (var i = 0; i + 1 < raw.length; i += 2) (raw[i] << 8) | raw[i + 1],
  ];
  return String.fromCharCodes(units);
}

/// A tidy default name from a file name: "My-Font_Bold.ttf" → "My Font Bold".
String fontNameFromFile(String fileName) {
  final dot = fileName.lastIndexOf('.');
  final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
  final spaced = stem.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
  return spaced.isEmpty ? 'Imported font' : spaced;
}
