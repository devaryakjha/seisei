# seisei_anthropic

Anthropic Messages API provider for
[Seisei](https://github.com/devaryakjha/seisei). It covers text, structured
output, streaming and tool calling with Claude models. It is pure Dart, so it
works on every platform Flutter and Dart run on.

## Usage

```sh
dart pub add seisei:^0.3.0-dev.0 seisei_anthropic:^0.3.0-dev.0
```

```dart
import 'package:seisei/seisei.dart';
import 'package:seisei_anthropic/seisei_anthropic.dart';

final provider = AnthropicProvider(
  model: 'claude-sonnet-5-5',
  // The user's own key, from your app's settings or secure storage.
  apiKey: userApiKey,
  retry: const AnthropicRetryPolicy(),
);
final client = SeiseiClient(provider: provider);

final reply = await client.generate(
  GenerationRequest<String>(
    prompt: 'Summarise this note in one line.',
    decode: (raw) => raw! as String,
    privacyPolicy: PrivacyPolicy.cloudAllowed,
  ),
);
```

Set `GenerationRequest.schema` for structured output: the provider sends it
as `output_config.format` and validates the reply against it. `stream`
yields text deltas, partial values for schema requests, and tool calls on the
final chunk.

## Notes

- **Cloud only.** Requests must use `PrivacyPolicy.cloudAllowed`; the
  provider never reports `ModelCapability.onDeviceInference`.
- **API key.** It is sent in the `x-api-key` header and never logged or put
  in an error message. A key compiled into an app can be extracted, so ship
  the user's own key or route through a backend you control (`baseUrl`).
- **Options.** `maxOutputTokens` maps to `max_tokens` (default 16000) and
  `stopSequences` to `stop_sequences`. `temperature` and `seed` are not sent:
  API version `2026-10-21` rejects sampling parameters.
- **Extra fields.** Put fields Seisei has no typed option for, such as
  `thinking` or `output_config.effort`, under
  `AnthropicProvider.requestOptionsMetadataKey` in the request metadata.
- **Tool loops.** The provider keeps the content of recent tool-calling
  replies, `thinking` blocks included, and sends it back unchanged when the
  conversation repeats those calls.
- **Errors.** HTTP 401/403 are `unauthorized`, 429 is a
  `RateLimitedException` with `retryAfter`, request timeouts are `timeout`,
  a `CancellationToken` gives `cancelled`, `stop_reason: refusal` is
  `refused`, and a reply cut off by `max_tokens` is `truncated`.
