/// Links shared into the app from other apps (see MainActivity.kt).
library;

import 'dart:io';

import 'package:flutter/services.dart';

class ShareIntents {
  static const _channel = MethodChannel('audiobook/share');

  /// Calls [onLink] for a link shared at launch and for every later share.
  /// Android only: the share sheet arrives through MainActivity.kt.
  static void listen(void Function(Uri link) onLink) {
    if (!Platform.isAndroid) return;
    Future<void> take() async {
      final text = await _channel.invokeMethod<String>('takeSharedText');
      final link = firstLink(text);
      if (link != null) onLink(link);
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') await take();
    });
    take();
  }
}

/// Chrome shares "Page title\nhttps://…" or just the URL; take the URL.
Uri? firstLink(String? text) {
  if (text == null) return null;
  final match = RegExp(r'https?://\S+').firstMatch(text);
  return match == null ? null : Uri.tryParse(match.group(0)!);
}
