/// The providers the app knows. Adding one: write an adapter, add it here.
/// No feature, screen or the service changes.
library;

import 'ai_provider.dart';
import 'providers/anthropic.dart';
import 'providers/deepseek.dart';
import 'providers/gemini.dart';
import 'providers/groq.dart';
import 'providers/mistral.dart';
import 'providers/openai.dart';
import 'providers/openrouter.dart';

const defaultProviderId = 'anthropic';

List<AiProvider> builtInProviders() => const [
      AnthropicProvider(),
      OpenAiProvider(),
      GeminiProvider(),
      DeepSeekProvider(),
      OpenRouterProvider(),
      GroqProvider(),
      MistralProvider(),
    ];
