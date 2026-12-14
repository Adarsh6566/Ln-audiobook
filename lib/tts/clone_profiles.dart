/// Voice profiles made from the user's own recording. Each lives in its own
/// folder in app-private storage:
///   voice_clones/ID/sample.wav    the prepared clip (24 kHz mono 16-bit)
///   voice_clones/ID/profile.json  name, length, hash, created
/// The folder is committed by writing profile.json last, so a crash during
/// creation leaves no half profile. Loading never throws on bad data: a
/// profile whose files are missing or altered is listed as damaged so it
/// can be deleted, and is not offered as a voice.
///
/// The clip never leaves the device: nothing here (or anywhere in the
/// cloning path) uses the network except the one-time model download.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

import '../audio/voice_sample.dart';
import 'voice_catalog.dart';
import 'voice_pack.dart';

/// Shown to the user as is.
class CloneProfileError implements Exception {
  final String message;

  const CloneProfileError(this.message);

  @override
  String toString() => message;
}

const maxProfileNameLength = 40;

class CloneProfile {
  final String id;
  final String name;
  final DateTime created;
  final double seconds;

  /// Hash of the prepared clip (see [PreparedSample.hash]).
  final String hash;

  /// Why the profile cannot be used (sample missing or changed), or null.
  final String? damage;

  const CloneProfile({
    required this.id,
    required this.name,
    required this.created,
    required this.seconds,
    required this.hash,
    this.damage,
  });

  bool get usable => damage == null;

  /// The voice id used everywhere (settings, per-book choice, the audio
  /// cache's chapter marker). It never equals a preset id, and it contains
  /// the clip's hash: a different clip is a different id, so audio made
  /// from the old one is never reused.
  String get voiceId => 'clone-$id-$hash';

  CloneProfile copyWith({String? name, String? damage}) => CloneProfile(
      id: id,
      name: name ?? this.name,
      created: created,
      seconds: seconds,
      hash: hash,
      damage: damage ?? this.damage);

  Map<String, Object> toJson() => {
        'v': 1,
        'id': id,
        'name': name,
        'created': created.toIso8601String(),
        'seconds': seconds,
        'hash': hash,
      };
}

bool isCloneVoiceId(String id) => id.startsWith('clone-');

class CloneProfileStore {
  final Directory root;
  final math.Random _random;

  CloneProfileStore(this.root, {math.Random? random})
      : _random = random ?? math.Random.secure();

  Directory _dir(String id) => Directory(p.join(root.path, id));
  File sampleFile(String id) => File(p.join(_dir(id).path, 'sample.wav'));
  File _json(String id) => File(p.join(_dir(id).path, 'profile.json'));

  /// Every profile on disk, oldest first. Never throws on bad content.
  Future<List<CloneProfile>> load() async {
    if (!await root.exists()) return [];
    final out = <CloneProfile>[];
    await for (final e in root.list()) {
      if (e is! Directory) continue;
      final id = p.basename(e.path);
      final json = _json(id);
      if (!await json.exists()) {
        // Never committed (crash while creating): nothing to keep.
        try {
          await e.delete(recursive: true);
        } catch (_) {}
        continue;
      }
      out.add(await _read(id, json));
    }
    out.sort((a, b) => a.created.compareTo(b.created));
    return out;
  }

  Future<CloneProfile> _read(String id, File json) async {
    CloneProfile broken(String why, [String name = 'Damaged voice']) =>
        CloneProfile(
            id: id,
            name: name,
            created: DateTime.fromMillisecondsSinceEpoch(0),
            seconds: 0,
            hash: 'unknown',
            damage: why);
    Map m;
    try {
      m = jsonDecode(await json.readAsString()) as Map;
    } catch (_) {
      return broken('Its details are unreadable.');
    }
    final name = (m['name'] as String?)?.trim();
    final hash = m['hash'] as String?;
    if (m['id'] != id || name == null || name.isEmpty || hash == null) {
      return broken('Its details are incomplete.');
    }
    final profile = CloneProfile(
      id: id,
      name: name,
      created: DateTime.tryParse(m['created'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      seconds: (m['seconds'] as num?)?.toDouble() ?? 0,
      hash: hash,
    );
    final sample = sampleFile(id);
    if (!await sample.exists()) {
      return profile.copyWith(damage: 'Its voice sample is missing.');
    }
    try {
      final audio = decodeWav(await sample.readAsBytes());
      if (audio.sampleRate != sampleRateForCloning || audio.channels != 1) {
        return profile.copyWith(damage: 'Its voice sample was changed.');
      }
      if (hashSamples(audio.samples) != hash) {
        return profile.copyWith(damage: 'Its voice sample was changed.');
      }
    } on VoiceSampleError {
      return profile.copyWith(damage: 'Its voice sample is damaged.');
    }
    return profile;
  }

  /// Checks a name against the others. Returns the cleaned name.
  String checkName(String raw, List<CloneProfile> existing, {String? exceptId}) {
    final name = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.isEmpty) throw const CloneProfileError('Give the voice a name.');
    if (name.length > maxProfileNameLength) {
      throw const CloneProfileError(
          'That name is too long (40 characters at most).');
    }
    final clash = existing.any((o) =>
        o.id != exceptId && o.name.toLowerCase() == name.toLowerCase());
    if (clash) {
      throw const CloneProfileError('You already have a voice with that name.');
    }
    return name;
  }

  String _newId(Set<String> taken) {
    String make() => List.generate(
        8, (_) => _random.nextInt(16).toRadixString(16)).join();
    var id = make();
    while (taken.contains(id)) {
      id = make();
    }
    return id;
  }

  Future<CloneProfile> create(String rawName, PreparedSample sample) async {
    final existing = await load();
    final name = checkName(rawName, existing);
    final id = _newId({for (final e in existing) e.id});
    final dir = _dir(id);
    try {
      await dir.create(recursive: true);
      await _writeAtomic(
          sampleFile(id), encodeWav16(sample.samples, sample.sampleRate));
      final profile = CloneProfile(
        id: id,
        name: name,
        created: DateTime.now(),
        seconds: sample.seconds,
        hash: sample.hash,
      );
      // Committed last: only a folder with profile.json counts.
      await _writeAtomic(_json(id), utf8.encode(jsonEncode(profile.toJson())));
      return profile;
    } catch (e) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
      if (e is CloneProfileError) rethrow;
      throw CloneProfileError('Could not save the voice: $e');
    }
  }

  Future<void> _writeAtomic(File f, List<int> bytes) async {
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(f.path);
  }

  Future<CloneProfile> rename(String id, String rawName) async {
    final all = await load();
    final current = all.where((e) => e.id == id).firstOrNull;
    if (current == null) {
      throw const CloneProfileError('That voice no longer exists.');
    }
    final name = checkName(rawName, all, exceptId: id);
    final renamed = current.copyWith(name: name);
    // The id (and so every cache key) stays; only the label changes.
    await _writeAtomic(_json(id), utf8.encode(jsonEncode(renamed.toJson())));
    return renamed;
  }

  Future<void> delete(String id) async {
    final dir = _dir(id);
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  /// How the profile appears in the voice list. Only [CloneProfile.usable]
  /// profiles should be turned into voices.
  Voice voiceFor(CloneProfile profile) => Voice(
        id: profile.voiceId,
        name: profile.name,
        description: 'Your own voice, cloned from a '
            '${profile.seconds.round()}-second recording on this device. '
            'English only. 198 MB model shared by all cloned voices.',
        pack: pocketPack,
        referencePath: sampleFile(profile.id).path,
        // Not yet heard on a phone (nor listened to on Windows).
        phoneChecked: false,
      );

  Future<int> bytesUsed() async {
    if (!await root.exists()) return 0;
    var total = 0;
    await for (final e in root.list(recursive: true)) {
      if (e is File) total += await e.length();
    }
    return total;
  }
}
