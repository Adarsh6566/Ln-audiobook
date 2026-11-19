import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:pdfrx/pdfrx.dart';

import 'app.dart';
import 'services/app_services.dart';
import 'services/background_play.dart';

Future<void> main() async {
  if (Platform.isAndroid) {
    // Runs playback in an Android foreground service: keeps reading with the
    // screen off and adds play/pause to the notification and lock screen.
    // The service stays in the foreground while paused too. Otherwise, the
    // moment the voice falls behind with the screen off (or a call pauses
    // reading), Android takes back the app's wake lock and won't let it
    // restart: reading stops for good. ReaderController closes the player
    // after a long pause so the phone can sleep.
    await JustAudioBackground.init(
      androidNotificationChannelId: 'com.personal.audiobook.channel.audio',
      androidNotificationChannelName: 'Audiobook playback',
      androidStopForegroundOnPause: false,
      // System rewind/fast-forward actions (lock screen, Auto, watches)
      // step by these; pinned to the 10 s default so the behaviour stays.
      rewindInterval: const Duration(seconds: 10),
      fastForwardInterval: const Duration(seconds: 10),
    );
    // Pause for calls, stop when another app plays, ignore notification pings.
    await configureAudioFocus();
  } else {
    // On Windows just_audio has no player of its own; media_kit's (libmpv)
    // plays instead. A laptop needs no background service or call handling.
    WidgetsFlutterBinding.ensureInitialized();
    JustAudioMediaKit.title = 'Audiobook'; // its name in the Windows volume mixer
    JustAudioMediaKit.ensureInitialized();
  }
  // PDFium (pdfrx) backs first-page PDF covers. Guarded so a missing native
  // library (e.g. Windows without Developer Mode) never breaks startup;
  // each import already falls back to the generated cover on its own.
  try {
    await pdfrxFlutterInitialize();
  } catch (_) {
    // Covers fall back to the generated ones; imports are unaffected.
  }
  await AppServices.init();
  runApp(const AudiobookApp());
}
