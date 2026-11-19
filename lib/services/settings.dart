/// User preferences. The Anthropic API key goes in Android's encrypted
/// storage; everything else is a small JSON file.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;

import '../tts/custom_voice.dart';
import '../tts/voice_catalog.dart';
import '../tts/voice_pack.dart';

class Settings extends ChangeNotifier {
  static const _keyName = 'anthropic_api_key';

  final File _file;
  final FlutterSecureStorage _secure;

  String? apiKey;
  int threads;
  double speed = 1.0;
  bool continuousByDefault = true;
  String voiceId = defaultVoiceId;

  /// Look and feel (see ui/theme.dart appThemeOptions). Unknown values from
  /// older installs fall back to the default in themeFor().
  String theme = 'mocha';

  /// Size of the chapter text on the reading screen.
  double textSize = 18;

  /// Voices added from Hugging Face links.
  final List<Voice> customVoices = [];

  Settings._(this._file, this._secure, {required this.threads});

  static Future<Settings> load(Directory dir,
      {FlutterSecureStorage secure = const FlutterSecureStorage()}) async {
    final file = File(p.join(dir.path, 'settings.json'));
    final s = Settings._(file, secure,
        threads: Platform.numberOfProcessors >= 8 ? 4 : 2);
    if (await file.exists()) {
      try {
        final json = jsonDecode(await file.readAsString()) as Map;
        s.threads = json['threads'] as int? ?? s.threads;
        s.speed = (json['speed'] as num?)?.toDouble() ?? s.speed;
        s.continuousByDefault =
            json['continuousByDefault'] as bool? ?? s.continuousByDefault;
        s.voiceId = json['voiceId'] as String? ?? s.voiceId;
        final savedTheme = json['theme'] as String?;
        if (savedTheme != null && savedTheme.isNotEmpty) {
          s.theme = savedTheme;
        }
        s.textSize =
            ((json['textSize'] as num?)?.toDouble() ?? s.textSize)
                .clamp(14, 30)
                .toDouble();
        for (final v in (json['customVoices'] as List? ?? const [])) {
          s.customVoices.add(voiceFromJson(v as Map));
        }
      } on FormatException {
        // Defaults are fine.
      }
    }
    try {
      s.apiKey = await secure.read(key: _keyName);
    } catch (_) {
      // Keystore hiccups (e.g. after a backup restore) shouldn't stop the app;
      // the key just has to be entered again.
    }
    return s;
  }

  bool get hasApiKey => apiKey != null && apiKey!.isNotEmpty;

  List<Voice> get allVoices => [...voiceCatalog, ...customVoices];

  Voice get voice => voiceById(voiceId, extra: customVoices);

  Future<void> setApiKey(String? key) async {
    final k = key?.trim();
    if (k == null || k.isEmpty) {
      apiKey = null;
      await _secure.delete(key: _keyName);
    } else {
      apiKey = k;
      await _secure.write(key: _keyName, value: k);
    }
    notifyListeners();
  }

  Future<void> update({
    int? threads,
    double? speed,
    bool? continuousByDefault,
    String? voiceId,
    double? textSize,
    String? theme,
  }) async {
    this.textSize = (textSize ?? this.textSize).clamp(14, 30).toDouble();
    this.threads = threads ?? this.threads;
    this.speed = speed ?? this.speed;
    this.continuousByDefault = continuousByDefault ?? this.continuousByDefault;
    this.voiceId = voiceId ?? this.voiceId;
    this.theme = (theme == null || theme.isEmpty) ? this.theme : theme;
    await _save();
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
    await _file.writeAsString(jsonEncode({
      'threads': threads,
      'speed': speed,
      'continuousByDefault': continuousByDefault,
      'voiceId': voiceId,
      'textSize': textSize,
      'theme': theme,
      'customVoices': [for (final v in customVoices) voiceToJson(v)],
    }));
    notifyListeners();
  }
}
