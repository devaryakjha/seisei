# Seisei

Typed AI contracts for Flutter apps.

Seisei is an early experimental set of Dart and Flutter packages for adding AI
features to apps without hand-writing the same prompt handling, response
parsing, schema checks, test fakes, and platform glue each time.

The core packages stay provider-neutral. Apple Foundation Models, App Intents,
Flutter runtime bridges, and renderer adapters live in optional packages.

To try structured output without a model, run the
[offline example](examples/basic_cli/README.md). It asks for a summary,
checks that the reply has a `text` field of type `String` and decodes it
into a Dart object.

## Why

Flutter apps should be able to treat model output as app data, not loose text.
Seisei lets an app define the shape it expects in Dart, ask a model for that
shape, and reject the response if it does not validate.

It currently focuses on:

- typed structured generation and validation
- provider routing and capability checks
- deterministic test doubles
- Apple Foundation Models integration
- App Intents and tool-call bridges
- rich content output as tagflow documents, streamed or structured

## Getting started

Pick the provider you want and follow its package README; each one starts
with a "Getting started" section that ends in a working request:

- [`seisei`](packages/seisei/README.md): a typed, schema-checked reply from
  a local model in one file.
- [`seisei_openai`](packages/seisei_openai/README.md): OpenAI and any
  compatible server, including Ollama and LM Studio.
- [`seisei_anthropic`](packages/seisei_anthropic/README.md): Claude models
  through the Anthropic Messages API.
- [`seisei_apple`](packages/seisei_apple/README.md): Apple Foundation Models
  in a Flutter app on iOS and macOS, with
  [`seisei_apple_flutter`](packages/seisei_apple_flutter/README.md).
- [`seisei_tagflow`](packages/seisei_tagflow/README.md): streamed Markdown
  and structured output as tagflow documents, rendered with
  `tagflow_flutter`.
- [`seisei_test`](packages/seisei_test/README.md): scripted providers for
  tests.

For everything together in one app (streaming Markdown, structured cards and
an app action), run the [chat example](examples/chat/README.md).

## Current Packages

This workspace contains:

- `seisei`: shared Dart API, `SeiseiClient`, provider contracts, tools,
  responses, structured output schemas and validation, and provider routing
  with fallback, availability checks, and privacy modes
- `seisei_test`: deterministic mocks, fake streams, fixtures, and test utilities
- `seisei_generator`: `build_runner` generator that derives `ObjectSchema`
  definitions and typed decoders from `@GenerateSchema` classes
- `seisei_apple`: Apple Foundation Models provider boundary with an `fm` CLI
  backend for local development probes (pure Dart)
- `seisei_apple_flutter`: the iOS/macOS Flutter plugin and method-channel
  backend for `seisei_apple`
- `seisei_openai`: OpenAI-compatible chat completions provider (OpenAI, Azure
  OpenAI, OpenRouter, Ollama, LM Studio) with JSON-schema structured output,
  SSE streaming, and tool calls
- `seisei_anthropic`: Anthropic Messages API provider with structured
  output, SSE streaming, and tool calls
- `seisei_intents`: app-action contracts, tool-call mapping, fake bridges,
  and Apple App Intent source generation (pure Dart)
- `seisei_intents_flutter`: the Flutter method-channel runtime bridge and
  iOS/macOS plugin for App Intent action invocation and host-backed entity
  queries
- `seisei_tagflow`: model output as tagflow documents (pure Dart):
  streamed Markdown, a block schema for structured output, and streaming
  document patches, under a content policy. Render with `tagflow_flutter`.
  Not on pub.dev until tagflow is

All packages share one version.

`seisei_schema`, `seisei_router` and `seisei_flutter_intents` were merged into
the packages above; their final releases in `packages/discontinued/` only
re-export the new homes (see `docs/package-consolidation.md`). `seisei_ui`'s
final release has no API, and `seisei_flutter`, never published, is retired
in `packages/discontinued/`: both are replaced by `seisei_tagflow` with
`tagflow_flutter`.

Optional native support packages include:

- `SeiseiAppleIntents`: Swift package helpers for handwritten or generated-source App Intents, app-owned executor injection, method-channel wire payloads, and App Shortcut / package registration on Apple platforms

Future packages may include:

- Bridges to renderers other than tagflow.

## Examples

- [`examples/chat`](examples/chat): Flutter chat app that streams answers from
  any configured provider (offline demo, OpenAI-compatible, or Apple
  Foundation Models) and renders them with `seisei_tagflow` and
  `TagflowView`, plus a structured-output card rendered as a tagflow
  document and an App Intent action.
- [`examples/basic_cli`](examples/basic_cli): offline command-line example of
  typed structured generation.

## Development

The workspace includes Flutter packages, so full validation requires a Flutter
SDK even though `seisei`, `seisei_test`, `seisei_openai`, and
`seisei_generator` are pure Dart.

```sh
dart tool/validate.dart
```

The validation command runs dependency resolution, formatting, static analysis,
Dart package tests, Flutter plugin tests, the offline CLI example, and, on
macOS, `swift test` for `SeiseiAppleIntents`.

Local Apple Foundation Models smoke checks are available on macOS 27 machines that provide `/usr/bin/fm`:

```sh
dart tool/validate.dart --local-afm
```

These checks are local smoke tests, not CI gates. They call through the real
Seisei provider path where the host machine supports Apple Foundation Models.
See `packages/seisei_apple/README.md` for Apple-specific setup and PCC notes.

## Design Principles

- Dart-first API, native where it matters
- Typed outputs over unstructured strings
- Capability detection instead of OS assumptions
- On-device preference without cloud lock-in
- Testability as a first-class feature
- Privacy policies expressed in code

## Status

Seisei is alpha software. The repo has compilable package boundaries,
deterministic tests, schema-backed generation contracts, structured streaming
patches, Apple Foundation Models plumbing, App Intent source generation, a
Flutter App Intents runtime bridge, and a bridge to tagflow documents.

The project does not yet provide cloud providers, production RAG, broad renderer
integration, or a fully managed App Intents extension lifecycle. Host apps still
own trading, compliance, business logic, entitlements, and native target setup.
