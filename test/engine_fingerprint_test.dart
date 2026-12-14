// Gated (ENGINE_FP=<out file>): writes a fingerprint of what each preset
// engine says, to compare before and after a change to the engine worker.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:audiobook/tts/tts_engine.dart';
import 'package:audiobook/tts/voice_catalog.dart';
import 'package:audiobook/tts/voice_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  final out = Platform.environment['ENGINE_FP'];
  final root = Directory(Platform.environment['VOICE_TEST_DIR'] ??
      'C:/Users/DELL/dev/test-assets');
  test('fingerprint', () async {
    final dir = p.join(Platform.environment['LOCALAPPDATA']!, 'Pub', 'Cache',
        'hosted', 'pub.dev', 'sherpa_onnx_windows-1.13.8', 'windows');
    DynamicLibrary.open(p.join(dir, 'onnxruntime.dll'));
    DynamicLibrary.open(p.join(dir, 'sherpa-onnx-c-api.dll'));
    final rows = <String>[];
    for (final v in voiceCatalog) {
      if (!Directory(p.join(root.path, v.pack.id)).existsSync()) continue;
      final e = await TtsEngine.start(await VoiceStore.at(root).locate(v));
      try {
        final r = await e.synthesize('The rain had not stopped for three days.');
        var abs = 0.0;
        for (final s in r.samples) {
          abs += s.abs();
        }
        rows.add(jsonEncode({
          'voice': '${v.id}/${v.pack.id}',
          'rate': r.sampleRate,
          'n': r.samples.length,
          'abs': double.parse(abs.toStringAsFixed(2))
        }));
      } finally {
        e.dispose();
      }
    }
    File(out!).writeAsStringSync(rows.join('\n'));
  }, skip: out == null ? 'set ENGINE_FP' : false, timeout: const Timeout(Duration(minutes: 8)));
}
