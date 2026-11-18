/// Keeping playback alive in the background, and the rules for when it stops.
library;

import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';

/// Declares how reading reacts to other audio (Android audio focus), so it
/// doesn't depend on library defaults:
///  - a phone call pauses it; it resumes when the call ends;
///  - another app starting to play (music, video) stops it;
///  - unplugging headphones / Bluetooth disconnecting pauses it;
///  - short sounds like notifications only dip the volume for a moment.
/// Leaving the app or turning the screen off does not stop it.
Future<void> configureAudioFocus() async {
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());
}

/// Some phones (Xiaomi, OPPO/Realme, Vivo, Samsung…) stop background apps to
/// save battery even while they play audio. These ask the system to leave
/// this app alone.
class BackgroundPlay {
  static const _channel = MethodChannel('audiobook/system');

  static Future<bool> isUnrestricted() async =>
      await _channel.invokeMethod<bool>('isIgnoringBatteryOptimizations') ?? true;

  static Future<void> requestUnrestricted() =>
      _channel.invokeMethod('requestIgnoreBatteryOptimizations');

  static Future<void> openAppSettings() => _channel.invokeMethod('openAppSettings');
}
