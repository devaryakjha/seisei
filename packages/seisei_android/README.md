# seisei_android

Android on-device provider for Seisei: Gemini Nano through the
[ML Kit GenAI Prompt API](https://developers.google.com/ml-kit/genai/prompt/android/get-started).

This package is pure Dart. It holds `GeminiNanoProvider` and the
`GeminiNanoBackend` interface. In a Flutter app, add
`seisei_android_flutter` for the platform-channel backend.

- Provider id: `android_gemini_nano`. Inference stays on the device.
- Capabilities when available: structured generation, streaming, on-device
  inference and `seed`. No tools, conversations or stop sequences.
- Unavailable reasons are stable strings: `android_unsupported_os`,
  `gemini_nano_unsupported_device`, `gemini_nano_not_downloaded`,
  `gemini_nano_downloading` and `aicore_not_ready`. A downloadable model is
  reported unavailable; call `provider.download()` from your own UI.
- Structured output is best effort, always validated. Gemini Nano takes no
  runtime JSON schema, so the schema goes in the prompt, the reply is
  validated against the `ObjectSchema`, and one retry carries the errors. A
  second bad reply fails with `SeiseiErrorCode.decodeFailed`.
- `BUSY`, quota and background-use errors fail with
  `SeiseiErrorCode.providerUnavailable`, so a router can fall back.

<!-- readme-snippet: check -->
```dart
import 'package:seisei/seisei.dart';
import 'package:seisei_android/seisei_android.dart';

Future<String> summarise(GeminiNanoBackend backend, String note) async {
  final provider = GeminiNanoProvider(backend: backend);
  final availability = await provider.availability();
  if (availability.reason == GeminiNanoProvider.reasonNotDownloaded) {
    await provider.download().drain<void>();
  }
  final response = await SeiseiClient(provider: provider).generate(
    GenerationRequest<String>(
      prompt: 'Summarise in one line: $note',
      privacyPolicy: PrivacyPolicy.onDeviceOnly,
      decode: (raw) => raw! as String,
    ),
  );
  return response.value;
}
```
