/// The app's cloned voices: importing a recording, keeping profiles, and
/// feeding them to the voice list. Pure orchestration; the audio work is in
/// audio/voice_sample.dart and the files in tts/clone_profiles.dart.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../audio/audio_decode.dart';
import '../audio/voice_sample.dart';
import '../tts/clone_profiles.dart';
import '../tts/voice_catalog.dart';
import '../tts/voice_pack.dart';
import 'settings.dart';
import 'voice_service.dart';

/// Biggest file read at all (a 5 minute 48 kHz stereo 24-bit WAV is ~85 MB).
const maxImportBytes = 120 * 1024 * 1024;

/// What the app learned about a recording the user picked.
class ClipInspection {
  final SampleReport? report;
  final List<SampleIssue> issues;

  /// The clip as it would be stored; null when [blocked].
  final PreparedSample? prepared;

  /// Set when the file could not be read at all (instead of [report]).
  final String? error;

  const ClipInspection({this.report, this.issues = const [], this.prepared, this.error});

  bool get blocked => error != null || issues.any((i) => i.blocking);

  /// The reasons it cannot be used, for display.
  List<String> get blockers => [
        ?error,
        for (final i in issues)
          if (i.blocking) i.message,
      ];

  List<String> get warnings => [
        for (final i in issues)
          if (!i.blocking) i.message,
      ];
}

/// Pure: decode (WAV or MP3), measure, validate and (if usable) prepare [bytes].
ClipInspection inspectBytes(Uint8List bytes) {
  try {
    final audio = decodeAudio(bytes);
    final report = analyze(audio);
    final issues = validate(report);
    if (issues.any((i) => i.blocking)) {
      return ClipInspection(report: report, issues: issues);
    }
    return ClipInspection(
        report: report, issues: issues, prepared: prepare(audio));
  } on VoiceSampleError catch (e) {
    return ClipInspection(error: e.message);
  }
}

/// [inspectBytes] off the UI isolate (resampling minutes of audio takes
/// seconds). The bytes travel as transferable data and the closure is built
/// in a top-level function so it captures nothing else (AGENTS rule 5).
Future<ClipInspection> inspectBytesAsync(Uint8List bytes) {
  if (bytes.length > maxImportBytes) {
    return Future.value(const ClipInspection(
        error: 'That file is too big. Import a WAV or MP3 of 10 to 30 seconds.'));
  }
  return Isolate.run(_inspectTask(TransferableTypedData.fromList([bytes])));
}

ClipInspection Function() _inspectTask(TransferableTypedData data) =>
    () => inspectBytes(data.materialize().asUint8List());

class CloneService extends ChangeNotifier {
  final CloneProfileStore store;
  final Settings settings;
  final VoiceService voices;

  List<CloneProfile> profiles = const [];

  CloneService(this.store, this.settings, this.voices);

  /// Loads profiles from disk and offers the usable ones as voices.
  Future<void> reload() async {
    profiles = await store.load();
    settings.setCloneVoices([
      for (final p in profiles)
        if (p.usable) store.voiceFor(p),
    ]);
    notifyListeners();
  }

  Voice? voiceOf(CloneProfile p) =>
      p.usable ? store.voiceFor(p) : null;

  Future<CloneProfile> create(String name, PreparedSample clip) async {
    final p = await store.create(name, clip);
    await reload();
    return p;
  }

  Future<void> rename(CloneProfile p, String name) async {
    await store.rename(p.id, name);
    await reload();
  }

  /// Deletes the profile and its sample. If it was the narrator, Alan takes
  /// over. Audio already made with it stays in the cache until cleared (it is
  /// stamped with the voice id and never reused by another voice).
  Future<void> delete(CloneProfile p) async {
    if (settings.voiceId == p.voiceId) {
      await voices.select(voiceById(defaultVoiceId));
    }
    await store.delete(p.id);
    await reload();
  }

  /// Plays-back material for the "hear the sample" button.
  File sampleFile(CloneProfile p) => store.sampleFile(p.id);
}
