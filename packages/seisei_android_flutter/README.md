# seisei_android_flutter

Flutter plugin for [`seisei_android`](../seisei_android): runs Gemini Nano on
Android through the ML Kit GenAI Prompt API
(`com.google.mlkit:genai-prompt:1.0.0`). Android only; other platforms report
`android_unsupported_os`.

Requirements: Android API 26+, a device that ships Gemini Nano with the
AICore system app (emulators are not supported), and the app in the
foreground while it runs inference.

<!-- readme-snippet: check -->
```dart
import 'package:seisei/seisei.dart';
import 'package:seisei_android_flutter/seisei_android_flutter.dart';

final provider = GeminiNanoProvider(
  backend: MethodChannelGeminiNanoBackend(),
);

Future<String> reply(String prompt) async {
  final response = await SeiseiClient(provider: provider).generate(
    GenerationRequest<String>(prompt: prompt, decode: (raw) => raw! as String),
  );
  return response.value;
}
```

The plugin keeps one ML Kit `GenerativeModel` per preference and release
stage, and cancelling a stream subscription cancels its native job.
