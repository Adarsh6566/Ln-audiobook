/// Voices added by pasting a Hugging Face link. The repo's file list says
/// which kind of model it is, so any sherpa-onnx voice repo works.
library;

import 'dart:async';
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
/// of (path, size). With no [hfPath] only the repo root is considered;
/// pass a subfolder to detect a voice living in one. Throws
/// [CustomVoiceError] if it isn't a usable voice.
VoicePack detectVoicePack(String repo, List<(String, int)> listing,
    {String hfPath = ''}) {
  // Names relative to the searched folder; files in deeper folders do
  // not belong to the voice in this one.
  String? relative(String path) {
    if (hfPath.isEmpty) return path.contains('/') ? null : path;
    const sep = '/';
    if (!path.startsWith('$hfPath$sep')) return null;
    final rest = path.substring(hfPath.length + 1);
    return rest.contains('/') ? null : rest;
  }

  final names = <String, int>{};
  for (final (path, size) in listing) {
    final rel = relative(path);
    if (rel != null && rel.isNotEmpty) names[rel] = size;
  }
  int size(Iterable<String> files) => (files
          .map((f) => names[f] ?? 0)
          .fold(0, (n, s) => n + s) /
      (1024 * 1024))
    .ceil();
  String? first(bool Function(String) test) {
    for (final n in names.keys) {
      if (test(n)) return n;
    }
    return null;
  }

  String withDir(String n) => hfPath.isEmpty ? n : '$hfPath/$n';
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
    final found = files.cast<String>();
    return VoicePack(
        id: id, model: VoiceModel.supertonic, sizeMb: size(found),
        hfRepo: repo, hfPath: hfPath, files: found.map(withDir).toList());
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
        hfPath: hfPath,
        files: files.map(withDir).toList());
  }

  final onnx = first((n) => n.endsWith('.onnx'));
  if (onnx != null && tokens != null) {
    final files = [onnx, tokens];
    return VoicePack(
        id: id, model: VoiceModel.piper, sizeMb: size(files),
        hfRepo: repo, hfPath: hfPath, files: files.map(withDir).toList());
  }

  // Raw Piper dist repos ship just `<voice>.onnx` + `<voice>.onnx.json`
  // (no tokens.txt): the installer converts them on the way in.
  final rawJson =
      onnx == null ? null : first((n) => n == '$onnx.json');
  if (onnx != null && rawJson != null) {
    // Telugu voices (te_IN-…, te-…) need the Telugu pronunciation
    // dictionary, exactly like the catalog Telugu packs.
    final telugu = RegExp(r'^te[_-]', caseSensitive: false).hasMatch(onnx);
    return VoicePack(
        id: id, model: VoiceModel.piper, sizeMb: size([onnx, rawJson]),
        hfRepo: repo, hfPath: hfPath,
        files: [withDir(onnx), withDir(rawJson)],
        rawPiper: true,
        espeakVoice: telugu ? 'te' : 'en-us',
        language: telugu ? 'Telugu' : 'English',
        espeakFiles: telugu ? const {'te_dict': _teDictUrl} : const {});
  }
  throw const CustomVoiceError(
      'That repo doesn\'t look like a sherpa-onnx voice (Piper, Kitten, '
      'Kokoro or Supertonic).');
}

/// Download URL of the Telugu pronunciation dictionary (also used by the
/// catalog Telugu packs): raw-Piper Telugu repos need it, and the app's
/// bundled espeak data is English-only.
const _teDictUrl = 'https://huggingface.co/csukuangfj/kokoro-multi-lang-v1_0/'
    'resolve/main/espeak-ng-data/te_dict';

/// A download is only offered up to this size without an extra confirm;
/// above it the UI asks first (phone storage and mobile data are real).
const maxUnaskedDownloadMb = 300;

/// Finds the folder holding a voice: the repo root first, then each
/// subfolder shallowest-first (many repos keep each voice in its own
/// folder). The returned pack carries its folder as [VoicePack.hfPath].
VoicePack detectVoicePackAnywhere(
    String repo, List<(String, int)> listing) {
  bool hasOnnx(String dir) => listing.any((f) =>
      f.$1.endsWith('.onnx') &&
      (dir.isEmpty
          ? !f.$1.contains('/')
          : f.$1.startsWith('$dir/') &&
              !f.$1.substring(dir.length + 1).contains('/')));
  final dirs = <String>{};
  if (hasOnnx('')) dirs.add('');
  for (final (path, _) in listing) {
    final slash = path.lastIndexOf('/');
    if (slash > 0) dirs.add(path.substring(0, slash));
  }
  final ordered = dirs.toList()
    ..sort((a, b) => a.split('/').length.compareTo(b.split('/').length));
  CustomVoiceError? last;
  for (final dir in ordered.where(hasOnnx)) {
    try {
      return detectVoicePack(repo, listing, hfPath: dir);
    } on CustomVoiceError catch (e) {
      last = e;
    }
  }
  throw last ??
      const CustomVoiceError(
          'That repo doesn\'t look like a sherpa-onnx voice (Piper, Kitten, '
          'Kokoro or Supertonic).');
}

/// Lists the repo's files with sizes via the Hugging Face API.
/// Tries the `main` branch, then `master`. Network trouble surfaces as a
/// plain-English [CustomVoiceError], never a raw client exception.
Future<List<(String, int)>> listHfRepo(String repo,
    {http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    CustomVoiceError? missing;
    for (final branch in const ['main', 'master']) {
      http.Response response;
      try {
        response = await c
            .get(Uri.parse(
                'https://huggingface.co/api/models/$repo/tree/$branch?recursive=true'))
            .timeout(const Duration(seconds: 30));
      } on TimeoutException {
        throw CustomVoiceError(
            'Hugging Face is not answering. Check your connection and try again.');
      } on http.ClientException {
        throw CustomVoiceError(
            'Could not reach Hugging Face. Check your connection and try again.');
      }
      if (response.statusCode == 200) {
        return [
          for (final f in (jsonDecode(response.body) as List).cast<Map>())
            if (f['type'] == 'file')
              (f['path'] as String, (f['size'] as num?)?.toInt() ?? 0),
        ];
      }
      if (response.statusCode == 403) {
        throw CustomVoiceError(
            'That repo is private or gated — check the name, or open it in a '
            'browser once if it needs access approval.');
      }
      if (response.statusCode == 401 || response.statusCode == 404) {
        missing ??= CustomVoiceError(
            'No public Hugging Face repo named "$repo".');
        continue;
      }
      throw CustomVoiceError(
          'Hugging Face answered HTTP ${response.statusCode}.');
    }
    throw missing ??
        CustomVoiceError('No public Hugging Face repo named "$repo".');
  } finally {
    if (client == null) c.close();
  }
}

Map<String, Object?> voiceToJson(Voice v) => {
      'v': 1,
      'id': v.id,
      'name': v.name,
      'speakerId': v.speakerId,
      'noiseScale': v.noiseScale,
      'noiseScaleW': v.noiseScaleW,
      'steps': v.steps,
      'lang': v.lang,
      'pack': {
        'id': v.pack.id,
        'model': v.pack.model.name,
        'sizeMb': v.pack.sizeMb,
        'hfRepo': v.pack.hfRepo,
        'hfPath': v.pack.hfPath,
        'files': v.pack.files,
        'rawPiper': v.pack.rawPiper,
        'espeakVoice': v.pack.espeakVoice,
        'language': v.pack.language,
        'espeakFiles': v.pack.espeakFiles,
      },
    };

Voice voiceFromJson(Map json) {
  final pack = json['pack'] as Map;
  num numOf(Object? v, num fallback) =>
      v is num ? v : num.tryParse('$v') ?? fallback;
  return Voice(
    id: json['id'] as String,
    name: json['name'] as String,
    description: pack['hfRepo'] == null
        ? 'Custom voice'
        : 'Added from huggingface.co/${pack['hfRepo']}',
    speakerId: (json['speakerId'] as num?)?.toInt() ?? 0,
    noiseScale: numOf(json['noiseScale'], 0.667).toDouble(),
    noiseScaleW: numOf(json['noiseScaleW'], 0.8).toDouble(),
    steps: (json['steps'] as num?)?.toInt() ?? 5,
    lang: json['lang'] as String? ?? 'en',
    pack: VoicePack(
      id: pack['id'] as String,
      model: VoiceModel.values.asNameMap()[pack['model']] ?? VoiceModel.piper,
      sizeMb: (pack['sizeMb'] as num?)?.toInt() ?? 0,
      hfRepo: pack['hfRepo'] as String?,
      hfPath: pack['hfPath'] as String? ?? '',
      files: (pack['files'] as List?)?.cast<String>() ?? const [],
      rawPiper: pack['rawPiper'] as bool? ?? false,
      espeakVoice: pack['espeakVoice'] as String? ?? 'en-us',
      language: pack['language'] as String? ?? 'English',
      espeakFiles: (pack['espeakFiles'] as Map?)
              ?.map((k, v) => MapEntry(k as String, v as String)) ??
          const {},
    ),
  );
}
