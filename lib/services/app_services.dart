/// Composition root: builds every long-lived object once and wires them
/// together. Screens read from [AppServices.instance]; no logic lives here.
library;

import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../ai/ai_service.dart';
import '../ai/ai_types.dart';
import '../library/library.dart';
import '../reader/audio_out.dart';
import '../reader/chapter_source.dart';
import '../reader/custom_fonts.dart';
import '../reader/reader_controller.dart';
import '../tts/voice_pack.dart';
import '../web/ai_finder.dart';
import '../web/browser_fetcher.dart';
import '../web/chapter_extractor.dart';
import '../web/page_fetcher.dart';
import '../web/toc_discoverer.dart';
import '../web/site_recipes.dart';
import '../tts/clone_profiles.dart';
import 'clone_service.dart';
import 'listening_stats.dart';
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
  final ListeningStats stats;
  final CloneService clones;

  /// Provider-independent AI (chapter finding, photo OCR, web search). The
  /// only way features reach a model.
  final AiService ai;

  /// Fonts imported for the reading screen.
  final CustomFontStore fonts;

  AppServices._(this.settings, this.voice, this.library, this.recipes,
      this.fetcher, this.player, this.reader, this.playbackLog, this.stats,
      this.fonts, this.clones, this.ai);

  /// Speed in force: the open book's own, else the app-wide default.
  double get speed => reader.book?.speed ?? settings.speed;

  /// Sets the speed for the open book (the default stays as it was); with
  /// no book open, changes the default.
  Future<void> setSpeed(double value) async {
    await player.setSpeed(value);
    final b = reader.book;
    if (b == null) {
      await settings.update(speed: value);
      return;
    }
    b.speed = value;
    await library.save();
    reader.prefsChanged();
  }

  /// Applies [b]'s own voice and speed, or the defaults when it has none.
  void applyBookPrefs(Book b) {
    player.setSpeed(b.speed ?? settings.speed);
    final id = b.voiceId;
    Voice? own;
    if (id != null) {
      final v = settings.allVoices.where((v) => v.id == id).firstOrNull;
      if (v != null && voice.isInstalled(v)) own = v;
    }
    voice.useBookVoice(own);
  }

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
    // Cloned voices must be known before the selected voice is resolved.
    final clones = CloneService(
        CloneProfileStore(Directory(p.join(support.path, 'voice_clones'))),
        settings,
        voice);
    await clones.reload();
    await voice.init();
    voice.prewarm();
    final library = await Library.open(Directory(p.join(support.path, 'library')));
    // Books trashed over 30 days ago are finally removed (never ran before).
    await library.purgeExpiredTrash();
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

    final stats =
        await ListeningStats.open(File(p.join(support.path, 'listening_stats.json')));
    final fonts = await CustomFontStore.open(Directory(p.join(support.path, 'fonts')));
    final ai = AiService(keys: settings.aiKeys, config: () => settings.ai);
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
      stats: stats,
      onOpen: (b) => services.applyBookPrefs(b),
      voice: voice.engine,
      voiceId: () => voice.voice.id,
      source: WebChapterSource(
        library: library,
        fetch: fetcher.fetch,
        browserFetch: fetchWithBrowser,
        extractor: () async => services.extractor(),
        toc: TocDiscoverer(fetch: fetcher.fetch, browserFetch: fetchWithBrowser),
      ),
    );
    services = AppServices._(settings, voice, library, recipes, fetcher,
        player, reader, playbackLog, stats, fonts, clones, ai);
    instance = services;
  }

  /// A fresh extractor reflecting the current AI setup: without a usable
  /// provider for chapter finding it stays offline (heuristic only).
  ChapterExtractor extractor() => ChapterExtractor(recipes,
      ai.isAvailable(AiFeature.chapterFinding) ? AiChapterFinder(ai) : null);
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
