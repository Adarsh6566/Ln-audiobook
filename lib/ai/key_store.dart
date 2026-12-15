/// API keys: only in the platform's secure storage (Android Keystore-backed
/// encrypted preferences; on Windows the plugin's per-user DPAPI-encrypted
/// store). Never in settings.json, preferences, logs or error text.
///
/// Keys are read from storage when a request is made and are not kept in
/// memory afterwards; for display only a mask (last four characters) and a
/// "has a key" flag are cached.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'ai_provider.dart';
import 'ai_types.dart';

/// A key that cannot be accepted, with a message fit for the screen.
class AiKeyFormatError implements Exception {
  final String message;
  const AiKeyFormatError(this.message);
  @override
  String toString() => message;
}

abstract interface class AiKeyBackend {
  Future<String?> read(String name);
  Future<void> write(String name, String value);
  Future<void> delete(String name);
}

class SecureKeyBackend implements AiKeyBackend {
  final FlutterSecureStorage _s;
  const SecureKeyBackend([this._s = const FlutterSecureStorage()]);
  @override
  Future<String?> read(String name) => _s.read(key: name);
  @override
  Future<void> write(String name, String value) =>
      _s.write(key: name, value: value);
  @override
  Future<void> delete(String name) => _s.delete(key: name);
}

class MemoryKeyBackend implements AiKeyBackend {
  final Map<String, String> values;
  MemoryKeyBackend([Map<String, String>? initial]) : values = {...?initial};
  @override
  Future<String?> read(String name) async => values[name];
  @override
  Future<void> write(String name, String value) async => values[name] = value;
  @override
  Future<void> delete(String name) async => values.remove(name);
}

class AiKeyStore extends ChangeNotifier {
  final AiKeyBackend _backend;
  final List<AiProvider> _providers;
  final Map<String, String> _masks = {};

  AiKeyStore(this._backend, this._providers);

  AiProvider _p(String id) => _providers.firstWhere((p) => p.id == id);

  /// Reads which providers have a key (and their masks) at start-up. A storage
  /// failure (e.g. after a backup restore) leaves that provider "not set".
  Future<void> load() async {
    for (final p in _providers) {
      try {
        final v = await _backend.read(p.storageName);
        if (v != null && v.isNotEmpty) _masks[p.id] = maskKey(v);
      } catch (_) {
        // The key has to be entered again.
      }
    }
    notifyListeners();
  }

  bool has(String providerId) => _masks.containsKey(providerId);

  /// "••••1234", or null when no key is stored.
  String? mask(String providerId) => _masks[providerId];

  Iterable<String> get configured => _masks.keys;

  /// The key, for building a request. Not retained by the store.
  Future<String?> read(String providerId) async {
    try {
      final v = await _backend.read(_p(providerId).storageName);
      return (v == null || v.isEmpty) ? null : v;
    } catch (_) {
      return null;
    }
  }

  /// Trims and sanity-checks pasted text. Throws [AiKeyFormatError]; the
  /// message never repeats the key.
  static String normalize(String raw) {
    var k = raw.trim();
    if (k.length >= 2 &&
        (k.startsWith('"') && k.endsWith('"') ||
            k.startsWith("'") && k.endsWith("'"))) {
      k = k.substring(1, k.length - 1).trim();
    }
    if (k.toLowerCase().startsWith('bearer ')) k = k.substring(7).trim();
    if (k.isEmpty) throw const AiKeyFormatError('Paste your API key first.');
    if (RegExp(r'\s').hasMatch(k)) {
      throw const AiKeyFormatError(
          'That does not look like a key: it contains spaces or line breaks.');
    }
    if (k.length < 8) {
      throw const AiKeyFormatError('That key is too short to be valid.');
    }
    return k;
  }

  Future<void> save(String providerId, String rawKey) async {
    final key = normalize(rawKey);
    await _backend.write(_p(providerId).storageName, key);
    _masks[providerId] = maskKey(key);
    notifyListeners();
  }

  Future<void> remove(String providerId) async {
    await _backend.delete(_p(providerId).storageName);
    _masks.remove(providerId);
    notifyListeners();
  }

  /// Deletes every provider's key.
  Future<void> deleteAll() async {
    for (final p in _providers) {
      try {
        await _backend.delete(p.storageName);
      } catch (_) {
        // Keep going: delete as many as possible.
      }
    }
    _masks.clear();
    notifyListeners();
  }
}
