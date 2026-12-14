/// Voices are downloadable model packages, not something baked into the app.
/// A [VoicePack] is one download (a model, sometimes with several speakers);
/// a [Voice] is one narrator you can pick: a pack, a speaker in it, and how
/// it's tuned. [VoiceStore] fetches packs and finds their files on disk.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// The model families sherpa-onnx can run, each configured differently.
enum VoiceModel { kokoro, kitten, piper, supertonic, pocket }

class VoicePack {
  final String id;
  final VoiceModel model;
  final int sizeMb;

  /// Individual files from a Hugging Face repo (preferred: no unpacking).
  final String? hfRepo;
  final List<String> files;

  /// Or a .tar.bz2 archive (how the original Kokoro voice was installed).
  final Uri? archiveUrl;

  /// Folder inside [hfRepo] that holds [files] (empty = the repo root).
  final String hfPath;

  /// A Piper voice as published by the Piper project: just `<voice>.onnx` and
  /// `<voice>.onnx.json`. sherpa-onnx wants a `tokens.txt` and a few metadata
  /// entries inside the model, so the installer adds both after downloading.
  /// [espeakVoice] and [language] feed that metadata.
  final bool rawPiper;
  final String espeakVoice;
  final String language;

  /// Extra pronunciation dictionaries (`te_dict`…) this voice needs beyond
  /// the English data shipped with the app: file name → download URL.
  final Map<String, String> espeakFiles;

  const VoicePack({
    required this.id,
    required this.model,
    required this.sizeMb,
    this.hfRepo,
    this.files = const [],
    this.archiveUrl,
    this.hfPath = '',
    this.rawPiper = false,
    this.espeakVoice = 'en-us',
    this.language = 'English',
    this.espeakFiles = const {},
  });

  /// Piper, Kitten and Kokoro turn text into phonemes with espeak-ng.
  /// Supertonic and Pocket carry their own tokenisers.
  bool get needsEspeak =>
      model != VoiceModel.supertonic && model != VoiceModel.pocket;

  List<(String, Uri)> get downloads => [
        for (final f in files)
          (
            f,
            Uri.parse('https://huggingface.co/$hfRepo/resolve/main/'
                '${hfPath.isEmpty ? '' : '$hfPath/'}$f')
          ),
      ];
}

class Voice {
  final String id;
  final String name;
  final String description;
  final VoicePack pack;
  final int speakerId;

  /// Piper: prosody randomness. Lower = steadier, less sing-song.
  final double noiseScale;
  final double noiseScaleW;

  /// Supertonic: refinement steps (more = cleaner, slower).
  final int steps;

  /// ISO code of the language the voice speaks ('en', 'te'…), used to pick
  /// a warm-up phrase and to label the voice.
  final String lang;

  /// Pocket: file name of the reference clip (inside the pack) whose voice
  /// is imitated. Null for every other model.
  final String? referenceFile;

  /// Pocket: absolute path of a clip kept outside the pack, for voices
  /// cloned from the user's own recording (see clone_profiles.dart). Wins
  /// over [referenceFile].
  final String? referencePath;

  /// False until the voice has been heard on a real phone. It was verified
  /// on Windows (a real synthesis ran) but not yet on Android, so the
  /// picker says so on phones. Existing voices are known to work there.
  final bool phoneChecked;

  const Voice({
    required this.id,
    required this.name,
    required this.description,
    required this.pack,
    this.speakerId = 0,
    this.noiseScale = 0.667,
    this.noiseScaleW = 0.8,
    this.steps = 5,
    this.lang = 'en',
    this.referenceFile,
    this.referencePath,
    this.phoneChecked = true,
  });
}

/// Absolute paths of an installed voice's files, plus how to drive it —
/// everything the TTS isolate needs, as plain sendable data.
class VoiceFiles {
  final VoiceModel model;
  final Map<String, String> paths;
  final int speakerId;
  final Map<String, num> tuning;

  /// ISO code of the language the voice speaks ('en', 'te'…).
  final String lang;

  const VoiceFiles(this.model, this.paths, this.speakerId, this.tuning,
      {this.lang = 'en'});

  Map<String, Object> toMessage() => {
        'model': model.name,
        'paths': paths,
        'speakerId': speakerId,
        'tuning': tuning,
        'lang': lang,
      };
}

enum InstallStage { downloading, extracting, done }

typedef InstallProgress = void Function(InstallStage stage, double fraction);

/// Cooperative cancellation for a voice install. Checked between files and
/// on every downloaded chunk; aborting keeps the `.part` file so a later
/// install resumes where it stopped.
class InstallCancel {
  bool _cancelled = false;

  /// Completes when the install that owns this token has unwound
  /// (success, failure or cancellation), so [VoiceService.remove] can
  /// wait for open files to close before deleting the directory.
  final Completer<void> _done = Completer<void>();

  /// True once [cancel] has been called.
  bool get isCancelled => _cancelled;

  Future<void> get done => _done.future;

  void cancel() {
    _cancelled = true;
  }

  void complete() {
    if (!_done.isCompleted) _done.complete();
  }
}

class InstallCancelledError implements Exception {
  const InstallCancelledError();

  @override
  String toString() => 'Voice download cancelled.';
}

class VoiceStore {
  final Directory root;

  /// Installs English pronunciation data (shipped inside the app) into the
  /// given folder; needed by every model except Supertonic.
  final Future<void> Function(Directory target)? installEspeak;

  /// Voices live in `root/<pack id>`; [root] is created on first install.
  VoiceStore.at(this.root, {this.installEspeak});

  Directory _packDir(VoicePack pack) => Directory(p.join(root.path, pack.id));
  File _marker(VoicePack pack) => File(p.join(_packDir(pack).path, '.installed'));
  Directory get _sharedEspeak => Directory(p.join(root.path, 'espeak-ng-data'));

  Future<bool> isInstalled(VoicePack pack) => _marker(pack).exists();

  /// True when the install marker is present AND its files verify:
  /// every recorded file exists with the recorded size. Repairs
  /// bookkeeping without downloading: legacy timestamp markers are
  /// validated with [locate] and adopted (or dropped when broken), and a
  /// dead marker is deleted so the next install starts clean.
  Future<bool> verify(VoicePack pack) async {
    final marker = _marker(pack);
    if (!await marker.exists()) return false;
    Map? manifest;
    try {
      manifest = jsonDecode(await marker.readAsString()) as Map;
    } catch (_) {
      manifest = null;
    }
    if (manifest == null || manifest['v'] != 1) {
      // Legacy marker (just a timestamp) or garbage: no sizes to check
      // against, so validate via locate() and adopt what is on disk.
      final dir = _packDir(pack);
      if (pack.hfRepo != null) {
        // Check downloadable files against the server before trusting
        // them: a truncated earlier download must not be adopted.
        for (final (name, url) in pack.downloads) {
          final target = File(p.join(dir.path, name));
          if (!await target.exists()) continue;
          final want = await _remoteLength(url);
          if (want != null && await target.length() != want) {
            await target.delete();
          }
        }
      }
      try {
        await locate(Voice(id: '', name: '', description: '', pack: pack));
      } catch (_) {
        await marker.delete();
        return false;
      }
      await _writeMarker(pack, await _snapshot(dir));
      return true;
    }
    final files = (manifest['files'] as Map?) ?? {};
    for (final entry in files.entries) {
      final f = File(p.join(_packDir(pack).path, entry.key as String));
      if (!await f.exists() || await f.length() != (entry.value as num)) {
        return false;
      }
    }
    return true;
  }

  /// Relative path → byte size for everything installed under [dir],
  /// skipping bookkeeping files (.installed, .prepared, .part, .tmp).
  Future<Map<String, int>> _snapshot(Directory dir) async {
    final out = <String, int>{};
    if (!await dir.exists()) return out;
    await for (final e in dir.list(recursive: true)) {
      if (e is! File) continue;
      final name = p.basename(e.path);
      if (name.startsWith('.') || name.endsWith('.part') || name.endsWith('.tmp')) {
        continue;
      }
      out[p.relative(e.path, from: dir.path)] = await e.length();
    }
    return out;
  }

  /// Sizes recorded by the last successful install (file name → bytes),
  /// or empty when there is no (readable, current-version) manifest.
  Future<Map<String, int>> _manifestSizes(VoicePack pack) async {
    try {
      final manifest =
          jsonDecode(await _marker(pack).readAsString()) as Map;
      if (manifest['v'] != 1) return {};
      return {
        for (final e in (manifest['files'] as Map).entries)
          e.key as String: (e.value as num).toInt()
      };
    } catch (_) {
      return {};
    }
  }
  Future<void> _writeMarker(VoicePack pack, Map<String, int> files) async {
    final marker = _marker(pack);
    final tmp = File('${marker.path}.tmp');
    await tmp.writeAsString(jsonEncode({
      'v': 1,
      'installedAt': DateTime.now().toIso8601String(),
      'files': files,
    }));
    await tmp.rename(marker.path);
  }

  /// The server's declared size for [url] (HEAD request), or null when it
  /// cannot be determined. Never throws.
  Future<int?> _remoteLength(Uri url) async {
    final client = http.Client();
    try {
      final res = await client
          .head(url)
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      return int.tryParse(res.headers['content-length'] ?? '');
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  Future<void> install(VoicePack pack, InstallProgress onProgress,
      {InstallCancel? cancel}) async {
    if (cancel?.isCancelled == true) throw const InstallCancelledError();
    final dir = _packDir(pack);
    await dir.create(recursive: true);
    if (pack.archiveUrl == null &&
        pack.needsEspeak &&
        !await _hasEspeak(dir) &&
        !await _hasEspeak(_sharedEspeak) &&
        installEspeak == null) {
      // Fail before downloading anything: without pronunciation data the
      // models cannot load at all. (Archive packs may bundle their own
      // espeak data, so they still check after unpacking, below.)
      throw StateError('No pronunciation data');
    }
    if (pack.hfRepo != null) {
      await _installFiles(pack, dir, onProgress, cancel: cancel);
      if (cancel?.isCancelled == true) throw const InstallCancelledError();
      if (pack.rawPiper) await _preparePiper(pack, dir);
    } else {
      await _installArchive(pack, dir, onProgress, cancel: cancel);
    }
    if (pack.needsEspeak && !await _hasEspeak(dir) && !await _hasEspeak(_sharedEspeak)) {
      if (installEspeak == null) throw StateError('No pronunciation data');
      await installEspeak!(_sharedEspeak);
    }
    await _installEspeakFiles(pack, cancel: cancel);
    await locate(Voice(id: '', name: '', description: '', pack: pack));
    await _writeMarker(pack, await _snapshot(dir));
    onProgress(InstallStage.done, 1);
  }

  /// Fetches pronunciation dictionaries the shipped English data lacks.
  /// Empty files are rejected (a truncated dict breaks every voice that
  /// needs it), and a corrupt dict left by an older version is refetched
  /// instead of trusted.
  Future<void> _installEspeakFiles(VoicePack pack,
      {InstallCancel? cancel}) async {
    for (final entry in pack.espeakFiles.entries) {
      if (cancel?.isCancelled == true) throw const InstallCancelledError();
      final target = File(p.join(_sharedEspeak.path, entry.key));
      if (await target.exists()) {
        if (await target.length() > 0) continue;
        await target.delete(); // left over from an older broken version
      }
      await _sharedEspeak.create(recursive: true);
      final partial = File('${target.path}.part');
      await _download(Uri.parse(entry.value), partial, (_) {}, cancel: cancel);
      if (await partial.length() == 0) {
        await partial.delete();
        throw StateError(
            'Pronunciation data is corrupt (${entry.key}); try again to re-download it.');
      }
      await partial.rename(target.path);
    }
  }

  /// Turns a Piper download into something sherpa-onnx can load: writes
  /// `tokens.txt` from the voice's `.onnx.json`, and appends the metadata
  /// sherpa reads (sample rate, speakers, espeak voice…) to the model. An
  /// ONNX file is a protobuf, and the metadata is a repeated field, so
  /// appending encoded entries to the end is a valid way to add them.
  Future<void> _preparePiper(VoicePack pack, Directory dir) async {
    final done = File(p.join(dir.path, '.prepared'));
    if (await done.exists()) return;
    final model = pack.files.firstWhere((f) => f.endsWith('.onnx'));
    final config = jsonDecode(
        await File(p.join(dir.path, '$model.json')).readAsString()) as Map;

    final tokens = StringBuffer();
    for (final e in (config['phoneme_id_map'] as Map).entries) {
      tokens.write('${e.key} ${(e.value as List).first}\n');
    }
    await File(p.join(dir.path, 'tokens.txt')).writeAsString(tokens.toString());

    final meta = {
      'model_type': 'vits',
      'comment': 'piper',
      'language': pack.language,
      'voice': pack.espeakVoice,
      'has_espeak': '1',
      'n_speakers': '${config['num_speakers'] ?? 1}',
      'sample_rate': '${(config['audio'] as Map)['sample_rate']}',
    };
    final sink = File(p.join(dir.path, model)).openWrite(mode: FileMode.append);
    try {
      for (final e in meta.entries) {
        sink.add(onnxMetadataEntry(e.key, e.value));
      }
    } finally {
      await sink.close();
    }
    await done.writeAsString('1');
  }

  /// Bytes on disk for an installed [pack] (including any `.part` file of
  /// an interrupted download), 0 when nothing is there.
  Future<int> installedBytes(VoicePack pack) async {
    final dir = _packDir(pack);
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final e in dir.list(recursive: true)) {
      if (e is File) total += await e.length();
    }
    return total;
  }

  /// Bytes taken by the pronunciation data shared by all espeak voices.
  Future<int> sharedEspeakBytes() async {
    if (!await _sharedEspeak.exists()) return 0;
    var total = 0;
    await for (final e in _sharedEspeak.list(recursive: true)) {
      if (e is File) total += await e.length();
    }
    return total;
  }

  Future<void> remove(VoicePack pack) async {
    final dir = _packDir(pack);
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  /// Deletes the shared pronunciation data (only call when no installed
  /// voice needs it any more — see VoiceService.remove).
  Future<void> pruneSharedEspeak() async {
    if (await _sharedEspeak.exists()) {
      await _sharedEspeak.delete(recursive: true);
    }
  }

  /// Whether [d] holds espeak data (archives unpack it into a subfolder).
  Future<bool> _hasEspeak(Directory d) async {
    if (!await d.exists()) return false;
    return d
        .list(recursive: true)
        .any((e) => e is File && p.basename(e.path) == 'phontab');
  }

  /// Files are fetched one by one; each resumes if a previous try was cut off.
  /// A present file is only trusted when its size matches the install
  /// manifest (or the server's declared length for legacy installs);
  /// anything else is deleted and fetched again, so a truncated earlier
  /// download can never pass as complete.
  Future<void> _installFiles(VoicePack pack, Directory dir,
      InstallProgress onProgress,
      {InstallCancel? cancel}) async {
    final total = pack.sizeMb * 1024 * 1024;
    var done = 0;
    final expected = await _manifestSizes(pack);
    for (final (name, url) in pack.downloads) {
      if (cancel?.isCancelled == true) throw const InstallCancelledError();
      final target = File(p.join(dir.path, name));
      if (await target.exists()) {
        final want = expected[name] ?? await _remoteLength(url);
        if (want == null || await target.length() == want) {
          done += await target.length();
          continue;
        }
        await target.delete(); // wrong size: refetch cleanly below.
      }
      final partial = File('${target.path}.part');
      final start = done;
      await _download(url, partial, (bytes) {
        onProgress(InstallStage.downloading,
            total == 0 ? 0 : ((start + bytes) / total).clamp(0, 1).toDouble());
      }, cancel: cancel);
      await partial.rename(target.path);
      await _rejectTextModel(target);
      done += await target.length();
    }
  }

  /// A model file that is really a web page, an error message or a Git LFS
  /// pointer (what a proxy or a bad link hands back with HTTP 200) must not
  /// be kept: it would only fail later with a cryptic load error.
  Future<void> _rejectTextModel(File file) async {
    if (!file.path.endsWith('.onnx')) return;
    final raf = await file.open();
    final List<int> head;
    try {
      head = await raf.read(64);
    } finally {
      await raf.close();
    }
    if (looksLikeText(head)) {
      await file.delete();
      throw StateError('${p.basename(file.path)} is not a voice model (the '
          'server sent text instead). Try again later.');
    }
  }

  Future<void> _installArchive(
      VoicePack pack, Directory dir, InstallProgress onProgress,
      {InstallCancel? cancel}) async {
    if (cancel?.isCancelled == true) throw const InstallCancelledError();
    // Keep the archive until it unpacks cleanly, so a failed unpack or a
    // dropped connection never costs a second download.
    final archive = File(p.join(root.path, '${pack.id}.tar.bz2'));
    final partial = File('${archive.path}.part');
    // v0.1 saved downloads as "<id>.download"; reuse it rather than refetch.
    final legacy = File(p.join(root.path, '${pack.id}.download'));
    if (await legacy.exists() && !await partial.exists()) {
      await legacy.rename(partial.path);
    }
    if (!await archive.exists()) {
      final total = pack.sizeMb * 1024 * 1024;
      await _download(pack.archiveUrl!, partial, (bytes) {
        onProgress(InstallStage.downloading,
            total == 0 ? 0 : (bytes / total).clamp(0, 1).toDouble());
      }, cancel: cancel);
      await partial.rename(archive.path);
    }

    if (cancel?.isCancelled == true) throw const InstallCancelledError();
    onProgress(InstallStage.extracting, 0);
    try {
      // bz2 decoding is pure Dart and slow; keep it off the UI isolate. The
      // job must be built by a top-level function: a closure written here
      // would capture this method's context (including the UI callback) and
      // the isolate would refuse to send it.
      await Isolate.run(_extractJob(archive.path, dir.path));
      await locate(Voice(id: '', name: '', description: '', pack: pack));
    } catch (_) {
      // Most likely a corrupt download; start clean next time.
      await archive.delete();
      await dir.delete(recursive: true);
      rethrow;
    }
    await archive.delete();
  }

  /// Finds the model files wherever the download put them (archives usually
  /// unpack into a folder named after themselves, but don't rely on it).
  Future<VoiceFiles> locate(Voice voice) async {
    final pack = voice.pack;
    final dir = _packDir(pack);
    final files = await dir
        .list(recursive: true)
        .where((e) => e is File && !e.path.endsWith('.part'))
        .map((e) => e.path)
        .toList();

    String find(bool Function(String name) test, String what) =>
        files.firstWhere((f) => test(p.basename(f)),
            orElse: () => throw StateError('$what not found in ${pack.id}'));
    bool onnx(String n, String prefix) =>
        n.startsWith(prefix) && n.endsWith('.onnx');

    Future<String> espeak(String packRoot) async {
      final own = Directory(p.join(packRoot, 'espeak-ng-data'));
      if (await own.exists()) return own.path;
      return _sharedEspeak.path;
    }

    final paths = <String, String>{};
    final tuning = <String, num>{};
    switch (pack.model) {
      case VoiceModel.kokoro:
        final model = find((n) => onnx(n, 'model'), 'model .onnx');
        final packRoot = p.dirname(model);
        final lexicon = p.join(packRoot, 'lexicon-us-en.txt');
        if (!File(lexicon).existsSync()) throw StateError('$lexicon not found');
        paths.addAll({
          'model': model,
          'voices': find((n) => n == 'voices.bin', 'voices.bin'),
          'tokens': find((n) => n == 'tokens.txt', 'tokens.txt'),
          'dataDir': await espeak(packRoot),
          'lexicon': lexicon,
        });
      case VoiceModel.kitten:
        final model = find((n) => onnx(n, 'model'), 'model .onnx');
        paths.addAll({
          'model': model,
          'voices': find((n) => n == 'voices.bin', 'voices.bin'),
          'tokens': find((n) => n == 'tokens.txt', 'tokens.txt'),
          'dataDir': await espeak(p.dirname(model)),
        });
      case VoiceModel.piper:
        final model = find((n) => n.endsWith('.onnx'), 'voice .onnx');
        paths.addAll({
          'model': model,
          'tokens': find((n) => n == 'tokens.txt', 'tokens.txt'),
          'dataDir': await espeak(p.dirname(model)),
        });
        tuning.addAll({
          'noiseScale': voice.noiseScale,
          'noiseScaleW': voice.noiseScaleW,
        });
      case VoiceModel.supertonic:
        paths.addAll({
          'durationPredictor': find((n) => onnx(n, 'duration_predictor'), 'duration predictor'),
          'textEncoder': find((n) => onnx(n, 'text_encoder'), 'text encoder'),
          'vectorEstimator': find((n) => onnx(n, 'vector_estimator'), 'vector estimator'),
          'vocoder': find((n) => onnx(n, 'vocoder'), 'vocoder'),
          'ttsJson': find((n) => n == 'tts.json', 'tts.json'),
          'unicodeIndexer': find((n) => n.startsWith('unicode_indexer'), 'unicode indexer'),
          'voiceStyle': find((n) => n == 'voice.bin', 'voice.bin'),
        });
        tuning['steps'] = voice.steps;
      case VoiceModel.pocket:
        paths.addAll({
          'lmFlow': find((n) => onnx(n, 'lm_flow'), 'lm_flow .onnx'),
          'lmMain': find((n) => onnx(n, 'lm_main'), 'lm_main .onnx'),
          'encoder': find((n) => onnx(n, 'encoder'), 'encoder .onnx'),
          'decoder': find((n) => onnx(n, 'decoder'), 'decoder .onnx'),
          'textConditioner':
              find((n) => onnx(n, 'text_conditioner'), 'text conditioner'),
          'vocabJson': find((n) => n == 'vocab.json', 'vocab.json'),
          'tokenScoresJson':
              find((n) => n == 'token_scores.json', 'token_scores.json'),
        });
        // Pocket speaks in the voice of a short reference clip. A clip the
        // voice names is looked up inside the pack (curated voices ship
        // as plain files in the repo); none = the model's own default.
        final ref = voice.referenceFile;
        final own = voice.referencePath;
        if (own != null) {
          if (!await File(own).exists()) {
            throw StateError('The voice sample for ${voice.name} is missing. '
                'Delete this voice and create it again.');
          }
          paths['reference'] = own;
        } else if (ref != null) {
          paths['reference'] = find((n) => n == ref, 'reference clip $ref');
        }
    }
    return VoiceFiles(pack.model, paths, voice.speakerId, tuning,
        lang: voice.lang);
  }

  /// Downloads into [target], resuming from whatever is already there.
  /// [onBytes] gets the total bytes in [target] so far. Throws
  /// [TimeoutException] when the server cannot be reached or stalls, and
  /// [StateError] when the body is cut short (the partial file is kept so
  /// the next attempt resumes). Throws [InstallCancelledError] promptly
  /// when [cancel] fires.
  Future<void> _download(Uri url, File target, void Function(int bytes) onBytes,
      {InstallCancel? cancel}) async {
    final have = await target.exists() ? await target.length() : 0;
    final client = http.Client();
    try {
      final request = http.Request('GET', url);
      if (have > 0) request.headers['Range'] = 'bytes=$have-';
      final response = await client.send(request).timeout(
        const Duration(seconds: 15),
        onTimeout: () => throw TimeoutException(
            'Could not reach the download server.', const Duration(seconds: 15)),
      );

      // 416: we asked for bytes past the end, so the file is already whole.
      if (response.statusCode == 416 && have > 0) {
        await response.stream.drain<void>();
        onBytes(have);
        return;
      }
      final resuming = response.statusCode == 206;
      if (response.statusCode != 200 && !resuming) {
        throw HttpException('HTTP ${response.statusCode}', uri: url);
      }
      var received = resuming ? have : 0;
      final sink = target.openWrite(
          mode: resuming ? FileMode.append : FileMode.write);
      try {
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 60),
          onTimeout: (EventSink<List<int>> sink) {
            sink.addError(TimeoutException(
                'The download stalled — try again to resume.',
                const Duration(seconds: 60)));
            sink.close();
          },
        )) {
          if (cancel?.isCancelled == true) {
            throw const InstallCancelledError();
          }
          sink.add(chunk);
          received += chunk.length;
          onBytes(received);
        }
      } on http.ClientException catch (e) {
        // A cut connection reads as a transport error: say so plainly and
        // keep the partial file so the next attempt resumes.
        throw StateError(
            'Voice download was cut off (${e.message}). Try again to resume.');
      } finally {
        await sink.close();
      }
      // A body cut short (CDN dropped the connection) must never pass as
      // complete: keep the partial file and fail loudly so the next
      // attempt resumes instead of installing a truncated model.
      final total = response.contentLength;
      final expected = (resuming ? have : 0) + (total ?? 0);
      if (total != null && total >= 0 && received != expected) {
        throw StateError(
            'Voice download was cut off ($received of $expected bytes). '
            'Try again to resume.');
      }
    } finally {
      client.close();
    }
  }
}

/// True when [bytes] (the start of a file) are all printable ASCII or
/// whitespace: an ONNX model starts with binary protobuf, never plain text.
bool looksLikeText(List<int> bytes) =>
    bytes.isNotEmpty &&
    bytes.every((b) => (b >= 0x20 && b < 0x7f) || b == 0x09 || b == 0x0a || b == 0x0d);

/// One `metadata_props` entry (field 14 of ONNX's ModelProto, a
/// key/value message) in protobuf wire format.
List<int> onnxMetadataEntry(String key, String value) {
  List<int> varint(int n) {
    final out = <int>[];
    while (n >= 0x80) {
      out.add((n & 0x7f) | 0x80);
      n >>= 7;
    }
    return [...out, n];
  }

  final k = utf8.encode(key), v = utf8.encode(value);
  final inner = [0x0a, ...varint(k.length), ...k, 0x12, ...varint(v.length), ...v];
  return [0x72, ...varint(inner.length), ...inner];
}

/// Builds the unpack job for [Isolate.run]. Being top-level, the closure it
/// returns captures only these two strings.
Future<void> Function() _extractJob(String archivePath, String outPath) =>
    () => _extractTarBz2(archivePath, outPath);

Future<void> _extractTarBz2(String archivePath, String outPath) async {
  // Decompress to a .tar on disk first, then unpack it, so the whole
  // ~300 MB of model files never has to sit in memory at once.
  final tarPath = '$archivePath.tar';
  final input = InputFileStream(archivePath);
  final output = OutputFileStream(tarPath);
  final ok = BZip2Decoder().decodeStream(input, output);
  await input.close();
  await output.close();
  if (!ok) {
    await File(tarPath).delete();
    throw const FormatException('Voice download is corrupt');
  }

  final tarInput = InputFileStream(tarPath);
  final tar = TarDecoder().decodeStream(tarInput);
  await extractArchiveToDisk(tar, outPath);
  await tarInput.close();
  await File(tarPath).delete();
}
