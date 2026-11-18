/// Reads the text off a photo of a book page. Two ways:
///
/// * [OnDevicePageReader] — Google ML Kit on the phone itself: free,
///   offline and quick, but Latin script only (English), and Android only.
/// * [AiPageReader] — Claude reads the photo: any language (Telugu
///   included), copes with curled pages and odd layouts, works on Windows,
///   but needs the Anthropic API key from Settings and an internet link.
library;

import 'dart:convert';
import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:http/http.dart' as http;

import 'ocr_text.dart';

abstract interface class PageReader {
  /// The page's paragraphs, in reading order.
  Future<List<String>> read(File photo);

  Future<void> close();
}

class PageReadError implements Exception {
  final String message;

  const PageReadError(this.message);

  @override
  String toString() => message;
}

class OnDevicePageReader implements PageReader {
  /// ML Kit has no Windows build.
  static bool get available => Platform.isAndroid || Platform.isIOS;

  final _recognizer = TextRecognizer(script: TextRecognitionScript.latin);

  @override
  Future<List<String>> read(File photo) async {
    final result =
        await _recognizer.processImage(InputImage.fromFilePath(photo.path));
    return paragraphsFromLines([
      for (final block in result.blocks)
        for (final line in block.lines)
          OcrLine(line.text, line.boundingBox.left, line.boundingBox.top,
              line.boundingBox.right, line.boundingBox.bottom),
    ]);
  }

  @override
  Future<void> close() => _recognizer.close();
}

class AiPageReader implements PageReader {
  static const model = 'claude-opus-5-5';
  static final _endpoint = Uri.parse('https://api.anthropic.com/v1/messages');

  /// The API refuses images over 5 MB (before base64).
  static const maxBytes = 5 * 1024 * 1024;

  final String apiKey;
  final http.Client _http;

  AiPageReader(this.apiKey, {http.Client? client})
      : _http = client ?? http.Client();

  static const _system =
      'You transcribe photographs of printed book pages so they can be read '
      'aloud. Copy the text exactly as printed, in its original language and '
      'script (for example English or Telugu); never translate, summarise, '
      'correct or add words. Give each paragraph as one item, in reading '
      'order. Join words hyphenated across line breaks. Leave out page '
      'numbers, running headers and footers, and any text that is not part '
      'of the page itself (a facing page, the table it lies on). Keep '
      'chapter headings as their own item. If a word is unreadable, give '
      'your best reading of it. If the photo holds no readable text, return '
      'an empty list.';

  static const _schema = {
    'type': 'object',
    'properties': {
      'paragraphs': {
        'type': 'array',
        'items': {'type': 'string'},
      },
    },
    'required': ['paragraphs'],
    'additionalProperties': false,
  };

  @override
  Future<List<String>> read(File photo) async {
    final bytes = await photo.readAsBytes();
    if (bytes.length > maxBytes) {
      throw const PageReadError(
          'This photo is over 5 MB. Take it again or pick a smaller one.');
    }
    final body = jsonEncode({
      'model': model,
      'max_tokens': 16000,
      'system': _system,
      'messages': [
        {
          'role': 'user',
          'content': [
            {
              'type': 'image',
              'source': {
                'type': 'base64',
                'media_type': _mediaType(photo.path),
                'data': base64Encode(bytes),
              },
            },
            {'type': 'text', 'text': 'Transcribe this page.'},
          ],
        },
      ],
      'output_config': {
        // Plain copying needs little thought.
        'effort': 'low',
        'format': {'type': 'json_schema', 'schema': _schema},
      },
      // If a safety check declines the request, let the API retry it on a
      // fallback model instead of failing the page.
      'fallbacks': 'default',
    });

    final response = await _send(body);
    final json = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
    final stop = json['stop_reason'];
    if (stop == 'refusal') {
      throw const PageReadError('The AI declined to read this page.');
    }
    if (stop == 'max_tokens') {
      throw const PageReadError('This page had more text than the AI could '
          'return in one go.');
    }
    final text = (json['content'] as List)
        .whereType<Map>()
        .where((b) => b['type'] == 'text')
        .map((b) => b['text'] as String)
        .join();
    final paragraphs = (jsonDecode(text) as Map)['paragraphs'] as List;
    return [
      for (final p in paragraphs.cast<String>())
        if (p.trim().isNotEmpty) p.trim(),
    ];
  }

  Future<http.Response> _send(String body) async {
    for (var attempt = 0;; attempt++) {
      final http.Response response;
      try {
        response = await _http
            .post(_endpoint,
                headers: {
                  'content-type': 'application/json',
                  'x-api-key': apiKey,
                  'anthropic-version': '2023-06-01',
                  'anthropic-beta': 'server-side-fallback-2026-07-01',
                },
                body: body)
            .timeout(const Duration(seconds: 120));
      } on Exception catch (e) {
        if (attempt == 0) continue;
        throw PageReadError('Could not reach the AI service ($e).');
      }
      final code = response.statusCode;
      if (code == 200) return response;
      final retryable = code == 429 || code == 529 || code >= 500;
      if (retryable && attempt < 2) {
        await Future<void>.delayed(Duration(seconds: 2 << attempt));
        continue;
      }
      throw PageReadError(_explain(code, response.body));
    }
  }

  static String _explain(int code, String body) {
    String detail = '';
    try {
      detail = ((jsonDecode(body) as Map)['error'] as Map)['message'] as String;
    } catch (_) {}
    return switch (code) {
      401 => 'Your Anthropic API key was rejected. Check it in Settings.',
      402 => 'Your Anthropic account is out of credits.',
      403 => 'This API key is not allowed to use $model.',
      429 => 'Too many AI requests right now; try again in a minute.',
      529 => 'The AI service is overloaded; try again shortly.',
      _ => 'AI request failed (HTTP $code). $detail'.trim(),
    };
  }

  static String _mediaType(String path) {
    final ext = path.toLowerCase().split('.').last;
    return switch (ext) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      _ => 'image/jpeg',
    };
  }

  @override
  Future<void> close() async => _http.close();
}
