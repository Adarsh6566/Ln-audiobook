/// Voices grouped by the engine (model family) that speaks them, for the
/// voice list. Pure data: no Flutter, no IO, so it is unit-testable.
///
/// Only one engine's model is ever loaded (VoiceService keeps a single
/// TtsEngine); this file just decides how voices are labelled and ordered.
library;

import 'voice_pack.dart';

enum VoiceEngine { piper, kitten, kokoro, supertonic, pocket }

/// Pocket TTS has no voices of its own: it speaks in the voice of a
/// reference clip. So the group lists only the voices the user cloned from
/// their own recordings (voice cloning, docs/voice-cloning.md) and is empty,
/// and so left out of the list, until they make one. The group's presence
/// does not depend on this flag being true for a particular user.
const pocketVoicesEnabled = true;

extension VoiceEngineInfo on VoiceEngine {
  String get label => switch (this) {
        VoiceEngine.piper => 'Piper',
        VoiceEngine.kitten => 'Kitten',
        VoiceEngine.kokoro => 'Kokoro',
        VoiceEngine.supertonic => 'Supertonic',
        VoiceEngine.pocket => 'Pocket',
      };

  String get blurb => switch (this) {
        VoiceEngine.piper => 'Small, steady and fast. Best for long listening.',
        VoiceEngine.kitten => 'Tiny and very fast. Newer; lighter on '
            'expression.',
        VoiceEngine.kokoro => 'More expressive. Larger, slower to start.',
        VoiceEngine.supertonic => 'Natural sounding and fast. One download, '
            'two voices.',
        VoiceEngine.pocket => 'Your own cloned voices, made on this device from '
            'a recording. English only.',
      };

  /// Whether the engine appears in the voice list.
  bool get shown => this != VoiceEngine.pocket || pocketVoicesEnabled;
}

VoiceEngine engineOf(VoiceModel model) => switch (model) {
      VoiceModel.piper => VoiceEngine.piper,
      VoiceModel.kitten => VoiceEngine.kitten,
      VoiceModel.kokoro => VoiceEngine.kokoro,
      VoiceModel.supertonic => VoiceEngine.supertonic,
      VoiceModel.pocket => VoiceEngine.pocket,
    };

VoiceEngine engineOfVoice(Voice v) => engineOf(v.pack.model);

/// Display names for [Voice.lang] codes.
String languageName(String lang) => switch (lang) {
      'en' => 'English',
      'te' => 'Telugu',
      _ => lang,
    };

/// [voices] grouped by engine in the order Piper, Kitten, Kokoro,
/// Supertonic (Pocket only when enabled). Empty engines are left out and
/// the order inside a group is the order given. Hidden engines' voices are
/// dropped, except [keep] (the active voice must never vanish from view).
List<(VoiceEngine, List<Voice>)> groupByEngine(List<Voice> voices,
    {String? keep}) {
  return [
    for (final e in VoiceEngine.values)
      if (e.shown || voices.any((v) => v.id == keep && engineOfVoice(v) == e))
        (
          e,
          [
            for (final v in voices)
              if (engineOfVoice(v) == e && (e.shown || v.id == keep)) v,
          ]
        ),
  ].where((g) => g.$2.isNotEmpty).toList();
}
