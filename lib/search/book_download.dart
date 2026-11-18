/// Downloads a book file found by search, with progress, so it can be
/// handed to `importBook` like a file picked from the phone.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'book_search.dart';

/// No free book is this big; a bigger answer is a mistake or an attack.
const maxBookBytes = 150 * 1024 * 1024;

/// Downloads [url]. [onProgress] gets the fraction done (0..1), or null
/// while the size is unknown (Wikisource builds its EPUBs on request and
/// sends no length).
Future<Uint8List> downloadBook(Uri url, http.Client client,
    {void Function(double? fraction)? onProgress}) async {
  final request = http.Request('GET', url)
    ..headers['User-Agent'] = searchUserAgent;
  final http.StreamedResponse response;
  try {
    response = await client
        .send(request)
        .timeout(const Duration(minutes: 3)); // Wikisource is slow to start
  } on Exception catch (e) {
    throw SearchError('Could not reach ${url.host} ($e).');
  }
  if (response.statusCode != 200) {
    throw SearchError('${url.host} answered HTTP ${response.statusCode}.');
  }
  final total = response.contentLength;
  if (total != null && total > maxBookBytes) {
    throw const SearchError('This file is too big to download.');
  }
  final out = BytesBuilder(copy: false);
  try {
    await for (final chunk
        in response.stream.timeout(const Duration(seconds: 60))) {
      out.add(chunk);
      if (out.length > maxBookBytes) {
        throw const SearchError('This file is too big to download.');
      }
      onProgress?.call(total == null || total == 0 ? null : out.length / total);
    }
  } on TimeoutException {
    throw const SearchError('The download stalled. Try again.');
  } on http.ClientException catch (e) {
    throw SearchError('The download was interrupted ($e).');
  }
  final bytes = out.takeBytes();
  if (!looksLikeEpub(bytes)) {
    throw const SearchError(
        'The site did not send a book file. Try another result.');
  }
  return bytes;
}

/// EPUB files are zip archives, which start with "PK". Anything else (an
/// error page, a login page) is not a book.
bool looksLikeEpub(Uint8List bytes) =>
    bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B;

/// A safe file name for the importer, which reads the kind from the
/// extension and the book title from the name.
String epubFileName(String title) {
  final clean = title
      .replaceAll(RegExp(r'[\\/:*?"<>|\r\n]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return '${clean.isEmpty ? 'Book' : clean}.epub';
}
