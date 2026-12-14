/// Runs the voice model on a background isolate. Synthesis takes hundreds of
/// milliseconds per sentence; doing it on the UI isolate would freeze the app.
library;

import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

import '../audio/wav.dart';
import '../text/telugu.dart';
import 'clone_guard.dart';
import 'voice_pack.dart';

class SynthResult {
  final Float32List samples;
  final int sampleRate;

  /// Wall-clock time the model spent producing this audio.
  final Duration elapsed;

  const SynthResult(this.samples, this.sampleRate, this.elapsed);

  double get audioSeconds => samples.length / sampleRate;
}

/// What the reader needs from a voice; lets tests swap in a fake.
abstract interface class SpeechSynth {
  int get sampleRate;
  Future<SynthResult> synthesize(String text, {double speed});
}

/// The voice model failed to load or took too long (user-readable).
class VoiceLoadError implements Exception {
  final String message;

  const VoiceLoadError(this.message);

  @override
  String toString() => message;
}

/// The voice isolate died after starting: every waiting synthesis fails
/// loudly instead of hanging the producer forever.
class TtsCrashedError implements Exception {
  final String message;

  const TtsCrashedError(this.message);

  @override
  String toString() => message;
}

class TtsEngine implements SpeechSynth {
  final Isolate _isolate;
  final SendPort _toWorker;
  final ReceivePort _fromWorker;
  final ReceivePort _exits;
  @override
  final int sampleRate;
  final int speakerId;

  /// The language the voice speaks ('en', 'te'…).
  final String lang;

  final _pending = <int, Completer<SynthResult>>{};
  var _nextId = 0;
  var _disposed = false;

  TtsEngine._(this._isolate, this._toWorker, this._fromWorker, this._exits,
      this.sampleRate, this.speakerId, this.lang);

  static Future<TtsEngine> start(VoiceFiles files,
      {int numThreads = 4,
      Duration startTimeout = const Duration(seconds: 60)}) async {
    final fromWorker = ReceivePort();
    final exits = ReceivePort();
    final isolate = await Isolate.spawn(
      _workerMain,
      fromWorker.sendPort,
      onExit: exits.sendPort,
    );
    void abandon() {
      isolate.kill(priority: Isolate.immediate);
      fromWorker.close();
      exits.close();
    }

    final events = StreamIterator(fromWorker);
    Future<bool> next() => events.moveNext().timeout(
          startTimeout,
          onTimeout: () => throw const VoiceLoadError(
              'The voice took too long to load. The model files may be '
              'corrupt — try deleting and re-downloading the voice.'),
        );
    if (!await next()) {
      abandon();
      throw const VoiceLoadError(
          'The voice failed to start. Try deleting and re-downloading it.');
    }
    final toWorker = events.current as SendPort;
    toWorker.send({
      'type': 'init',
      'files': files.toMessage(),
      'numThreads': numThreads,
    });

    if (!await next()) {
      abandon();
      throw const VoiceLoadError(
          'The voice failed to start. Try deleting and re-downloading it.');
    }
    final ready = events.current as Map;
    if (ready['type'] == 'error') {
      abandon();
      throw StateError('Voice failed to load: ${ready['message']}');
    }

    final engine = TtsEngine._(isolate, toWorker, fromWorker, exits,
        ready['sampleRate'] as int, files.speakerId, files.lang);
    // Worker death watch: a crash after startup used to hang every
    // waiting synthesis forever. Fail them loudly instead so the reader
    // reports the error and can start a fresh engine.
    exits.listen((_) {
      engine._failAll(const TtsCrashedError(
          'The voice stopped unexpectedly. Reading will pick up again '
          'once its engine is restarted.'));
    });
    // Hand the rest of the stream to the engine's dispatcher.
    () async {
      while (await events.moveNext()) {
        engine._onMessage(events.current as Map);
      }
    }();
    return engine;
  }

  /// Requests are queued on the worker and answered in order.
  @override
  Future<SynthResult> synthesize(String text, {double speed = 1.0}) {
    if (_disposed) {
      // A reply can never come back: fail fast instead of hanging.
      throw StateError('TTS engine disposed');
    }
    if (!canSpeak(lang, text)) {
      // Never hand the model text it has no pronunciation data for: for
      // Telugu that takes the whole app down. A short silence stands in; the
      // reader tells the user to pick a matching voice.
      return Future.value(SynthResult(
          silence(const Duration(milliseconds: 600), sampleRate),
          sampleRate,
          Duration.zero));
    }
    final id = _nextId++;
    final completer = Completer<SynthResult>();
    _pending[id] = completer;
    _toWorker.send({
      'type': 'generate',
      'id': id,
      'text': text,
      'sid': speakerId,
      'speed': speed,
    });
    return completer.future;
  }

  void dispose() {
    if (_disposed) return; // double-dispose (e.g. close racing a switch)
    _disposed = true;
    try {
      _toWorker.send({'type': 'dispose'});
    } catch (_) {
      // The worker is already gone; the kill below still runs.
    }
    _failAll(StateError('TTS engine disposed'));
    _fromWorker.close();
    _exits.close();
    _isolate.kill();
  }

  /// Fails everything still waiting (worker death, dispose). Never throws,
  /// even if a reply already completed one of them.
  void _failAll(Object error) {
    if (_pending.isEmpty) return;
    for (final c in _pending.values) {
      try {
        c.completeError(error);
      } catch (_) {
        // A racing reply already completed it.
      }
    }
    _pending.clear();
  }

  void _onMessage(Map msg) {
    final completer = _pending.remove(msg['id']);
    if (completer == null) return;
    if (msg['type'] == 'error') {
      completer.completeError(StateError(msg['message'] as String));
      return;
    }
    final samples =
        (msg['samples'] as TransferableTypedData).materialize().asFloat32List();
    completer.complete(SynthResult(samples, msg['sampleRate'] as int,
        Duration(microseconds: msg['elapsedUs'] as int)));
  }
}

/// Whether a voice for [lang] can safely speak [text]. Telugu letters need
/// the Telugu pronunciation dictionary, which only Telugu voices install;
/// given to any other voice, the speech engine crashes outright.
bool canSpeak(String lang, String text) => lang == 'te' || !hasTelugu(text);

void _workerMain(SendPort toMain) {
  final inbox = ReceivePort();
  toMain.send(inbox.sendPort);
  sherpa_onnx.OfflineTts? tts;
  var model = VoiceModel.kokoro;
  var tuning = <String, num>{};
  Float32List? reference;
  var referenceRate = 0;

  inbox.listen((raw) {
    final msg = raw as Map;
    switch (msg['type']) {
      case 'init':
        try {
          // sherpa-onnx must be initialised in every isolate that calls it.
          sherpa_onnx.initBindings();
          final files = msg['files'] as Map;
          model = VoiceModel.values.byName(files['model'] as String);
          tuning = (files['tuning'] as Map).cast<String, num>();
          final paths = (files['paths'] as Map).cast<String, String>();
          final refPath = paths['reference'];
          if (refPath != null) {
            final wave = sherpa_onnx.readWave(refPath);
            reference = wave.samples;
            referenceRate = wave.sampleRate;
          }
          tts = sherpa_onnx.OfflineTts(_config(model,
              (files['paths'] as Map).cast<String, String>(), tuning,
              msg['numThreads'] as int));
          toMain.send({'type': 'ready', 'sampleRate': tts!.sampleRate});
        } catch (e) {
          toMain.send({'type': 'error', 'message': '$e'});
        }
      case 'generate':
        final id = msg['id'];
        try {
          final watch = Stopwatch()..start();
          // Cloned voices need a closed sentence or they can run on for
          // half a minute (see clone_guard.dart).
          final cloned = model == VoiceModel.pocket;
          final spoken =
              cloned ? closeSentence(msg['text'] as String) : msg['text'] as String;
          sherpa_onnx.GeneratedAudio generate() => tts!.generateWithConfig(
                text: spoken,
                config: sherpa_onnx.OfflineTtsGenerationConfig(
                  sid: msg['sid'] as int,
                  speed: msg['speed'] as double,
                  numSteps: (tuning['steps'] ?? 5).toInt(),
                  referenceAudio: reference,
                  referenceSampleRate: referenceRate,
                  extra: switch (model) {
                    VoiceModel.supertonic => const {'lang': 'en'},
                    // Bounds a runaway to a few seconds of work.
                    VoiceModel.pocket => {'max_frames': frameCap(spoken)},
                    _ => const {},
                  },
                ),
              );
          var audio = generate();
          if (cloned) {
            // A line that ran away or came back silent is generated again
            // (the model samples, so the next try differs).
            for (var attempt = 1;
                attempt < cloneAttempts &&
                    judgeCloneOutput(audio.samples, audio.sampleRate, spoken) !=
                        CloneVerdict.ok;
                attempt++) {
              audio = generate();
            }
          }
          watch.stop();
          final out = cloned
              ? capRunaway(Float32List.fromList(audio.samples),
                  audio.sampleRate, spoken)
              : Float32List.fromList(audio.samples);
          toMain.send({
            'type': 'audio',
            'id': id,
            'samples': TransferableTypedData.fromList([out]),
            'sampleRate': audio.sampleRate,
            'elapsedUs': watch.elapsedMicroseconds,
          });
        } catch (e) {
          toMain.send({'type': 'error', 'id': id, 'message': '$e'});
        }
      case 'dispose':
        tts?.free();
        tts = null;
        inbox.close();
    }
  });
}

sherpa_onnx.OfflineTtsConfig _config(VoiceModel model, Map<String, String> f,
    Map<String, num> tuning, int numThreads) {
  String at(String key) => f[key] ?? '';
  final modelConfig = switch (model) {
    VoiceModel.kokoro => sherpa_onnx.OfflineTtsModelConfig(
        kokoro: sherpa_onnx.OfflineTtsKokoroModelConfig(
          model: at('model'),
          voices: at('voices'),
          tokens: at('tokens'),
          dataDir: at('dataDir'),
          lexicon: at('lexicon'),
        ),
        numThreads: numThreads,
        debug: false,
      ),
    VoiceModel.kitten => sherpa_onnx.OfflineTtsModelConfig(
        kitten: sherpa_onnx.OfflineTtsKittenModelConfig(
          model: at('model'),
          voices: at('voices'),
          tokens: at('tokens'),
          dataDir: at('dataDir'),
        ),
        numThreads: numThreads,
        debug: false,
      ),
    VoiceModel.piper => sherpa_onnx.OfflineTtsModelConfig(
        vits: sherpa_onnx.OfflineTtsVitsModelConfig(
          model: at('model'),
          tokens: at('tokens'),
          dataDir: at('dataDir'),
          noiseScale: (tuning['noiseScale'] ?? 0.667).toDouble(),
          noiseScaleW: (tuning['noiseScaleW'] ?? 0.8).toDouble(),
        ),
        numThreads: numThreads,
        debug: false,
      ),
    VoiceModel.supertonic => sherpa_onnx.OfflineTtsModelConfig(
        supertonic: sherpa_onnx.OfflineTtsSupertonicModelConfig(
          durationPredictor: at('durationPredictor'),
          textEncoder: at('textEncoder'),
          vectorEstimator: at('vectorEstimator'),
          vocoder: at('vocoder'),
          ttsJson: at('ttsJson'),
          unicodeIndexer: at('unicodeIndexer'),
          voiceStyle: at('voiceStyle'),
        ),
        numThreads: numThreads,
        debug: false,
      ),
    VoiceModel.pocket => sherpa_onnx.OfflineTtsModelConfig(
        pocket: sherpa_onnx.OfflineTtsPocketModelConfig(
          lmFlow: at('lmFlow'),
          lmMain: at('lmMain'),
          encoder: at('encoder'),
          decoder: at('decoder'),
          textConditioner: at('textConditioner'),
          vocabJson: at('vocabJson'),
          tokenScoresJson: at('tokenScoresJson'),
        ),
        numThreads: numThreads,
        debug: false,
      ),
  };
  // We already hand the model one sentence at a time.
  return sherpa_onnx.OfflineTtsConfig(model: modelConfig, maxNumSenetences: 1);
}
