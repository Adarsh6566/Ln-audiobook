/// A short diary of what playback did and why: status changes, the voice
/// falling behind, calls and other apps taking the audio, the app going to
/// the background. Kept on disk so that after playback stops by itself, the
/// reason can be read in Settings → Playback log.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

class PlaybackLog {
  static const _keep = 400;

  final File _file;
  final List<String> _lines;
  Future<void> _writing = Future.value();

  PlaybackLog._(this._file, this._lines);

  static Future<PlaybackLog> open(File file) async {
    var lines = <String>[];
    if (await file.exists()) {
      lines = await file.readAsLines();
      if (lines.length > _keep) {
        lines = lines.sublist(lines.length - _keep);
        await file.writeAsString('${lines.join('\n')}\n');
      }
    }
    return PlaybackLog._(file, lines);
  }

  /// Oldest first.
  List<String> get lines => List.unmodifiable(_lines);

  void add(String event) {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final line = '${two(now.day)}/${two(now.month)} '
        '${two(now.hour)}:${two(now.minute)}:${two(now.second)}  $event';
    debugPrint('[playback] $event'); // also in `adb logcat`
    _lines.add(line);
    if (_lines.length > _keep * 2) _lines.removeRange(0, _lines.length - _keep);
    // One write at a time, in order; a failed write must not break playback.
    _writing = _writing
        .then((_) => _file.writeAsString('$line\n', mode: FileMode.append))
        .catchError((_) => _file);
  }

  Future<void> clear() async {
    _lines.clear();
    await _writing;
    if (await _file.exists()) await _file.delete();
  }
}
