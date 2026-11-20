/// The app's narrator: which voice is selected, which voices are installed,
/// installing them, and one running engine for the selected voice (models
/// are large in memory; two at once would be wasteful).
library;

import 'package:flutter/foundation.dart';

import '../tts/tts_engine.dart';
import '../tts/voice_pack.dart';
import 'settings.dart';

class VoiceService extends ChangeNotifier {
  final VoiceStore store;
  final Settings settings;

  final _installed = <String>{};

  /// Pack id → download progress (0..1), while installing.
  final installing = <String, double>{};
  InstallStage? stage;
  String? error;

  TtsEngine? _engine;
  String? _engineVoiceId;
  int _engineThreads = 0;
  Future<TtsEngine>? _starting;

  /// How long the last engine start took (shown in the Voice Lab).
  Duration? lastLoadTime;

  VoiceService(this.store, this.settings);

  Voice get voice => settings.voice;
  int get threads => settings.threads;
  bool get installed => isInstalled(voice);
  bool isInstalled(Voice v) => _installed.contains(v.pack.id);

  /// Progress of the selected voice's install, for simple progress bars.
  double get fraction => installing[voice.pack.id] ?? 0;

  Future<void> init() async {
    for (final v in settings.allVoices) {
      if (await store.isInstalled(v.pack)) _installed.add(v.pack.id);
    }
    notifyListeners();
  }

  /// Installs the selected voice (or [v]).
  Future<void> install([Voice? v]) async {
    final target = v ?? voice;
    final pack = target.pack;
    if (installing.containsKey(pack.id)) return;
    error = null;
    installing[pack.id] = 0;
    stage = InstallStage.downloading;
    notifyListeners();
    try {
      await store.install(pack, (s, f) {
        stage = s;
        installing[pack.id] = f;
        notifyListeners();
      });
      _installed.add(pack.id);
    } catch (e) {
      error = 'Voice download failed: $e';
    } finally {
      installing.remove(pack.id);
      stage = installing.isEmpty ? null : stage;
      notifyListeners();
    }
  }

  Future<void> remove(Voice v) async {
    if (_engineVoiceId == v.id) _stopEngine();
    await store.remove(v.pack);
    _installed.remove(v.pack.id);
    notifyListeners();
  }

  /// Switches narrator. Takes effect on the next [engine] call.
  Future<void> select(Voice v) async {
    await settings.update(voiceId: v.id);
    if (_engineVoiceId != v.id) _stopEngine();
    notifyListeners();
  }

  void setThreads(int threads) {
    if (threads != _engineThreads) _stopEngine();
    notifyListeners();
  }

  /// The running engine for the selected voice, starting it if needed.
  /// Concurrent callers share one start.
  Future<TtsEngine> engine() {
    final ready = _engine;
    if (ready != null &&
        _engineVoiceId == voice.id &&
        _engineThreads == threads) {
      return Future.value(ready);
    }
    return _starting ??= () async {
      try {
        for (var attempt = 0;; attempt++) {
          _stopEngine();
          final v = voice;
          final id = v.id;
          final th = threads;
          if (!isInstalled(v)) {
            throw StateError('The ${v.name} voice is not downloaded yet. '
                'Download it on the home screen or in Settings → Voice.');
          }
          final watch = Stopwatch()..start();
          final e =
              await TtsEngine.start(await store.locate(v), numThreads: th);
          if (!isInstalled(v) || id != voice.id || th != threads) {
            // A select()/remove()/threads change landed mid-start (or the
            // voice was deleted): never install the stale engine, or the
            // wrong voice would speak (issue #9).
            e.dispose();
            if (attempt >= 2) {
              throw StateError(
                  'The voice changed while loading; please try again.');
            }
            continue;
          }
          lastLoadTime = watch.elapsed;
          _engine = e;
          _engineVoiceId = id;
          _engineThreads = th;
          return e;
        }
      } finally {
        _starting = null;
      }
    }();
  }

  /// Loads the voice in the background, and runs one throwaway word through
  /// it (the model's first run is the slowest), so the first real sentence
  /// starts quickly.
  void prewarm() {
    if (!installed) return;
    final warmUp = voice.lang == 'te' ? 'నమస్కారం.' : 'Ready.';
    engine().then((e) => e.synthesize(warmUp)).ignore();
  }

  void _stopEngine() {
    _engine?.dispose();
    _engine = null;
    _engineVoiceId = null;
  }
}
