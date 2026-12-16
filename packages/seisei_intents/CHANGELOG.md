## Unreleased

- **Breaking:** wire decoders (`AppActionDefinition.fromJson`,
  `AppEntityQueryInvocation.fromJson`) throw kiso's `DecodeException`, with
  a JSON Pointer to the bad field.
- **Breaking:** the Dart SDK lower bound is now `3.11.0`, the floor of the
  shared `kiso` package.
- **Breaking:** `AppActionBridge.toolDefinitions()` and `toolHandlers()` are
  replaced by `tools()`, which returns typed Seisei `Tool`s for
  `SeiseiClient.run`.
- Add `AppActionDefinition.effect`. A missing `effect` on the wire means
  `write`; an unknown one fails decoding.

## 0.3.0-dev.0

`0.2.0-dev.0` was never published, so this is the first release with the
changes listed under it too.

- Raise the Flutter lower bound to `3.35.0`, the oldest release that ships
  the Dart `3.9` the package needs; CI now tests that minimum.
  ([#34](https://github.com/devaryakjha/seisei/issues/34))
- **Breaking:** this package is pure Dart again. `SeiseiFlutterIntentsRuntime`
  and the iOS and macOS plugin (`SeiseiFlutterIntentsEngineHost`) move to
  the new `seisei_intents_flutter` package; add it and import
  `package:seisei_intents_flutter/seisei_intents_flutter.dart`. Native hosts
  import the Swift module `seisei_intents_flutter`.
- **Breaking:** `AppActionDefinition.fromJson` throws a `DecodeException`
  for an unknown `exposure` instead of widening it to `toolAndPlatform`; a
  missing `exposure` still means `toolAndPlatform`.
  `AppEntityQueryInvocation.fromJson` throws a `DecodeException` instead of
  an `ArgumentError` for an unknown `mode`.
- Add `AppActionBridge.toolDefinitions()` and `toolHandlers()`, which turn
  tool-callable app actions into tools and `SeiseiClient.runTools`
  handlers. ([#25](https://github.com/devaryakjha/seisei/issues/25))

## 0.2.0-dev.0

- Merge `seisei_flutter_intents` into this package. It is now a Flutter
  plugin for iOS and macOS, and `SeiseiFlutterIntentsRuntime` and
  `SeiseiFlutterIntentsEngineHost` ship here with unchanged names. Native hosts
  import the Swift module `seisei_intents` instead of `seisei_flutter_intents`;
  the method channel name is unchanged.
- Add `package:seisei_intents/codegen.dart`, a Flutter-free library for the
  action contracts and App Intents source generator. The
  `generate_apple_intents` executable uses it and still runs on the Dart VM.
- Move to the shared Seisei package version.

## 0.1.0-dev.9

- Add generated Apple App Intent support for integer, number, and boolean
  array JSON schema parameters.

## 0.1.0-dev.8

- Add generated Apple App Intent support for string array JSON schema
  parameters.

## 0.1.0-dev.7

- Add JSON round-trips for app action definitions, invocations, and results.
- Add generic host-backed app entity query invocation and resolution contracts.

## 0.1.0-dev.6

- Add generated host-backed Apple `AppEntity` query source for string entity
  parameters using `x-seisei-app-intent-query: host`.

## 0.1.0-dev.5

- Add opt-in generated Apple `AppEntity` support for static string-backed
  entity parameters.

## 0.1.0-dev.4

- Generate App Intent wrappers with executor-injection initializers,
  unconfigured executor fallbacks, and testable `seiseiInvocation()` helpers.

## 0.1.0-dev.3

- Add generated Apple `AppEnum` support for string enum JSON schema
  parameters.

## 0.1.0-dev.2

- Add manifest-driven Apple App Intent Swift source generation and the
  `generate_apple_intents` executable.

## 0.1.0-dev.1

- Add Dart-side Apple App Intent Swift source generation from scalar
  `AppActionDefinition` JSON schemas.

## 0.1.0-dev.0

- Add generic app action definitions, invocation mapping, bridge interface, and fake bridge for tests.
