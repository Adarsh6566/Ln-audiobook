import 'dart:convert';
import 'dart:typed_data';

/// Builds a tiny but structurally valid TrueType (or CFF) font in memory:
/// enough tables for the validator, not for rendering.
Uint8List fakeFont({
  String family = 'Test Face',
  bool cff = false,
  List<String> drop = const [],
  int headMagic = 0x5F0F3CF5,
}) {
  final name = BytesBuilder();
  final utf16 = [
    for (final u in family.codeUnits) ...[u >> 8, u & 0xFF],
  ];
  // name table: format 0, count 1, stringOffset 18, one record (nameID 1).
  final nameBytes = ByteData(18);
  nameBytes.setUint16(2, 1);
  nameBytes.setUint16(4, 18);
  nameBytes.setUint16(6, 3); // platform: Windows
  nameBytes.setUint16(8, 1); // encoding: Unicode BMP
  nameBytes.setUint16(10, 0x409);
  nameBytes.setUint16(12, 1); // nameID: family
  nameBytes.setUint16(14, utf16.length);
  nameBytes.setUint16(16, 0);
  name.add(nameBytes.buffer.asUint8List());
  name.add(utf16);

  final head = ByteData(54)..setUint32(12, headMagic);
  final tables = <String, Uint8List>{
    'head': head.buffer.asUint8List(),
    'cmap': Uint8List(16),
    'maxp': Uint8List(6),
    'name': name.toBytes(),
    if (cff)
      'CFF ': Uint8List(8)
    else ...{
      'glyf': Uint8List(8),
      'loca': Uint8List(4),
    },
  }..removeWhere((k, _) => drop.contains(k));

  final n = tables.length;
  var offset = 12 + n * 16;
  final dir = ByteData(offset);
  dir.setUint32(0, cff ? 0x4F54544F : 0x00010000);
  dir.setUint16(4, n);
  final body = BytesBuilder();
  var i = 0;
  for (final e in tables.entries) {
    final at = 12 + i * 16;
    final tag = latin1.encode(e.key);
    for (var k = 0; k < 4; k++) {
      dir.setUint8(at + k, tag[k]);
    }
    dir.setUint32(at + 8, offset);
    dir.setUint32(at + 12, e.value.length);
    body.add(e.value);
    offset += e.value.length;
    i++;
  }
  return Uint8List.fromList([...dir.buffer.asUint8List(), ...body.toBytes()]);
}
