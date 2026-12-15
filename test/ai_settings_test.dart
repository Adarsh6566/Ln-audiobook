// Settings migration, key storage and masking, no-leak guarantees, per-feature
// override resolution and capability validation. No network, no real keys.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audiobook/ai/ai_config.dart';
import 'package:audiobook/ai/ai_service.dart';
import 'package:audiobook/ai/ai_types.dart';
import 'package:audiobook/ai/key_store.dart';
import 'package:audiobook/ai/registry.dart';
import 'package:audiobook/services/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

const _claudeKey = 'sk-ant-api03-SECRETSECRETSECRET-9f3a';
const _openaiKey = 'sk-proj-OTHERSECRETOTHERSECRET-77bd';

Future<AiKeyStore> _store(Map<String, String> initial) async {
  final s = AiKeyStore(MemoryKeyBackend(initial), builtInProviders());
  await s.load();
  return s;
}

AiService _service(AiKeyStore keys, AiConfig Function() config,
        [MockClient? client]) =>
    AiService(
        keys: keys,
        config: config,
        client: client ?? MockClient((r) async => http.Response('{}', 200)),
        retryDelay: Duration.zero);

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('ai_settings'));
  tearDown(() => tmp.delete(recursive: true));

  group('migration from the Claude-only app', () {
    test('an old settings.json (no "ai") loads; Claude stays active', () async {
      await File(p.join(tmp.path, 'settings.json')).writeAsString(jsonEncode({
        'threads': 3,
        'speed': 1.25,
        'voiceId': 'some-voice',
        'appearance': 'amoled',
        'customVoices': [],
      }));
      // The key the old build stored, under the old name.
      final keys = await _store({'anthropic_api_key': _claudeKey});
      final s = await Settings.load(tmp, aiKeys: keys);

      expect(s.speed, 1.25);
      expect(s.voiceId, 'some-voice');
      expect(s.appearance, 'amoled');
      expect(s.ai.activeProvider, 'anthropic');
      expect(s.ai.models, isEmpty);
      expect(s.ai.overrides, isEmpty);
      expect(keys.has('anthropic'), isTrue, reason: 'no re-entry needed');
      expect(keys.mask('anthropic'), '••••9f3a');

      final ai = _service(keys, () => s.ai);
      for (final f in AiFeature.values) {
        expect(ai.availability(f).ready, isTrue, reason: f.name);
      }
      // Same models the app used before models were selectable.
      expect(ai.choiceFor(AiFeature.chapterFinding).model, 'claude-haiku-4-5');
      expect(ai.choiceFor(AiFeature.pageOcr).model, 'claude-opus-5-5');
      expect(ai.choiceFor(AiFeature.webSearch).model, 'claude-opus-5-5');
    });

    test('an old install with no key at all: features simply unavailable',
        () async {
      final keys = await _store({});
      final s = await Settings.load(tmp, aiKeys: keys);
      final ai = _service(keys, () => s.ai);
      expect(ai.isAvailable(AiFeature.chapterFinding), isFalse);
      expect(ai.availability(AiFeature.pageOcr).reason, contains('Settings'));
      expect(
          () => ai.generate(AiFeature.chapterFinding,
              const AiRequest(messages: [AiMessage.user('x')])),
          throwsA(isA<AiNotConfiguredError>()));
    });

    test('garbled or newer "ai" values fall back to defaults', () async {
      for (final bad in <Object?>[
        'nonsense',
        42,
        {'active': 'skynet'},
        {'active': 7, 'models': 'x', 'features': []},
        {
          'active': 'openai',
          'models': {'cohere': 'x', 'openai': 5},
          'features': {
            'teleport': {'provider': 'openai', 'model': 'm'},
            'pageOcr': {'provider': 'nobody', 'model': 'm'},
          },
        },
      ]) {
        await File(p.join(tmp.path, 'settings.json'))
            .writeAsString(jsonEncode({'speed': 1.5, 'ai': bad}));
        final s = await Settings.load(tmp, aiKeys: await _store({}));
        expect(s.speed, 1.5);
        expect(s.ai.overrides, isEmpty);
        expect(s.ai.models, isEmpty);
        if (bad is Map && bad['active'] == 'openai') {
          expect(s.ai.activeProvider, 'openai');
        } else {
          expect(s.ai.activeProvider, 'anthropic');
        }
      }
    });

    test('AI choices round-trip through settings.json without any key',
        () async {
      final keys = await _store({'anthropic_api_key': _claudeKey});
      final s = await Settings.load(tmp, aiKeys: keys);
      await keys.save('openai', _openaiKey);
      await s.setAiConfig(const AiConfig(
              activeProvider: 'openai', models: {'openai': 'gpt-4o'})
          .withOverride(
              AiFeature.pageOcr, const AiChoice('anthropic', 'claude-opus-5-5')));

      final raw = await File(p.join(tmp.path, 'settings.json')).readAsString();
      expect(raw, isNot(contains(_claudeKey)));
      expect(raw, isNot(contains(_openaiKey)));
      expect(raw, isNot(contains('SECRET')));
      expect(raw, isNot(contains('sk-')));

      final again = await Settings.load(tmp, aiKeys: keys);
      expect(again.ai.activeProvider, 'openai');
      expect(again.ai.models['openai'], 'gpt-4o');
      expect(again.ai.overrides[AiFeature.pageOcr],
          const AiChoice('anthropic', 'claude-opus-5-5'));
    });
  });

  group('key storage', () {
    test('keys live under per-provider secure names; Claude keeps the old one',
        () async {
      final backend = MemoryKeyBackend();
      final keys = AiKeyStore(backend, builtInProviders());
      await keys.save('anthropic', _claudeKey);
      await keys.save('openai', ' "$_openaiKey" ');
      expect(backend.values['anthropic_api_key'], _claudeKey);
      expect(backend.values['ai_key_openai'], _openaiKey); // trimmed, unquoted
      expect(await keys.read('openai'), _openaiKey);
      expect(keys.configured.toSet(), {'anthropic', 'openai'});

      await keys.remove('openai');
      expect(backend.values.containsKey('ai_key_openai'), isFalse);
      expect(keys.has('openai'), isFalse);
      expect(keys.has('anthropic'), isTrue);
    });

    test('delete all removes every key', () async {
      final backend = MemoryKeyBackend(
          {'anthropic_api_key': _claudeKey, 'ai_key_groq': 'gsk_abcdefgh1234'});
      final keys = AiKeyStore(backend, builtInProviders());
      await keys.load();
      expect(keys.configured, hasLength(2));
      await keys.deleteAll();
      expect(backend.values, isEmpty);
      expect(keys.configured, isEmpty);
    });

    test('pasted text is cleaned, bad input is refused without echoing it', () {
      expect(AiKeyStore.normalize('  abcdefgh12345  '), 'abcdefgh12345');
      expect(AiKeyStore.normalize('Bearer abcdefgh12345'), 'abcdefgh12345');
      expect(AiKeyStore.normalize("'abcdefgh12345'"), 'abcdefgh12345');
      for (final bad in ['', '   ', 'short', 'has space inside1234', 'a\nb12345678']) {
        expect(() => AiKeyStore.normalize(bad),
            throwsA(isA<AiKeyFormatError>()));
      }
      try {
        AiKeyStore.normalize('my secret key 123');
      } on AiKeyFormatError catch (e) {
        expect(e.toString(), isNot(contains('secret')));
      }
    });

    test('masking shows at most the last four characters', () {
      expect(maskKey(_claudeKey), '••••9f3a');
      expect(maskKey(_claudeKey), isNot(contains('SECRET')));
      expect(maskKey('short'), '••••'); // too short to reveal anything
      expect(maskKey('exactly12chr'), '••••2chr');
    });

    test('a storage failure leaves the provider "not set", not a crash', () async {
      final keys = AiKeyStore(_ThrowingBackend(), builtInProviders());
      await keys.load();
      expect(keys.configured, isEmpty);
      expect(await keys.read('anthropic'), isNull);
    });
  });

  group('no key ever reaches screen text', () {
    test('a provider echoing the key in its error is redacted', () async {
      final keys = await _store({'ai_key_openai': _openaiKey});
      final s = await Settings.load(tmp, aiKeys: keys);
      await s.setAiConfig(const AiConfig(activeProvider: 'openai'));
      final ai = _service(
          keys,
          () => s.ai,
          MockClient((r) async => http.Response(
              jsonEncode({
                'error': {
                  'message':
                      'Incorrect API key provided: $_openaiKey. You can find yours...',
                  'code': 'invalid_request_error',
                }
              }),
              400)));
      try {
        await ai.generate(AiFeature.chapterFinding,
            const AiRequest(messages: [AiMessage.user('x')], retries: 0));
        fail('should throw');
      } on AiError catch (e) {
        expect(e.toString(), isNot(contains(_openaiKey)));
        expect(e.toString(), isNot(contains('SECRET')));
        expect(e.toString(), contains('[key]'));
      }
    });

    test('a network exception that mentions the key is redacted', () async {
      final keys = await _store({'anthropic_api_key': _claudeKey});
      final ai = _service(
          keys,
          () => const AiConfig(),
          MockClient((r) async => throw http.ClientException(
              'failed https://x?key=$_claudeKey', r.url)));
      try {
        await ai.generate(AiFeature.chapterFinding,
            const AiRequest(messages: [AiMessage.user('x')], retries: 0));
        fail('should throw');
      } on AiError catch (e) {
        expect(e, isA<AiNetworkError>());
        expect(e.toString(), isNot(contains(_claudeKey)));
        expect(e.toString(), isNot(contains('SECRET')));
      }
    });

    test('status text and the status after a failure carry no key', () async {
      final keys = await _store({'anthropic_api_key': _claudeKey});
      final ai = _service(
          keys,
          () => const AiConfig(),
          MockClient((r) async => http.Response(
              jsonEncode({'error': {'message': 'bad key $_claudeKey'}}), 401)));
      final st = await ai.testConnection('anthropic');
      expect(st.state, AiAuthState.rejected);
      expect('${st.detail}', isNot(contains('SECRET')));
    });

    test('redactSecrets scrubs key-shaped text even without knowing the key', () {
      const messy =
          'sk-abcdef123456 gsk_abcdef123456 AIzaSyA-1234567890abcdef Bearer abcdefghijkl1234 ok';
      final out = redactSecrets(messy);
      expect(out, isNot(contains('abcdef123456')));
      expect(out, isNot(contains('AIza')));
      expect(out, isNot(contains('abcdefghijkl1234')));
      expect(out, endsWith('ok'));
    });

    test('the request carries the key only in the provider auth header', () async {
      late http.Request seen;
      final keys = await _store({'ai_key_gemini': 'AIzaSyFAKEFAKEFAKE1234567'});
      final ai = _service(
          keys,
          () => const AiConfig(activeProvider: 'gemini'),
          MockClient((r) async {
            seen = r;
            return http.Response(
                jsonEncode({
                  'candidates': [
                    {
                      'content': {
                        'parts': [
                          {'text': 'hi'}
                        ]
                      },
                      'finishReason': 'STOP'
                    }
                  ]
                }),
                200);
          }));
      await ai.generate(AiFeature.chapterFinding,
          const AiRequest(messages: [AiMessage.user('prompt text')]));
      expect(seen.url.toString(), isNot(contains('FAKEFAKE')));
      expect(seen.body, isNot(contains('FAKEFAKE')));
      expect(seen.headers['x-goog-api-key'], 'AIzaSyFAKEFAKEFAKE1234567');
    });
  });

  group('per-feature resolution and capability validation', () {
    late AiKeyStore keys;
    setUp(() async {
      keys = await _store({
        'anthropic_api_key': _claudeKey,
        'ai_key_openai': _openaiKey,
        'ai_key_deepseek': 'deepseek-abcdefgh1234',
        'ai_key_groq': 'gsk_abcdefgh1234',
      });
      await keys.load();
    });

    test('global default when there is no override', () {
      final ai = _service(
          keys,
          () => const AiConfig(
              activeProvider: 'openai', models: {'openai': 'gpt-4o-mini'}));
      for (final f in AiFeature.values) {
        expect(ai.choiceFor(f), const AiChoice('openai', 'gpt-4o-mini'));
      }
      // Automatic model per feature when none is chosen.
      final auto = _service(keys, () => const AiConfig(activeProvider: 'openai'));
      expect(auto.choiceFor(AiFeature.chapterFinding).model, 'gpt-4.1-mini');
      expect(auto.choiceFor(AiFeature.pageOcr).model, 'gpt-4.1');
    });

    test('an override wins for its feature only', () {
      final cfg = const AiConfig(activeProvider: 'openai').withOverride(
          AiFeature.pageOcr, const AiChoice('anthropic', 'claude-sonnet-5-5'));
      final ai = _service(keys, () => cfg);
      expect(ai.choiceFor(AiFeature.pageOcr),
          const AiChoice('anthropic', 'claude-sonnet-5-5'));
      expect(ai.choiceFor(AiFeature.chapterFinding).provider, 'openai');
      expect(ai.choiceFor(AiFeature.webSearch).provider, 'openai');
    });

    test('an override whose provider has no key is ignored', () {
      final cfg = const AiConfig().withOverride(
          AiFeature.pageOcr, const AiChoice('mistral', 'mistral-small-latest'));
      final ai = _service(keys, () => cfg);
      expect(ai.choiceFor(AiFeature.pageOcr).provider, 'anthropic');
    });

    test('capability validation refuses a model that lacks what a feature needs',
        () {
      final ai = _service(keys, () => const AiConfig());
      // DeepSeek reads no images.
      expect(ai.validate(AiFeature.pageOcr, 'deepseek', 'deepseek-chat'),
          allOf(contains('images'), contains('DeepSeek')));
      // ...but handles chapter finding.
      expect(ai.validate(AiFeature.chapterFinding, 'deepseek', 'deepseek-chat'),
          isNull);
      // The reasoner is not claimed to do JSON.
      expect(
          ai.validate(AiFeature.chapterFinding, 'deepseek', 'deepseek-reasoner'),
          isNotNull);
      // Groq: only Llama 4 reads images.
      expect(
          ai.validate(AiFeature.pageOcr, 'groq', 'llama-3.3-70b-versatile'),
          isNotNull);
      expect(
          ai.validate(AiFeature.pageOcr, 'groq',
              'meta-llama/llama-4-scout-17b-16e-instruct'),
          isNull);
      // Web search: only some providers.
      expect(ai.validate(AiFeature.webSearch, 'groq', 'llama-3.3-70b-versatile'),
          isNotNull);
      expect(ai.validate(AiFeature.webSearch, 'openai', 'gpt-4.1'), isNull);
      expect(ai.validate(AiFeature.webSearch, 'openai', 'gpt-4.1-nano'), isNotNull);
      // A custom id is judged by what the adapter can infer from it.
      expect(ai.validate(AiFeature.pageOcr, 'openai', 'gpt-3.5-turbo'), isNotNull);
      expect(ai.validate(AiFeature.pageOcr, 'openai', 'gpt-4o-2099-01-01'), isNull);
    });

    test('availability reports why a feature is blocked', () {
      final ai = _service(keys, () => const AiConfig(activeProvider: 'deepseek'));
      final a = ai.availability(AiFeature.pageOcr);
      expect(a.ready, isFalse);
      expect(a.reason, contains('images'));
      expect(ai.availability(AiFeature.chapterFinding).ready, isTrue);

      final none = _service(keys, () => const AiConfig(activeProvider: 'mistral'));
      expect(none.availability(AiFeature.chapterFinding).reason,
          contains('Mistral'));
    });

    test('requests are routed to the provider chosen for that feature', () async {
      final hosts = <String>[];
      final client = MockClient((r) async {
        hosts.add(r.url.host);
        if (r.url.host == 'api.anthropic.com') {
          return http.Response(
              jsonEncode({
                'stop_reason': 'end_turn',
                'content': [
                  {'type': 'text', 'text': '{"a":1}'}
                ]
              }),
              200);
        }
        return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': '{"a":1}'},
                  'finish_reason': 'stop'
                }
              ]
            }),
            200);
      });
      final cfg = const AiConfig(activeProvider: 'groq').withOverride(
          AiFeature.chapterFinding,
          const AiChoice('anthropic', 'claude-haiku-4-5'));
      final ai = _service(keys, () => cfg, client);
      const req = AiRequest(
          messages: [AiMessage.user('x')],
          jsonSchema: {'type': 'object'});
      await ai.generate(AiFeature.chapterFinding, req);
      expect(hosts, ['api.anthropic.com']); // not the active provider, Groq
      // Another feature, no override: the active provider (Groq, whose
      // automatic OCR model is a Llama 4 vision model).
      await ai.generate(
          AiFeature.pageOcr,
          AiRequest(messages: [
            AiMessage.user('x',
                images: [AiImage(Uint8List.fromList([1]), 'image/png')])
          ], jsonSchema: const {
            'type': 'object'
          }));
      expect(hosts, ['api.anthropic.com', 'api.groq.com']);
    });

    test('a request needing a capability the model lacks is refused up front',
        () async {
      var calls = 0;
      final ai = _service(
          keys,
          () => const AiConfig(activeProvider: 'deepseek'),
          MockClient((r) async {
            calls++;
            return http.Response('{}', 200);
          }));
      await expectLater(
          ai.generate(
              AiFeature.chapterFinding,
              AiRequest(messages: [
                AiMessage.user('x', images: [
                  AiImage(Uint8List.fromList([1]), 'image/png')
                ])
              ])),
          throwsA(isA<AiUnsupportedError>()));
      expect(calls, 0, reason: 'nothing is sent to a model that cannot do it');
    });

    test('removing a provider drops what pointed at it', () {
      final cfg = const AiConfig(
              activeProvider: 'openai', models: {'openai': 'gpt-4o'})
          .withOverride(AiFeature.pageOcr, const AiChoice('openai', 'gpt-4o'))
          .withOverride(
              AiFeature.webSearch, const AiChoice('anthropic', 'claude-opus-5-5'))
          .withoutProvider('openai');
      expect(cfg.activeProvider, 'anthropic');
      expect(cfg.models, isEmpty);
      expect(cfg.overrides.keys, [AiFeature.webSearch]);
    });
  });
}

class _ThrowingBackend implements AiKeyBackend {
  @override
  Future<String?> read(String name) async => throw StateError('keystore broken');
  @override
  Future<void> write(String name, String value) async =>
      throw StateError('keystore broken');
  @override
  Future<void> delete(String name) async => throw StateError('keystore broken');
}
