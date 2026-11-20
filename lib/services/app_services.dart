/// Composition root: builds every long-lived object once and wires them
/// together. Screens read from [AppServices.instance]; no logic lives here.
library;

import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../library/library.dart';
import '../reader/audio_out.dart';
import '../reader/chapter_source.dart';
import '../reader/reader_controller.dart';
import '../tts/voice_pack.dart';
import '../web/ai_finder.dart';
import '../web/browser_fetcher.dart';
import '../web/chapter_extractor.dart';
import '../web/page_fetcher.dart';
import '../web/site_recipes.dart';
import 'playback_log.dart';
import 'settings.dart';
import 'voice_service.dart';

class AppServices {
  static late final AppServices instance;

  final Settings settings;
  final VoiceService voice;
  final Library library;
  final RecipeStore recipes;
  final PageFetcher fetcher;

  /// The app's only player (just_audio_background supports exactly one).
  final AudioPlayer player;
  final ReaderController reader;
  final PlaybackLog playbackLog;

  AppServices._(this.settings, this.voice, this.library, this.recipes,
      this.fetcher, this.player, this.reader, this.playbackLog);

  static Future<void> init() async {
    final support = await getApplicationSupportDirectory();
    final playbackLog =
        await PlaybackLog.open(File(p.join(support.path, 'playback_log.txt')));
    playbackLog.add('App started');
    final settings = await Settings.load(support);
    final voice = VoiceService(
        VoiceStore.at(Directory(p.join(support.path, 'voices')),
            installEspeak: _installEspeak),
        settings);
    await voice.init();
    voice.prewarm();
    final library = await Library.open(Directory(p.join(support.path, 'library')));
    final recipes =
        await RecipeStore.open(File(p.join(support.path, 'site_recipes.json')));
    final fetcher = PageFetcher();
    // Audio focus (calls, other apps) is a phone matter; the Windows player
    // has no audio-session support to ask.
    final phone = Platform.isAndroid;
    final player = AudioPlayer(
      handleInterruptions: phone,
      androidApplyAudioAttributes: phone,
      handleAudioSessionActivation: phone,
    );
    await player.setSpeed(settings.speed);

    late final AppServices services;
    late final ReaderController reader;
    // Lock-screen art: the book's saved cover file, if it has one.
    // Uri.file is safe here: audio_service loads file:// artUris directly.
    final out = JustAudioOut(player,
        log: playbackLog.add,
        coverArt: () {
          final cover = reader.book == null
              ? null
              : library.coverFile(reader.book!);
          return cover == null ? null : Uri.file(cover.path);
        });
    reader = ReaderController(
      library: library,
      out: out,
      log: playbackLog.add,
      voice: voice.engine,
      voiceId: () => voice.voice.id,
      source: WebChapterSource(
        library: library,
        fetch: fetcher.fetch,
        browserFetch: fetchWithBrowser,
        extractor: () async => services.extractor(),
      ),
    );
    services = AppServices._(settings, voice, library, recipes, fetcher,
        player, reader, playbackLog);
    instance = services;
  }

  /// A fresh extractor reflecting the current API key.
  ChapterExtractor extractor() => ChapterExtractor(
      recipes, settings.hasApiKey ? AiChapterFinder(settings.apiKey!) : null);
}

/// Unpacks the English pronunciation data shipped in the app's assets.
Future<void> _installEspeak(Directory target) async {
  final data = await rootBundle.load('assets/espeak-ng-data-en.zip');
  final zip = ZipDecoder().decodeBytes(data.buffer.asUint8List());
  for (final file in zip.files.where((f) => f.isFile)) {
    final out = File(p.join(target.path, file.name));
    await out.parent.create(recursive: true);
    await out.writeAsBytes(file.content);
  }
}
