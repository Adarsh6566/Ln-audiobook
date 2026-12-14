/// The app's narrator: which voice is selected, which voices are installed,
/// installing them, and one running engine for the selected voice (models
/// are large in memory; two at once would be wasteful).
library;

import 'package:flutter/foundation.dart';

import '../tts/tts_engine.dart';
import '../tts/voice_catalog.dart' show pocketPack;
import '../tts/voice_pack.dart';
import 'settings.dart';

class VoiceService extends ChangeNotifier {
  final VoiceStore store;
  final Settings settings;

  final _installed = <String>{};

  /// Install progress keyed by pack id (0..1), while installing.
  final installing = <String, double>{};

  /// One live cancellation token per in-flight install.
  final _cancels = <String, InstallCancel>{};
  InstallStage? stage;
  String? error;

  /// Pack whose download last failed (not cancelled), so its row can offer
  /// Retry. Cleared when that pack installs, is removed, or a new install
  /// of it starts.
  String? failedPackId;

  TtsEngine? _engine;
  String? _engineVoiceId;
  int _engineThreads = 0;
  Future<TtsEngine>? _starting;

  /// How long the last engine start took (shown in the Voice Lab).
  Duration? lastLoadTime;

  VoiceService(this.store, this.settings);

  /// The narrator chosen for the open book alone, or null to use the
  /// app-wide one (see [useBookVoice]).
  Voice? _bookVoice;

  Voice get voice => _bookVoice ?? settings.voice;

  /// Speaks with [v] without changing the app-wide voice. Audio on disk is
  /// kept: each chapter folder is stamped with the voice that made it.
  void useBookVoice(Voice? v) {
    if (_bookVoice?.id == v?.id) return;
    _bookVoice = v;
    error = null;
    if (_engineVoiceId != voice.id) _stopEngine();
    notifyListeners();
  }
  int get threads => settings.threads;
  bool get installed => isInstalled(voice);
  bool isInstalled(Voice v) => _installed.contains(v.pack.id);

  /// Progress of the selected voice's install, for simple progress bars.
  double get fraction => installing[voice.pack.id] ?? 0;

  /// Disk used by an installed voice's download (0 when not installed).
  Future<int> bytesOn(Voice v) => store.installedBytes(v.pack);

  /// Every distinct download the app knows of: the voices' packs, plus the
  /// cloning model (which has no voice of its own until one is made).
  List<VoicePack> get _packs => {
        for (final v in settings.allVoices) v.pack.id: v.pack,
        pocketPack.id: pocketPack,
      }.values.toList();

  /// Disk used by every installed voice download (each pack counted once,
  /// so Sam and Ava do not count twice) plus the shared pronunciation data.
  Future<int> downloadsBytes() async {
    var total = await store.sharedEspeakBytes();
    for (final pack in _packs) {
      if (_installed.contains(pack.id)) total += await store.installedBytes(pack);
    }
    return total;
  }

  /// How many distinct downloads are installed.
  int get installedPackCount =>
      _packs.where((p) => _installed.contains(p.id)).length;

  Future<void> init() async {
    for (final pack in _packs) {
      if (await store.isInstalled(pack)) _installed.add(pack.id);
    }
    notifyListeners();
  }

  /// The cloning model (Pocket TTS), shared by every cloned voice.
  bool get cloneModelInstalled => _installed.contains(pocketPack.id);

  /// Stands in for the model's own download: it has no voice until one is
  /// cloned, but the installer works on a voice's pack.
  static const _cloneModel = Voice(
      id: 'pocket-model',
      name: 'Voice cloning model',
      description: '',
      pack: pocketPack,
      phoneChecked: false);

  Future<void> installCloneModel() => install(_cloneModel);

  Future<void> removeCloneModel() => remove(_cloneModel);

  /// Speaks [text] once with [v] on a throwaway engine, for the "try this
  /// voice" button. The running engine is stopped first (one model in
  /// memory at a time) and restarts on demand afterwards.
  Future<SynthResult> synthesizePreview(Voice v, String text) async {
    if (!isInstalled(v)) {
      throw StateError('Download the voice cloning model first.');
    }
    _stopEngine();
    final e = await TtsEngine.start(await store.locate(v), numThreads: threads);
    try {
      return await e.synthesize(text);
    } finally {
      e.dispose();
    }
  }

  /// Installs the selected voice (or [v]). Concurrent calls for the same
  /// pack share the one install; cancelling or removing mid-install
  /// leaves no error behind and no half-claimed "installed" state.
  Future<void> install([Voice? v]) async {
    final target = v ?? voice;
    final pack = target.pack;
    if (installing.containsKey(pack.id)) return;
    final cancel = InstallCancel();
    _cancels[pack.id] = cancel;
    error = null;
    if (failedPackId == pack.id) failedPackId = null;
    installing[pack.id] = 0;
    stage = InstallStage.downloading;
    notifyListeners();
    try {
      await store.install(pack, (s, f) {
        stage = s;
        installing[pack.id] = f;
        notifyListeners();
      }, cancel: cancel);
      // A remove() landed while installing: the files are gone, so do
      // not claim the install succeeded.
      if (cancel.isCancelled) return;
      _installed.add(pack.id);
    } on InstallCancelledError {
      // Deliberate: a cancelled install is not a failure.
    } catch (e) {
      // A remove() during install deletes the directory out from under
      // the worker: stay silent rather than reporting a failure the
      // user asked for by removing.
      if (!identical(_cancels[pack.id], cancel)) return;
      error = 'Voice download failed: $e';
      failedPackId = pack.id;
    } finally {
      if (identical(_cancels[pack.id], cancel)) {
        _cancels.remove(pack.id);
        installing.remove(pack.id);
        stage = installing.isEmpty ? null : stage;
        notifyListeners();
      }
      cancel.complete();
    }
  }

  /// Asks an in-flight install of [pack] to stop at the next chunk.
  /// The `.part` file is kept so installing again resumes.
  void cancelInstall(VoicePack pack) {
    _cancels[pack.id]?.cancel();
  }

  Future<void> remove(Voice v) async {
    if (_engineVoiceId == v.id || voice.pack.id == v.pack.id) _stopEngine();
    // Stop a concurrent install of the same pack first: otherwise it
    // would recreate the marker after this delete and look installed.
    // Waiting for the abort also closes the install's open files first,
    // which Windows needs before the directory can go.
    final cancel = _cancels.remove(v.pack.id);
    cancel?.cancel();
    installing.remove(v.pack.id);
    error = null;
    if (failedPackId == v.pack.id) failedPackId = null;
    if (cancel != null) {
      await cancel.done.timeout(const Duration(seconds: 5), onTimeout: () {});
    }
    await store.remove(v.pack);
    _installed.remove(v.pack.id);
    // Drop the shared pronunciation data when no installed voice needs
    // it any more, so removed voices do not leave 100+ MB behind.
    final stillNeeded = settings.allVoices
        .any((o) => o.pack.needsEspeak && _installed.contains(o.pack.id));
    if (!stillNeeded) await store.pruneSharedEspeak();
    notifyListeners();
  }

  /// Switches narrator. Takes effect on the next [engine] call.
  Future<void> select(Voice v) async {
    await settings.update(voiceId: v.id);
    error = null; // an old failure should not linger under a new voice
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
