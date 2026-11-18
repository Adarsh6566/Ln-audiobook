/// Voices added by pasting a Hugging Face link. The repo's file list says
/// which kind of model it is, so any sherpa-onnx voice repo works.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'voice_pack.dart';

class CustomVoiceError implements Exception {
  final String message;

  const CustomVoiceError(this.message);

  @override
  String toString() => message;
}

/// "https://huggingface.co/owner/name[/tree/main…]" or "owner/name" → "owner/name".
String? parseHfRepo(String input) {
  final s = input.trim();
  final url = RegExp(r'huggingface\.co/([\w.-]+/[\w.-]+)').firstMatch(s);
  if (url != null) return url.group(1);
  return RegExp(r'^[\w.-]+/[\w.-]+$').hasMatch(s) ? s : null;
}

/// Works out the model type and the files to download from a repo listing
/// of (path, size). Throws [CustomVoiceError] if it isn't a usable voice.
VoicePack detectVoicePack(String repo, List<(String, int)> listing) {
  final names = {for (final (path, _) in listing) path};
  int size(Iterable<String> files) => (listing
              .where((f) => files.contains(f.$1))
              .fold(0, (n, f) => n + f.$2) /
          (1024 * 1024))
      .ceil();
  String? first(bool Function(String) test) =>
      names.where((n) => !n.contains('/') && test(n)).firstOrNull;
  final id = 'hf-${repo.replaceAll('/', '--')}';

  final duration = first((n) => n.startsWith('duration_predictor') && n.endsWith('.onnx'));
  if (duration != null) {
    final files = [
      duration,
      first((n) => n.startsWith('text_encoder') && n.endsWith('.onnx')),
      first((n) => n.startsWith('vector_estimator') && n.endsWith('.onnx')),
      first((n) => n.startsWith('vocoder') && n.endsWith('.onnx')),
      first((n) => n == 'tts.json'),
      first((n) => n.startsWith('unicode_indexer')),
      first((n) => n == 'voice.bin'),
    ];
    if (files.contains(null)) {
      throw const CustomVoiceError('This Supertonic repo is missing files.');
    }
    return VoicePack(
        id: id, model: VoiceModel.supertonic, sizeMb: size(files.cast()),
        hfRepo: repo, files: files.cast());
  }

  final model = first((n) => n.startsWith('model') && n.endsWith('.onnx'));
  final voices = first((n) => n == 'voices.bin');
  final tokens = first((n) => n == 'tokens.txt');
  if (model != null && voices != null && tokens != null) {
    final lexicon = first((n) => n == 'lexicon-us-en.txt');
    final files = [model, voices, tokens, ?lexicon];
    return VoicePack(
        id: id,
        model: lexicon != null ? VoiceModel.kokoro : VoiceModel.kitten,
        sizeMb: size(files),
        hfRepo: repo,
        files: files);
  }

  final onnx = first((n) => n.endsWith('.onnx'));
  if (onnx != null && tokens != null) {
    final files = [onnx, tokens];
    return VoicePack(
        id: id, model: VoiceModel.piper, sizeMb: size(files),
        hfRepo: repo, files: files);
  }
  throw const CustomVoiceError(
      'That repo doesn\'t look like a sherpa-onnx voice (Piper, Kitten, '
      'Kokoro or Supertonic).');
}

/// Lists the repo's files with sizes via the Hugging Face API.
Future<List<(String, int)>> listHfRepo(String repo, {http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final response = await c.get(
        Uri.parse('https://huggingface.co/api/models/$repo/tree/main?recursive=true'));
    if (response.statusCode == 404 || response.statusCode == 401) {
      throw CustomVoiceError('No public Hugging Face repo named "$repo".');
    }
    if (response.statusCode != 200) {
      throw CustomVoiceError('Hugging Face answered HTTP ${response.statusCode}.');
    }
    return [
      for (final f in (jsonDecode(response.body) as List).cast<Map>())
        if (f['type'] == 'file') (f['path'] as String, (f['size'] as num?)?.toInt() ?? 0),
    ];
  } finally {
    if (client == null) c.close();
  }
}

Map<String, Object?> voiceToJson(Voice v) => {
      'id': v.id,
      'name': v.name,
      'speakerId': v.speakerId,
      'pack': {
        'id': v.pack.id,
        'model': v.pack.model.name,
        'sizeMb': v.pack.sizeMb,
        'hfRepo': v.pack.hfRepo,
        'files': v.pack.files,
      },
    };

Voice voiceFromJson(Map json) {
  final pack = json['pack'] as Map;
  return Voice(
    id: json['id'] as String,
    name: json['name'] as String,
    description: 'Added from huggingface.co/${pack['hfRepo']}',
    speakerId: json['speakerId'] as int,
    pack: VoicePack(
      id: pack['id'] as String,
      model: VoiceModel.values.byName(pack['model'] as String),
      sizeMb: pack['sizeMb'] as int,
      hfRepo: pack['hfRepo'] as String?,
      files: (pack['files'] as List).cast<String>(),
    ),
  );
}
