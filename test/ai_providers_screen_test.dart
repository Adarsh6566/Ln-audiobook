// The AI Providers screen: renders, shows a saved key only masked, and never
// shows the full key (not even while the field is revealed).
import 'dart:io';

import 'package:audiobook/ai/ai_service.dart';
import 'package:audiobook/ai/key_store.dart';
import 'package:audiobook/ai/registry.dart';
import 'package:audiobook/services/settings.dart';
import 'package:audiobook/ui/ai_providers_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _key = 'sk-ant-api03-WHOLEKEYWHOLEKEY-4d2c';

void main() {
  testWidgets('shows providers, a masked key, never the full key',
      (tester) async {
    final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('ai_screen')))!;
    addTearDown(() => dir.deleteSync(recursive: true));
    final keys = AiKeyStore(
        MemoryKeyBackend({'anthropic_api_key': _key}), builtInProviders());
    final settings = (await tester.runAsync(() => Settings.load(dir, aiKeys: keys)))!;
    final ai = AiService(
        keys: keys,
        config: () => settings.ai,
        client: MockClient((r) async => http.Response('{}', 200)));

    tester.view.physicalSize = const Size(900, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        home: AiProvidersScreen(settings: settings, ai: ai)));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('AI Providers'), findsOneWidget);
    expect(find.text('What gets sent'), findsOneWidget);
    for (final name in [
      'Claude (Anthropic)', 'OpenAI', 'Google Gemini', 'DeepSeek',
      'OpenRouter', 'Groq', 'Mistral'
    ]) {
      expect(find.text(name), findsOneWidget);
    }

    // Active provider card is open: masked key in the status and helper text.
    expect(find.textContaining('••••4d2c'), findsWidgets);

    // Reveal the (empty) input field: still no sign of the saved key.
    await tester.tap(find.byIcon(Icons.visibility).first);
    await tester.pump();
    final allText = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
        .join('\n');
    expect(allText, isNot(contains('WHOLEKEY')));
    expect(allText, isNot(contains(_key)));
    final fields = tester.widgetList<TextField>(find.byType(TextField));
    for (final f in fields) {
      expect(f.controller?.text ?? '', isNot(contains('WHOLEKEY')));
    }
    expect(find.text('Replace key'), findsOneWidget);
    expect(find.text('Test connection'), findsOneWidget);
  });
}
