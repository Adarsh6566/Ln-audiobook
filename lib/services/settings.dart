/// User preferences: a small JSON file. AI provider keys are not in it; they
/// live in secure storage (see ai/key_store.dart). Only the non-secret AI
/// choices (active provider, models, per-feature overrides) are saved here.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;

import '../ai/ai_config.dart';
import '../ai/key_store.dart';
import '../ai/registry.dart';
import '../tts/custom_voice.dart';
import '../tts/voice_catalog.dart';
import '../tts/voice_pack.dart';

/// Accepts a persisted id only if it is still a known option.
String _known(String? value, List<String> known, String fallback) =>
    (value != null && known.contains(value)) ? value : fallback;

class Settings extends ChangeNotifier {
  final File _file;

  /// Provider keys (secure storage). Never serialised to settings.json.
  final AiKeyStore aiKeys;

  /// Which provider/model serves AI features. Defaults to Claude, which is
  /// what installs from before multi-provider support keep using.
  AiConfig ai = const AiConfig();

  int threads;
  double speed = 1.0;
  bool continuousByDefault = true;
  String voiceId = defaultVoiceId;

  /// Look and feel (see ui/theme.dart). Unknown ids fall back to defaults
  /// in the theme builders, so old installs migrate silently.
  String appearance = 'dark';
  String accent = 'violet';
  String appFont = 'default';
  bool dynamicColor = false;
  String readerFont = 'literata';
  String readerBackground = 'night';

  /// Titles drawn on cover art and tiles. Switched off hides both (used
  /// with custom first-page covers that carry their own titles).
  bool coverTitles = true;

  /// Whether the first-run onboarding has been finished or skipped.
  bool onboarded = false;

  /// Shelf sort order: 'recent', 'title' or 'progress'.
  String shelfSort = 'recent';

  /// Reader text tuning (see the reader text-settings sheet).
  double lineSpacing = 1.0;
  bool wideMargins = false;
  double highlightStrength = 1.0;

  /// Reader margins and reading width: 0 narrow, 1 normal, 2 wide, 3 extra
  /// wide. Older files only had [wideMargins]; see [load].
  int readerMargin = 1;

  /// Paragraph gap as a multiple of the default (0.5 to 2.0).
  double paragraphSpacing = 1.0;

  /// 'start' (ragged right) or 'justify'. Display only.
  String textAlign = 'start';

  /// Whether the one-time sentence-skip hint has been shown and handled.
  bool seenSentenceHint = false;

  /// Size of the chapter text on the reading screen.
  double textSize = 18;

  /// Keep reading when the app is left or the screen turns off. When off,
  /// playback pauses as the app goes to the background (Android and Windows).
  /// On by default: it is how the app has always behaved.
  bool backgroundPlayback = true;

  /// The user closed the "keep reading with the screen off" card without
  /// choosing. It stays gone; Settings → Background playback still offers it.
  bool backgroundPromptDismissed = false;

  /// Voices added from Hugging Face links.
  final List<Voice> customVoices = [];

  /// Voices cloned from the user's own recordings. Not saved in
  /// settings.json: they are rebuilt from voice_clones/ at start-up.
  final List<Voice> cloneVoices = [];

  Settings._(this._file, this.aiKeys, {required this.threads});

  static Future<Settings> load(Directory dir,
      {FlutterSecureStorage secure = const FlutterSecureStorage(),
      AiKeyStore? aiKeys}) async {
    final file = File(p.join(dir.path, 'settings.json'));
    final providers = builtInProviders();
    final s = Settings._(
        file, aiKeys ?? AiKeyStore(SecureKeyBackend(secure), providers),
        threads: Platform.numberOfProcessors >= 8 ? 4 : 2);
    if (await file.exists()) {
      try {
        final json = jsonDecode(await file.readAsString()) as Map;
        s.threads =
            (json['threads'] as int? ?? s.threads).clamp(1, 16).toInt();
        s.speed = (json['speed'] as num?)?.toDouble() ?? s.speed;
        s.continuousByDefault =
            json['continuousByDefault'] as bool? ?? s.continuousByDefault;
        s.voiceId = json['voiceId'] as String? ?? s.voiceId;
        s.appearance = _known(
            json['appearance'] as String?, const ['system', 'dark', 'light', 'amoled'], s.appearance);
        s.accent = _known(json['accent'] as String?,
            const ['violet', 'ember', 'moss', 'ocean', 'teal', 'rose', 'gold'],
            s.accent);
        s.appFont = _known(json['appFont'] as String?,
            const ['default', 'clean', 'book', 'readable'], s.appFont);
        s.dynamicColor = json['dynamicColor'] as bool? ?? s.dynamicColor;
        s.coverTitles = json['coverTitles'] as bool? ?? s.coverTitles;
        s.onboarded = json['onboarded'] as bool? ?? s.onboarded;
        s.seenSentenceHint =
            json['seenSentenceHint'] as bool? ?? s.seenSentenceHint;
        final savedSort = json['shelfSort'] as String?;
        if (savedSort == 'recent' ||
            savedSort == 'title' ||
            savedSort == 'progress') {
          s.shelfSort = savedSort!;
        }
        s.lineSpacing =
            ((json['lineSpacing'] as num?)?.toDouble() ?? s.lineSpacing)
                .clamp(0.8, 1.4);
        s.wideMargins = json['wideMargins'] as bool? ?? s.wideMargins;
        s.readerMargin = ((json['readerMargin'] as num?)?.toInt() ??
                (s.wideMargins ? 2 : 1))
            .clamp(0, 3);
        s.paragraphSpacing =
            ((json['paragraphSpacing'] as num?)?.toDouble() ??
                    s.paragraphSpacing)
                .clamp(0.5, 2.0);
        s.textAlign = _known(
            json['textAlign'] as String?, const ['start', 'justify'], s.textAlign);
        s.highlightStrength =
            ((json['highlightStrength'] as num?)?.toDouble() ??
                    s.highlightStrength)
                .clamp(0.5, 1.5);
        final savedFont = json['readerFont'] as String?;
        if (savedFont != null && savedFont.isNotEmpty) {
          s.readerFont = savedFont;
        }
        final savedBg = json['readerBackground'] as String?;
        if (savedBg != null && savedBg.isNotEmpty) {
          s.readerBackground = savedBg;
        }
        s.backgroundPlayback =
            json['backgroundPlayback'] as bool? ?? s.backgroundPlayback;
        s.backgroundPromptDismissed = json['backgroundPromptDismissed']
                as bool? ??
            s.backgroundPromptDismissed;
        s.textSize =
            ((json['textSize'] as num?)?.toDouble() ?? s.textSize)
                .clamp(14, 30)
                .toDouble();
        s.ai = AiConfig.fromJson(json['ai'],
            knownProviders: {for (final p in providers) p.id});
        for (final v in (json['customVoices'] as List? ?? const [])) {
          s.customVoices.add(voiceFromJson(v as Map));
        }
      } on FormatException {
        // Defaults are fine.
      } on TypeError {
        // Wrong types (corrupt or newer file): defaults are fine too.
        // A bad custom-voices entry is dropped along with the rest rather
        // than blocking startup.
      }
    }
    // Keystore hiccups (e.g. after a backup restore) shouldn't stop the app;
    // a provider's key then just has to be entered again.
    await s.aiKeys.load();
    return s;
  }

  List<Voice> get allVoices => [...voiceCatalog, ...customVoices, ...cloneVoices];

  Voice get voice => voiceById(voiceId, extra: [...customVoices, ...cloneVoices]);

  Future<void> setAiConfig(AiConfig config) async {
    ai = config;
    await _save();
  }

  Future<void> update({
    int? threads,
    double? speed,
    bool? continuousByDefault,
    String? voiceId,
    double? textSize,
    String? appearance,
    String? accent,
    String? appFont,
    bool? dynamicColor,
    String? readerFont,
    String? readerBackground,
    bool? coverTitles,
    bool? onboarded,
    bool? seenSentenceHint,
    String? shelfSort,
    double? lineSpacing,
    bool? wideMargins,
    double? highlightStrength,
    int? readerMargin,
    double? paragraphSpacing,
    String? textAlign,
    bool? backgroundPlayback,
    bool? backgroundPromptDismissed,
  }) async {
    this.textSize = (textSize ?? this.textSize).clamp(14, 30).toDouble();
    this.threads = (threads ?? this.threads).clamp(1, 16).toInt();
    this.speed = speed ?? this.speed;
    this.continuousByDefault = continuousByDefault ?? this.continuousByDefault;
    this.voiceId = voiceId ?? this.voiceId;
    this.appearance = (appearance == null || appearance.isEmpty)
        ? this.appearance
        : appearance;
    this.accent =
        (accent == null || accent.isEmpty) ? this.accent : accent;
    this.appFont =
        (appFont == null || appFont.isEmpty) ? this.appFont : appFont;
    this.dynamicColor = dynamicColor ?? this.dynamicColor;
    this.readerFont = (readerFont == null || readerFont.isEmpty)
        ? this.readerFont
        : readerFont;
    this.readerBackground =
        (readerBackground == null || readerBackground.isEmpty)
            ? this.readerBackground
            : readerBackground;
    this.coverTitles = coverTitles ?? this.coverTitles;
    this.onboarded = onboarded ?? this.onboarded;
    this.seenSentenceHint = seenSentenceHint ?? this.seenSentenceHint;
    this.shelfSort = (shelfSort == null || shelfSort.isEmpty)
        ? this.shelfSort
        : shelfSort;
    this.lineSpacing = (lineSpacing ?? this.lineSpacing).clamp(0.8, 1.4);
    this.wideMargins = wideMargins ?? this.wideMargins;
    if (wideMargins != null && readerMargin == null) {
      // The older on/off switch still works: it picks normal or wide.
      this.readerMargin = wideMargins ? 2 : 1;
    }
    this.readerMargin = (readerMargin ?? this.readerMargin).clamp(0, 3);
    if (readerMargin != null) this.wideMargins = this.readerMargin >= 2;
    this.paragraphSpacing =
        (paragraphSpacing ?? this.paragraphSpacing).clamp(0.5, 2.0);
    this.textAlign = _known(textAlign, const ['start', 'justify'], this.textAlign);
    this.backgroundPlayback = backgroundPlayback ?? this.backgroundPlayback;
    this.backgroundPromptDismissed =
        backgroundPromptDismissed ?? this.backgroundPromptDismissed;
    this.highlightStrength =
        (highlightStrength ?? this.highlightStrength).clamp(0.5, 1.5);
    await _save();
  }

  /// Replaces the cloned voices (called by CloneService when profiles
  /// change). They are not persisted here.
  void setCloneVoices(List<Voice> voices) {
    cloneVoices
      ..clear()
      ..addAll(voices);
    notifyListeners();
  }

  Future<void> addCustomVoice(Voice voice) async {
    customVoices
      ..removeWhere((v) => v.id == voice.id)
      ..add(voice);
    await _save();
  }

  Future<void> removeCustomVoice(Voice voice) async {
    customVoices.removeWhere((v) => v.id == voice.id);
    if (voiceId == voice.id) voiceId = defaultVoiceId;
    await _save();
  }

  Future<void> _save() async {
    await _file.parent.create(recursive: true);
    final tmp = File('${_file.path}.tmp');
    await tmp.writeAsString(jsonEncode({
      'threads': threads,
      'speed': speed,
      'continuousByDefault': continuousByDefault,
      'voiceId': voiceId,
      'textSize': textSize,
      'appearance': appearance,
      'accent': accent,
      'appFont': appFont,
      'dynamicColor': dynamicColor,
      'readerFont': readerFont,
      'readerBackground': readerBackground,
      'coverTitles': coverTitles,
      'onboarded': onboarded,
      'seenSentenceHint': seenSentenceHint,
      'shelfSort': shelfSort,
      'lineSpacing': lineSpacing,
      'wideMargins': wideMargins,
      'readerMargin': readerMargin,
      'paragraphSpacing': paragraphSpacing,
      'textAlign': textAlign,
      'highlightStrength': highlightStrength,
      'backgroundPlayback': backgroundPlayback,
      'backgroundPromptDismissed': backgroundPromptDismissed,
      'customVoices': [for (final v in customVoices) voiceToJson(v)],
      'ai': ai.toJson(),
    }));
    await tmp.rename(_file.path); // atomic: never a half-written settings
    notifyListeners();
  }
}
