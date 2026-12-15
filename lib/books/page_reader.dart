/// Reads the text off a photo of a book page. Two ways:
///
/// * [OnDevicePageReader] — Google ML Kit on the phone itself: free,
///   offline and quick, but Latin script only (English), and Android only.
/// * [AiPageReader] — the AI provider chosen in Settings reads the photo
///   (needs a model that reads images): any language (Telugu included),
///   copes with curled pages and odd layouts, works on Windows, but needs an
///   API key and an internet link.
library;

import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import '../ai/ai_service.dart';
import '../ai/ai_types.dart';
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
  final AiService _ai;

  AiPageReader(this._ai);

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
    final limit = _ai.maxImageBytes(AiFeature.pageOcr);
    if (limit != null && bytes.length > limit) {
      final mb = (limit / (1024 * 1024)).floor();
      throw PageReadError(
          'This photo is over $mb MB. Take it again or pick a smaller one.');
    }
    final AiResponse response;
    try {
      response = await _ai.generate(
        AiFeature.pageOcr,
        AiRequest(
          system: _system,
          messages: [
            AiMessage.user('Transcribe this page.',
                images: [AiImage(bytes, _mediaType(photo.path))]),
          ],
          jsonSchema: _schema,
          schemaName: 'page_text',
          maxTokens: 16000,
          lowEffort: true, // plain copying needs little thought
          timeout: const Duration(seconds: 120),
          retries: 2,
        ),
      );
    } on AiTruncatedError {
      throw const PageReadError('This page had more text than the AI could '
          'return in one go.');
    } on AiRefusedError {
      throw const PageReadError('The AI declined to read this page.');
    } on AiError catch (e) {
      throw PageReadError('$e');
    }
    final paragraphs = response.jsonObject()['paragraphs'];
    if (paragraphs is! List) {
      throw const PageReadError('The AI sent an answer the app could not read.');
    }
    return [
      for (final p in paragraphs.whereType<String>())
        if (p.trim().isNotEmpty) p.trim(),
    ];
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
  Future<void> close() async {}
}
