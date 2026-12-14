/// The reader's view of the audio player: a growing playlist of sentence
/// files. A narrow interface so the reading logic can be tested without a
/// phone; [JustAudioOut] is the real implementation.
library;

import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

class AudioItem {
  final String path;
  final String id;
  final String title;
  final String album;

  const AudioItem(this.path, this.id, this.title, this.album);
}

abstract interface class AudioOut {
  Stream<int?> get currentIndexStream;
  int? get currentIndex;

  /// Fires when playback runs past the last queued item.
  Stream<void> get completedStream;
  bool get isCompleted;
  bool get playing;

  /// Paused by a phone call (or another app's short sound) and expected
  /// to resume when it ends.
  bool get interrupted;

  /// Replaces the playlist and optionally starts playing.
  Future<void> start(List<AudioItem> items, {required bool play});
  Future<void> append(AudioItem item);

  /// Jumps to the start of item [index] and plays.
  Future<void> playFrom(int index);
  Future<void> play();
  Future<void> pause();
  Future<void> clear();
}

class JustAudioOut implements AudioOut {
  final AudioPlayer player;
  final void Function(String event) log;

  /// Supplies the current book's cover art for the lock-screen
  /// notification, or null when the book has no saved cover. Evaluated
  /// per item so a book switch mid-queue picks up the new cover.
  final Uri? Function()? coverArt;

  JustAudioOut(this.player, {this.log = _ignore, this.coverArt}) {
    // What makes playback stop or start, for the playback log. just_audio
    // itself pauses for calls and unplugged headphones and resumes after
    // a call; this only records it.
    player.playingStream
        .distinct()
        .skip(1)
        .listen(
          (playing) => log(playing ? 'Player: playing' : 'Player: paused'),
        );
    player.playbackEventStream.listen(
      (_) {},
      onError: (Object e) {
        log('Player error: $e');
      },
    );
    if (!Platform.isAndroid) return; // no audio focus on Windows
    AudioSession.instance.then((session) {
      session.interruptionEventStream.listen((e) {
        if (e.begin) {
          _interrupted = e.type == AudioInterruptionType.pause;
          log(switch (e.type) {
            AudioInterruptionType.pause =>
              'Audio focus lost for a while (call or another app\'s sound)',
            AudioInterruptionType.duck => 'Audio focus: ducking for a sound',
            AudioInterruptionType.unknown =>
              'Audio focus lost: another app started playing',
          });
        } else {
          _interrupted = false;
          log('Audio focus back (${e.type.name})');
        }
      });
      session.becomingNoisyEventStream.listen(
        (_) => log('Headphones disconnected: paused'),
      );
    });
  }

  static void _ignore(String _) {}

  bool _interrupted = false;

  AudioSource _source(AudioItem item) => AudioSource.file(
    item.path,
    tag: MediaItem(
      id: item.id,
      title: item.title,
      album: item.album,
      // audio_service handles file:// artUris (loads via toFilePath),
      // so a saved cover PNG shows on the lock screen / notification.
      artUri: coverArt?.call(),
    ),
  );

  @override
  Stream<int?> get currentIndexStream => player.currentIndexStream;

  @override
  int? get currentIndex => player.currentIndex;

  @override
  Stream<void> get completedStream => player.processingStateStream
      .where((s) => s == ProcessingState.completed)
      .map((_) {});

  @override
  bool get isCompleted => player.processingState == ProcessingState.completed;

  @override
  bool get playing => player.playing;

  @override
  bool get interrupted => _interrupted;

  @override
  Future<void> start(List<AudioItem> items, {required bool play}) async {
    await player.setAudioSources([for (final i in items) _source(i)]);
    // Awaited (not fire-and-forget): missing or locked files surface here
    // instead of silently leaving the reader in "reading" with no sound.
    if (play) await player.play();
  }

  @override
  Future<void> append(AudioItem item) => player.addAudioSource(_source(item));

  @override
  Future<void> playFrom(int index) async {
    await player.seek(Duration.zero, index: index);
    // After running out of audio the player is "completed", and play()
    // from that state restarts the whole playlist. Let the seek land first.
    if (player.processingState == ProcessingState.completed) {
      await player.processingStateStream
          .firstWhere((s) => s != ProcessingState.completed)
          .timeout(
            const Duration(seconds: 2),
            onTimeout: () => player.processingState,
          );
    }
    player.play();
  }

  @override
  Future<void> play() async => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> clear() async {
    await player.stop();
    await player.clearAudioSources();
  }
}
