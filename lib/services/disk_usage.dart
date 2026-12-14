/// Sizes for the Storage section of Settings. IO only, no Flutter.
library;

import 'dart:io';

/// Total bytes of every file under [dir] (0 when it does not exist).
/// Unreadable entries are skipped: a size shown in Settings must never
/// throw while a download or a cache purge is changing the folder.
Future<int> directoryBytes(Directory dir) async {
  if (!await dir.exists()) return 0;
  var total = 0;
  try {
    await for (final e in dir.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      try {
        total += await e.length();
      } catch (_) {
        // Deleted between listing and stat.
      }
    }
  } catch (_) {
    // The folder vanished mid-walk; report what was counted.
  }
  return total;
}

/// "12 MB", "1.4 GB", "850 KB", "0 B".
String formatBytes(int bytes) {
  const kb = 1024, mb = 1024 * 1024, gb = 1024 * 1024 * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  if (bytes >= mb) {
    final v = bytes / mb;
    return '${v.toStringAsFixed(v >= 100 ? 0 : 1)} MB';
  }
  if (bytes >= kb) return '${(bytes / kb).round()} KB';
  return '$bytes B';
}
