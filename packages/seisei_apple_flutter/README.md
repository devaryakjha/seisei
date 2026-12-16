# seisei_apple_flutter

Flutter plugin for [`seisei_apple`](../seisei_apple/README.md) on iOS and
macOS. It ships the native Foundation Models bridge and
`MethodChannelAppleFoundationModelsBackend`, the backend you pass to
`AppleFoundationModelsProvider`.

`seisei_apple` stays pure Dart; this package holds everything that needs
Flutter.

## Getting started

Foundation Models needs iOS 26 or macOS 26 on a device with Apple
Intelligence turned on.

```sh
flutter pub add seisei:^0.3.0-dev.0 seisei_apple:^0.3.0-dev.0 \
  seisei_apple_flutter:^0.3.0-dev.0
```

<!-- readme-snippet: check -->
```dart
import 'package:seisei/seisei.dart';
import 'package:seisei_apple/seisei_apple.dart';
import 'package:seisei_apple_flutter/seisei_apple_flutter.dart';

final provider = AppleFoundationModelsProvider(
  backend: MethodChannelAppleFoundationModelsBackend(),
);

Future<String> greet() async {
  final response = await SeiseiClient(provider: provider).generate(
    GenerationRequest<String>(
      prompt: 'Reply with exactly: seisei-ok',
      privacyPolicy: PrivacyPolicy.onDeviceOnly,
      decode: (raw) => raw! as String,
    ),
  );
  return response.value;
}
```

To try the bridge in a fresh host, create an app and point it at this
workspace with path dependencies:

```sh
flutter create --platforms=macos /tmp/seisei_afm_host
```

```yaml
dependencies:
  seisei_apple:
    path: /path/to/your/seisei/packages/seisei_apple
  seisei_apple_flutter:
    path: /path/to/your/seisei/packages/seisei_apple_flutter
```

Then call the native bridge directly from `lib/main.dart`:

```dart
final backend = MethodChannelAppleFoundationModelsBackend();
final availability = await backend.availability();
final response = await backend.respond(
  const AppleFoundationModelsRequest(
    prompt: 'Reply with exactly: seisei-ok',
    mode: AppleFoundationModelsMode.system,
  ),
);
```

## What the bridge does

The native bridge is intentionally narrow. It checks system-model
availability and sends system-model prompts through
`FoundationModels.LanguageModelSession`, with the request's instructions,
temperature, output limit and schema. Streams share one Flutter event channel
and are told apart by request id, so several widgets can stream at once and
cancelling one leaves the others running. Native failures reach Dart as
`AppleFoundationModelsBackendException`, which the provider maps onto
`SeiseiException` codes; an unknown stream event type fails the stream with
a kiso `DecodeException` (a wire format mismatch).

The channels are `dev.jha.seisei/seisei_apple` and
`dev.jha.seisei/seisei_apple/stream`, unchanged from when the plugin lived in
`seisei_apple`.

## Native source and tests

The iOS and macOS plugin share one Swift source in `darwin/`. Bridge logic
that needs neither Flutter nor FoundationModels (argument parsing, error
codes, stream events, request and session bookkeeping) lives in the
`SeiseiAppleCore` target, which `swift test` checks in
`darwin/seisei_apple_flutter`. Dart tests use mocked method channels.
