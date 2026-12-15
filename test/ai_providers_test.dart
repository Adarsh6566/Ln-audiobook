// Per-provider adapter tests against a fake HTTP client: request shape, auth
// header, response parsing, model-list parsing, every error class, streaming.
// No network, no real keys.
import 'dart:convert';
import 'dart:typed_data';

import 'package:audiobook/ai/ai_config.dart';
import 'package:audiobook/ai/ai_service.dart';
import 'package:audiobook/ai/ai_types.dart';
import 'package:audiobook/ai/key_store.dart';
import 'package:audiobook/ai/registry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _schema = {
  'type': 'object',
  'properties': {
    'a': {'type': 'integer'},
  },
  'required': ['a'],
  'additionalProperties': false,
};

/// Keys by provider id; fake values that look like nothing real.
const _keys = {
  'anthropic': 'anthropic-key-AAAA1111',
  'openai': 'openai-key-BBBB2222',
  'gemini': 'gemini-key-CCCC3333',
  'deepseek': 'deepseek-key-DDDD4444',
  'openrouter': 'openrouter-key-EEEE5555',
  'groq': 'groq-key-FFFF6666',
  'mistral': 'mistral-key-GGGG7777',
};

Future<AiService> service(MockClient client, String provider,
    {String? model}) async {
  final providers = builtInProviders();
  final backend = MemoryKeyBackend({
    for (final p in providers)
      if (p.id == provider) p.storageName: _keys[p.id]!,
  });
  final store = AiKeyStore(backend, providers);
  await store.load();
  return AiService(
    keys: store,
    config: () => AiConfig(
        activeProvider: provider,
        models: {provider: ?model}),
    client: client,
    retryDelay: Duration.zero,
  );
}

AiRequest json1({bool images = false}) => AiRequest(
      system: 'Be brief.',
      messages: [
        AiMessage.user('hi',
            images: images
                ? [AiImage(Uint8List.fromList([1, 2, 3]), 'image/png')]
                : const []),
      ],
      jsonSchema: _schema,
      maxTokens: 500,
    );

const _plain = AiRequest(messages: [AiMessage.user('x')], retries: 0);

http.Response jsonResponse(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status,
        headers: {'content-type': 'application/json'});

Map body(http.Request r) => jsonDecode(r.body) as Map;

/// Runs one request that must fail and returns the error.
Future<AiError> failure(AiService ai, [AiRequest r = _plain]) async {
  try {
    await ai.generate(AiFeature.chapterFinding, r);
  } on AiError catch (e) {
    return e;
  }
  fail('expected an AiError');
}

Map chat(String content, {String finish = 'stop'}) => {
      'model': 'm',
      'choices': [
        {
          'message': {'content': content},
          'finish_reason': finish,
        }
      ],
      'usage': {'prompt_tokens': 7, 'completion_tokens': 3},
    };

void main() {
  group('Anthropic', () {
    test('OCR request: key header, image block, effort, schema', () async {
      late http.Request req;
      final ai = await service(MockClient((r) async {
        req = r;
        return jsonResponse({
          'model': 'claude-opus-5-5',
          'stop_reason': 'end_turn',
          'content': [
            {'type': 'text', 'text': '{"a":1}'}
          ],
          'usage': {'input_tokens': 5, 'output_tokens': 2},
        });
      }), 'anthropic');
      final r = await ai.generate(
          AiFeature.pageOcr,
          AiRequest(
              messages: [
                AiMessage.user('t', images: [
                  AiImage(Uint8List.fromList([1]), 'image/png')
                ])
              ],
              jsonSchema: _schema,
              lowEffort: true));
      expect(r.jsonObject(), {'a': 1});
      expect(req.url.toString(), 'https://api.anthropic.com/v1/messages');
      expect(req.headers['x-api-key'], _keys['anthropic']);
      expect(req.headers['anthropic-version'], '2023-06-01');
      expect(req.headers['anthropic-beta'], contains('fallback'));
      final b = body(req);
      expect(b['model'], 'claude-opus-5-5'); // Claude's per-feature default
      expect(b['fallbacks'], 'default');
      final content = b['messages'][0]['content'] as List;
      expect(content.first['type'], 'image');
      expect(content.first['source']['media_type'], 'image/png');
      expect(b['output_config']['effort'], 'low');
      expect(b['output_config']['format']['schema'], _schema);
      expect(r.inputTokens, 5);
    });

    test('chapter finding uses Haiku and sends no beta header', () async {
      late http.Request req;
      final ai = await service(MockClient((r) async {
        req = r;
        return jsonResponse({
          'stop_reason': 'end_turn',
          'content': [
            {'type': 'text', 'text': '{"a":1}'}
          ],
        });
      }), 'anthropic');
      await ai.generate(AiFeature.chapterFinding, json1());
      expect(body(req)['model'], 'claude-haiku-4-5');
      expect(req.headers.containsKey('anthropic-beta'), isFalse);
      expect(body(req).containsKey('fallbacks'), isFalse);
    });

    test('web search tool, effort and the pause_turn loop', () async {
      final bodies = <Map>[];
      final ai = await service(MockClient((r) async {
        bodies.add(body(r));
        final first = bodies.length == 1;
        return jsonResponse({
          'stop_reason': first ? 'pause_turn' : 'end_turn',
          'content': [
            {'type': 'text', 'text': first ? 'searching' : '{"results":[]}'}
          ],
        });
      }), 'anthropic');
      final r = await ai.generate(
          AiFeature.webSearch,
          const AiRequest(
              messages: [AiMessage.user('q')],
              webSearch: true,
              lowEffort: true,
              maxTokens: 16000));
      expect(r.text, '{"results":[]}');
      expect(bodies, hasLength(2));
      expect(bodies[0]['tools'][0]['type'], 'web_search_20260209');
      expect(bodies[0]['output_config']['effort'], 'low');
      expect(bodies[1]['messages'].length, 2); // assistant turn echoed back
    });

    test('errors map to typed errors', () async {
      Future<AiError> run(int status, Object b) async =>
          failure(await service(
              MockClient((r) async => jsonResponse(b, status)), 'anthropic'));

      expect(
          await run(401,
              {'error': {'type': 'authentication_error', 'message': 'x'}}),
          isA<AiInvalidKeyError>());
      expect(await run(402, {'error': {'type': 'billing_error', 'message': 'x'}}),
          isA<AiInsufficientCreditsError>());
      expect(
          await run(403, {'error': {'type': 'permission_error', 'message': 'x'}}),
          isA<AiModelUnavailableError>());
      expect(
          await run(429, {'error': {'type': 'rate_limit_error', 'message': 'x'}}),
          isA<AiRateLimitError>());
      expect(
          await run(529, {'error': {'type': 'overloaded_error', 'message': 'x'}}),
          isA<AiServiceUnavailableError>());
    });

    test('refusal and max_tokens', () async {
      Future<AiService> withStop(String stop) => service(
          MockClient((r) async => jsonResponse({
                'stop_reason': stop,
                'content': [
                  {'type': 'text', 'text': '{'}
                ],
              })),
          'anthropic');
      expect(await failure(await withStop('refusal')), isA<AiRefusedError>());
      expect(await failure(await withStop('max_tokens')), isA<AiTruncatedError>());
    });

    test('model list with capabilities and paging', () async {
      var calls = 0;
      final ai = await service(MockClient((r) async {
        calls++;
        expect(r.headers['x-api-key'], _keys['anthropic']);
        return jsonResponse(calls == 1
            ? {
                'data': [
                  {
                    'id': 'claude-a',
                    'display_name': 'Claude A',
                    'max_input_tokens': 200000,
                    'max_tokens': 64000,
                    'capabilities': {
                      'image_input': {'supported': true},
                      'structured_outputs': {'supported': false},
                    },
                  }
                ],
                'has_more': true,
                'last_id': 'claude-a',
              }
            : {
                'data': [
                  {'id': 'claude-b', 'display_name': 'Claude B'}
                ],
                'has_more': false,
              });
      }), 'anthropic');
      final models = await ai.refreshModels('anthropic');
      expect(models.map((m) => m.id), ['claude-a', 'claude-b']);
      final a = models.first;
      expect(a.contextWindow, 200000);
      expect(a.maxOutput, 64000);
      expect(a.capabilities, contains(AiCapability.vision));
      expect(a.capabilities, isNot(contains(AiCapability.structuredOutput)));
      expect(models.last.capabilities, contains(AiCapability.structuredOutput));
    });

    test('streaming yields text deltas', () async {
      final ai = await service(
          MockClient.streaming((r, b) async => http.StreamedResponse(
              Stream.value(utf8.encode(
                  'event: content_block_delta\ndata: {"type":"content_block_delta","delta":{"type":"text_delta","text":"Hel"}}\n\n'
                  'data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"lo"}}\n\n'
                  'data: {"type":"message_stop"}\n\n')),
              200)),
          'anthropic');
      final out = await ai
          .stream(AiFeature.chapterFinding,
              const AiRequest(messages: [AiMessage.user('x')]))
          .join();
      expect(out, 'Hello');
    });
  });

  group('OpenAI', () {
    test('chat request: Bearer auth, strict schema, max_completion_tokens',
        () async {
      late http.Request req;
      final ai = await service(MockClient((r) async {
        req = r;
        return jsonResponse(chat('{"a":2}'));
      }), 'openai');
      final r = await ai.generate(AiFeature.chapterFinding, json1());
      expect(r.jsonObject(), {'a': 2});
      expect(req.url.toString(), 'https://api.openai.com/v1/chat/completions');
      expect(req.headers['authorization'], 'Bearer ${_keys['openai']}');
      final b = body(req);
      expect(b['model'], 'gpt-4.1-mini');
      expect(b['max_completion_tokens'], 500);
      expect(b.containsKey('max_tokens'), isFalse);
      expect(b['response_format']['type'], 'json_schema');
      expect(b['response_format']['json_schema']['strict'], true);
      expect(b['messages'][0], {'role': 'system', 'content': 'Be brief.'});
      expect(r.outputTokens, 3);
    });

    test('images become image_url data URLs', () async {
      late Map b;
      final ai = await service(MockClient((r) async {
        b = body(r);
        return jsonResponse(chat('{"a":1}'));
      }), 'openai');
      await ai.generate(AiFeature.pageOcr, json1(images: true));
      final parts = b['messages'][1]['content'] as List;
      expect(parts[1]['image_url']['url'], startsWith('data:image/png;base64,'));
    });

    test('reasoning models get token headroom and low effort', () async {
      late Map b;
      final ai = await service(MockClient((r) async {
        b = body(r);
        return jsonResponse(chat('{"a":1}'));
      }), 'openai', model: 'gpt-5');
      await ai.generate(
          AiFeature.chapterFinding,
          const AiRequest(
              messages: [AiMessage.user('x')], maxTokens: 1000, lowEffort: true));
      expect(b['max_completion_tokens'], 4000);
      expect(b['reasoning_effort'], 'low');
    });

    test('web search goes through the Responses API', () async {
      late http.Request req;
      final ai = await service(MockClient((r) async {
        req = r;
        return jsonResponse({
          'model': 'gpt-4.1',
          'output': [
            {'type': 'web_search_call'},
            {
              'type': 'message',
              'content': [
                {'type': 'output_text', 'text': '{"results":[]}'}
              ],
            }
          ],
        });
      }), 'openai');
      final r = await ai.generate(
          AiFeature.webSearch,
          const AiRequest(
              system: 'S', messages: [AiMessage.user('q')], webSearch: true));
      expect(r.text, '{"results":[]}');
      expect(req.url.path, '/v1/responses');
      expect(body(req)['tools'][0]['type'], 'web_search');
      expect(body(req)['instructions'], 'S');
    });

    test('errors', () async {
      Future<AiError> run(int status, Object b) async => failure(
          await service(MockClient((r) async => jsonResponse(b, status)), 'openai'));

      expect(
          await run(401, {
            'error': {'message': 'Incorrect API key', 'code': 'invalid_api_key'}
          }),
          isA<AiInvalidKeyError>());
      // OpenAI reports an empty balance as 429 insufficient_quota.
      expect(
          await run(429, {
            'error': {
              'message': 'You exceeded your current quota',
              'code': 'insufficient_quota'
            }
          }),
          isA<AiInsufficientCreditsError>());
      expect(
          await run(429, {
            'error': {'message': 'Rate limit reached', 'code': 'rate_limit_exceeded'}
          }),
          isA<AiRateLimitError>());
      expect(
          await run(404, {
            'error': {'message': 'm', 'code': 'model_not_found'}
          }),
          isA<AiModelUnavailableError>());
      expect(await run(503, {'error': {'message': 'm'}}),
          isA<AiServiceUnavailableError>());
    });

    test('content filter, refusal, truncation, nonsense', () async {
      Future<AiError> run(Map response) async => failure(await service(
          MockClient((r) async => jsonResponse(response)), 'openai'));

      expect(await run(chat('x', finish: 'length')), isA<AiTruncatedError>());
      expect(await run(chat('x', finish: 'content_filter')),
          isA<AiRefusedError>());
      expect(
          await run({
            'choices': [
              {
                'message': {'content': null, 'refusal': 'No.'},
                'finish_reason': 'stop'
              }
            ]
          }),
          isA<AiRefusedError>());
      expect(await run({'oops': 1}), isA<AiMalformedResponseError>());
    });

    test('model list is filtered to chat models, capabilities derived', () async {
      final ai = await service(MockClient((r) async {
        expect(r.url.path, '/v1/models');
        return jsonResponse({
          'data': [
            {'id': 'gpt-4.1'},
            {'id': 'gpt-3.5-turbo'},
            {'id': 'text-embedding-3-small'},
            {'id': 'whisper-1'},
            {'id': 'gpt-4o-realtime-preview'},
            {'id': 'o3-mini'},
          ]
        });
      }), 'openai');
      final models = await ai.refreshModels('openai');
      expect(models.map((m) => m.id), ['gpt-3.5-turbo', 'gpt-4.1', 'o3-mini']);
      final byId = {for (final m in models) m.id: m};
      expect(
          byId['gpt-4.1']!.capabilities,
          containsAll([
            AiCapability.vision,
            AiCapability.strictSchema,
            AiCapability.webSearch
          ]));
      expect(byId['gpt-3.5-turbo']!.capabilities,
          isNot(contains(AiCapability.vision)));
      expect(byId['gpt-3.5-turbo']!.capabilities,
          isNot(contains(AiCapability.strictSchema)));
      expect(byId['o3-mini']!.capabilities, isNot(contains(AiCapability.vision)));
    });

    test('streaming', () async {
      late Map b;
      final ai = await service(
          MockClient.streaming((r, bytes) async {
            b = jsonDecode(utf8.decode(await bytes.toBytes())) as Map;
            return http.StreamedResponse(
                Stream.value(utf8.encode(
                    'data: {"choices":[{"delta":{"content":"A"}}]}\n\n'
                    'data: {"choices":[{"delta":{"content":"B"}}]}\n\n'
                    'data: [DONE]\n\n')),
                200);
          }),
          'openai');
      final out = await ai
          .stream(AiFeature.chapterFinding,
              const AiRequest(messages: [AiMessage.user('x')]))
          .join();
      expect(out, 'AB');
      expect(b['stream'], true);
    });
  });

  group('Gemini', () {
    Map reply(String text, {String finish = 'STOP'}) => {
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'thinking...', 'thought': true},
                  {'text': text},
                ]
              },
              'finishReason': finish,
            }
          ],
          'usageMetadata': {'promptTokenCount': 4, 'candidatesTokenCount': 2},
          'modelVersion': 'gemini-2.5-flash',
        };

    test('request: key in header only, model in path, schema, inline image',
        () async {
      late http.Request req;
      final ai = await service(MockClient((r) async {
        req = r;
        return jsonResponse(reply('{"a":3}'));
      }), 'gemini');
      final r = await ai.generate(AiFeature.pageOcr, json1(images: true));
      expect(r.jsonObject(), {'a': 3}); // thought part skipped
      expect(req.url.path, '/v1beta/models/gemini-2.5-flash:generateContent');
      expect(req.headers['x-goog-api-key'], _keys['gemini']);
      expect(req.url.toString(), isNot(contains(_keys['gemini']!)));
      final b = body(req);
      expect(b['systemInstruction']['parts'][0]['text'], 'Be brief.');
      expect(b['generationConfig']['responseJsonSchema'], _schema);
      expect(b['generationConfig']['responseMimeType'], 'application/json');
      // Thinking models: the output budget gets headroom.
      expect(
          b['generationConfig']['maxOutputTokens'], greaterThanOrEqualTo(4096));
      final parts = b['contents'][0]['parts'] as List;
      expect(parts.first['inlineData']['mimeType'], 'image/png');
      expect(r.inputTokens, 4);
    });

    test('web search uses google_search; cannot be combined with JSON', () async {
      late Map b;
      final ai = await service(MockClient((r) async {
        b = body(r);
        return jsonResponse(reply('{"results":[]}'));
      }), 'gemini');
      await ai.generate(AiFeature.webSearch,
          const AiRequest(messages: [AiMessage.user('q')], webSearch: true));
      expect(b['tools'][0], {'google_search': {}});
      await expectLater(
          ai.generate(
              AiFeature.webSearch,
              const AiRequest(
                  messages: [AiMessage.user('q')],
                  webSearch: true,
                  jsonSchema: _schema)),
          throwsA(isA<AiUnsupportedError>()));
    });

    test('errors, including the 400 "API key not valid"', () async {
      Future<AiError> run(int status, Object b) async => failure(
          await service(MockClient((r) async => jsonResponse(b, status)), 'gemini'));

      expect(
          await run(400, {
            'error': {
              'message': 'API key not valid. Please pass a valid API key.',
              'status': 'INVALID_ARGUMENT'
            }
          }),
          isA<AiInvalidKeyError>());
      expect(await run(404, {'error': {'message': 'm', 'status': 'NOT_FOUND'}}),
          isA<AiModelUnavailableError>());
      expect(
          await run(429, {
            'error': {'message': 'quota', 'status': 'RESOURCE_EXHAUSTED'}
          }),
          isA<AiRateLimitError>());
      expect(await run(503, {'error': {'message': 'm', 'status': 'UNAVAILABLE'}}),
          isA<AiServiceUnavailableError>());
    });

    test('safety stop and truncation', () async {
      Future<AiError> run(Map r) async =>
          failure(await service(MockClient((_) async => jsonResponse(r)), 'gemini'));

      expect(await run(reply('x', finish: 'SAFETY')), isA<AiRefusedError>());
      expect(await run(reply('x', finish: 'MAX_TOKENS')), isA<AiTruncatedError>());
      expect(
          await run({
            'promptFeedback': {'blockReason': 'SAFETY'}
          }),
          isA<AiRefusedError>());
    });

    test('model list: only generateContent models, with limits', () async {
      final ai = await service(MockClient((r) async {
        expect(r.url.path, '/v1beta/models');
        return jsonResponse({
          'models': [
            {
              'name': 'models/gemini-2.5-flash',
              'displayName': 'Gemini 2.5 Flash',
              'inputTokenLimit': 1048576,
              'outputTokenLimit': 65536,
              'supportedGenerationMethods': ['generateContent'],
            },
            {
              'name': 'models/text-embedding-004',
              'supportedGenerationMethods': ['embedContent'],
            },
          ]
        });
      }), 'gemini');
      final models = await ai.refreshModels('gemini');
      expect(models.single.id, 'gemini-2.5-flash');
      expect(models.single.contextWindow, 1048576);
      expect(models.single.maxOutput, 65536);
      expect(models.single.summary, contains('1M context'));
    });

    test('streaming via SSE', () async {
      late Uri url;
      final ai = await service(
          MockClient.streaming((r, bytes) async {
            url = r.url;
            return http.StreamedResponse(
                Stream.value(utf8.encode(
                    'data: {"candidates":[{"content":{"parts":[{"text":"x"}]}}]}\n\n'
                    'data: {"candidates":[{"content":{"parts":[{"text":"y"}]}}]}\n\n')),
                200);
          }),
          'gemini');
      expect(
          await ai
              .stream(AiFeature.chapterFinding,
                  const AiRequest(messages: [AiMessage.user('x')]))
              .join(),
          'xy');
      expect(url.path, endsWith(':streamGenerateContent'));
      expect(url.queryParameters['alt'], 'sse');
    });
  });

  group('DeepSeek', () {
    test('JSON mode with the schema in the prompt, max_tokens, Bearer',
        () async {
      late http.Request req;
      final ai = await service(MockClient((r) async {
        req = r;
        return jsonResponse(chat('```json\n{"a":4}\n```'));
      }), 'deepseek');
      final r = await ai.generate(AiFeature.chapterFinding, json1());
      expect(r.jsonObject(), {'a': 4}); // code fence tolerated
      expect(req.url.toString(), 'https://api.deepseek.com/chat/completions');
      expect(req.headers['authorization'], 'Bearer ${_keys['deepseek']}');
      final b = body(req);
      expect(b['response_format'], {'type': 'json_object'});
      expect(b['max_tokens'], 500);
      expect(b['messages'][0]['content'], contains('JSON Schema'));
      expect(b['messages'][0]['content'], contains('"additionalProperties":false'));
    });

    test('does not claim vision or web search; 402 is out of balance', () async {
      final ai = await service(
          MockClient((r) async =>
              jsonResponse({'error': {'message': 'Insufficient Balance'}}, 402)),
          'deepseek');
      expect(ai.availability(AiFeature.pageOcr).ready, isFalse);
      expect(ai.availability(AiFeature.webSearch).ready, isFalse);
      expect(ai.availability(AiFeature.chapterFinding).ready, isTrue);
      expect(await failure(ai), isA<AiInsufficientCreditsError>());
    });

    test('max_tokens is clamped to the model output ceiling', () async {
      late Map b;
      final ai = await service(MockClient((r) async {
        b = body(r);
        return jsonResponse(chat('x'));
      }), 'deepseek');
      await ai.generate(AiFeature.chapterFinding,
          const AiRequest(messages: [AiMessage.user('x')], maxTokens: 50000));
      expect(b['max_tokens'], 8192);
    });
  });

  group('OpenRouter', () {
    test('request: Bearer, attribution, require_parameters, web plugin',
        () async {
      late http.Request req;
      late Map b;
      final ai = await service(MockClient((r) async {
        req = r;
        b = body(r);
        return jsonResponse(chat('{"a":5}'));
      }), 'openrouter');
      await ai.generate(AiFeature.chapterFinding, json1());
      expect(req.url.toString(), 'https://openrouter.ai/api/v1/chat/completions');
      expect(req.headers['authorization'], 'Bearer ${_keys['openrouter']}');
      expect(req.headers['x-title'], 'LN Audiobook');
      expect(b['provider'], {'require_parameters': true});
      await ai.generate(AiFeature.webSearch,
          const AiRequest(messages: [AiMessage.user('q')], webSearch: true));
      expect(b['plugins'][0]['id'], 'web');
    });

    test('model list gives real modalities and parameters; key check hits /key',
        () async {
      final paths = <String>[];
      final ai = await service(MockClient((r) async {
        paths.add(r.url.path);
        if (r.url.path.endsWith('/key')) {
          return jsonResponse({
            'data': {'label': 'x'}
          });
        }
        return jsonResponse({
          'data': [
            {
              'id': 'vendor/vision-model',
              'name': 'Vision Model',
              'context_length': 128000,
              'architecture': {
                'input_modalities': ['text', 'image'],
                'output_modalities': ['text']
              },
              'supported_parameters': ['structured_outputs', 'response_format'],
              'top_provider': {'max_completion_tokens': 16000},
            },
            {
              'id': 'vendor/text-model',
              'architecture': {
                'input_modalities': ['text'],
                'output_modalities': ['text']
              },
              'supported_parameters': ['response_format'],
            },
            {
              'id': 'vendor/image-gen',
              'architecture': {
                'input_modalities': ['text'],
                'output_modalities': ['image']
              },
            },
          ]
        });
      }), 'openrouter');
      final status = await ai.testConnection('openrouter');
      expect(status.state, AiAuthState.ok);
      expect(paths, contains('/api/v1/key'));
      final models = ai.cachedModels('openrouter');
      expect(models.map((m) => m.id), ['vendor/vision-model', 'vendor/text-model']);
      expect(models[0].capabilities,
          containsAll([AiCapability.vision, AiCapability.strictSchema]));
      expect(models[0].maxOutput, 16000);
      expect(models[1].capabilities, isNot(contains(AiCapability.vision)));
      expect(models[1].capabilities, isNot(contains(AiCapability.strictSchema)));
      expect(models[1].capabilities, contains(AiCapability.structuredOutput));
    });

    test('402 credits, 404 model, 401 key, error inside a 200 body', () async {
      Future<AiError> run(int status, Object b) async => failure(await service(
          MockClient((r) async => jsonResponse(b, status)), 'openrouter'));

      expect(
          await run(402, {
            'error': {'message': 'Insufficient credits', 'code': 402}
          }),
          isA<AiInsufficientCreditsError>());
      expect(
          await run(404, {
            'error': {'message': 'No endpoints found', 'code': 404}
          }),
          isA<AiModelUnavailableError>());
      expect(
          await run(401, {
            'error': {'message': 'No auth credentials found', 'code': 401}
          }),
          isA<AiInvalidKeyError>());
      expect(
          await run(200, {
            'error': {'message': 'Provider returned error', 'code': 429}
          }),
          isA<AiRateLimitError>());
    });
  });

  group('Groq', () {
    test('max_completion_tokens and JSON mode on Llama 3.3', () async {
      late http.Request req;
      late Map b;
      final ai = await service(MockClient((r) async {
        req = r;
        b = body(r);
        return jsonResponse(chat('{"a":6}'));
      }), 'groq');
      await ai.generate(AiFeature.chapterFinding, json1());
      expect(req.url.toString(), 'https://api.groq.com/openai/v1/chat/completions');
      expect(req.headers['authorization'], 'Bearer ${_keys['groq']}');
      expect(b['max_completion_tokens'], 500);
      expect(b['response_format'], {'type': 'json_object'});
    });

    test('enforced schema only where supported; vision only on Llama 4',
        () async {
      late Map b;
      final ai = await service(MockClient((r) async {
        b = body(r);
        return jsonResponse(chat('{"a":1}'));
      }), 'groq', model: 'openai/gpt-oss-120b');
      await ai.generate(AiFeature.chapterFinding, json1());
      expect(b['response_format']['type'], 'json_schema');
      expect(ai.availability(AiFeature.pageOcr).ready, isFalse);

      final vision = await service(
          MockClient((r) async => jsonResponse({})), 'groq',
          model: 'meta-llama/llama-4-scout-17b-16e-instruct');
      expect(vision.availability(AiFeature.pageOcr).ready, isTrue);
      expect(vision.maxImageBytes(AiFeature.pageOcr), 3 * 1024 * 1024);
    });

    test('model list: real limits, speech and guard models dropped', () async {
      final ai = await service(
          MockClient((r) async => jsonResponse({
                'data': [
                  {
                    'id': 'llama-3.3-70b-versatile',
                    'context_window': 131072,
                    'max_completion_tokens': 32768,
                    'active': true
                  },
                  {'id': 'whisper-large-v3', 'context_window': 448},
                  {'id': 'meta-llama/llama-guard-4-12b'},
                ]
              })),
          'groq');
      final models = await ai.refreshModels('groq');
      expect(models.single.id, 'llama-3.3-70b-versatile');
      expect(models.single.contextWindow, 131072);
      expect(models.single.maxOutput, 32768);
    });

    test('413 is a too-large request, not a key problem', () async {
      final ai = await service(
          MockClient((r) async =>
              jsonResponse({'error': {'message': 'Request too large'}}, 413)),
          'groq');
      expect(await failure(ai), isA<AiRequestError>());
    });
  });

  group('Mistral', () {
    test('request: enforced schema, max_tokens, Bearer', () async {
      late http.Request req;
      late Map b;
      final ai = await service(MockClient((r) async {
        req = r;
        b = body(r);
        return jsonResponse(chat('{"a":7}'));
      }), 'mistral');
      await ai.generate(AiFeature.chapterFinding, json1());
      expect(req.url.toString(), 'https://api.mistral.ai/v1/chat/completions');
      expect(req.headers['authorization'], 'Bearer ${_keys['mistral']}');
      expect(b['max_tokens'], 500);
      expect(b['response_format']['type'], 'json_schema');
    });

    test('model list states vision and context; no web search', () async {
      final ai = await service(
          MockClient((r) async => jsonResponse({
                'data': [
                  {
                    'id': 'mistral-small-latest',
                    'name': 'Mistral Small',
                    'max_context_length': 131072,
                    'capabilities': {'completion_chat': true, 'vision': true},
                  },
                  {
                    'id': 'ministral-8b',
                    'max_context_length': 131072,
                    'capabilities': {'completion_chat': true, 'vision': false},
                  },
                  {
                    'id': 'mistral-embed',
                    'capabilities': {'completion_chat': false},
                  },
                ]
              })),
          'mistral');
      final models = await ai.refreshModels('mistral');
      expect(models.map((m) => m.id), ['mistral-small-latest', 'ministral-8b']);
      expect(models[0].capabilities, contains(AiCapability.vision));
      expect(models[1].capabilities, isNot(contains(AiCapability.vision)));
      expect(ai.availability(AiFeature.webSearch).ready, isFalse);
    });

    test('401 with a {message} body', () async {
      final ai = await service(
          MockClient((r) async => jsonResponse({'message': 'Unauthorized'}, 401)),
          'mistral');
      expect(await failure(ai), isA<AiInvalidKeyError>());
    });
  });

  group('shared behaviour', () {
    test('transient failures are retried once; auth failures are not', () async {
      var calls = 0;
      final ai = await service(MockClient((r) async {
        calls++;
        return calls == 1
            ? jsonResponse({'error': {'message': 'busy'}}, 503)
            : jsonResponse(chat('ok'));
      }), 'openai');
      final r = await ai.generate(AiFeature.chapterFinding,
          const AiRequest(messages: [AiMessage.user('x')]));
      expect(r.text, 'ok');
      expect(calls, 2);

      calls = 0;
      final bad = await service(MockClient((r) async {
        calls++;
        return jsonResponse({'error': {'message': 'no'}}, 401);
      }), 'openai');
      expect(
          await failure(
              bad, const AiRequest(messages: [AiMessage.user('x')])),
          isA<AiInvalidKeyError>());
      expect(calls, 1);
    });

    test('network failure becomes AiNetworkError after the retry', () async {
      var calls = 0;
      final ai = await service(MockClient((r) async {
        calls++;
        throw http.ClientException('connection reset');
      }), 'openai');
      expect(
          await failure(ai, const AiRequest(messages: [AiMessage.user('x')])),
          isA<AiNetworkError>());
      expect(calls, 2);
    });

    test('a non-JSON success body is a malformed-response error', () async {
      final ai = await service(
          MockClient((r) async => http.Response('<html>oops</html>', 200)),
          'openai');
      expect(await failure(ai), isA<AiMalformedResponseError>());
    });

    test('jsonObject rejects replies that are not JSON objects', () {
      const r = AiResponse(text: 'sorry, no', providerName: 'X', model: 'm');
      expect(r.jsonObject, throwsA(isA<AiMalformedResponseError>()));
      const ok = AiResponse(
          text: 'Here: {"a": 1} done', providerName: 'X', model: 'm');
      expect(ok.jsonObject(), {'a': 1});
    });

    test('every error has readable text naming the provider', () {
      final errors = <AiError>[
        const AiInvalidKeyError('P'),
        const AiInsufficientCreditsError('P'),
        const AiRateLimitError('P'),
        const AiServiceUnavailableError('P'),
        const AiModelUnavailableError('P', 'm1'),
        const AiNetworkError('P', 'timeout'),
        const AiMalformedResponseError('P'),
        const AiRefusedError('P'),
        const AiTruncatedError('P'),
        const AiRequestError('P', 400, 'bad'),
      ];
      for (final e in errors) {
        expect(e.toString(), contains('P'));
        expect(e.toString(), isNot(contains('Instance of')));
      }
      expect(const AiRateLimitError('P').transient, isTrue);
      expect(const AiInvalidKeyError('P').transient, isFalse);
    });
  });
}
