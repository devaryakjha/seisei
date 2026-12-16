# Package consolidation

> **Update (seisei #58):** `seisei_flutter` was retired before it was
> published. `seisei_tagflow` returns as a pure-Dart bridge to the rebuilt
> tagflow, rendered with `tagflow_flutter`; see
> [specs/seisei-tagflow.md](specs/seisei-tagflow.md).

Seisei `0.2.0-dev.0` merges nine Dart packages into five and adds two new
ones, for seven published packages. Every package now shares one version, and every package uses the `very_good_analysis` lint set
(the same set as Tagflow).

## Layout

| Package | Contains | Was |
| --- | --- | --- |
| `seisei` | Core API, structured output schemas, provider routing | `seisei`, `seisei_schema`, `seisei_router` |
| `seisei_test` | Fake providers and test helpers | unchanged |
| `seisei_apple` | Apple Foundation Models provider (pure Dart) | unchanged |
| `seisei_apple_flutter` | Flutter plugin and method-channel backend for `seisei_apple` | split from `seisei_apple` |
| `seisei_intents` | App action contracts, App Intents codegen CLI (pure Dart) | `seisei_intents` |
| `seisei_intents_flutter` | Flutter runtime bridge and iOS/macOS plugin | `seisei_flutter_intents`, split from `seisei_intents` |
| `seisei_flutter` | UI block contracts with Tagflow as the default renderer | `seisei_ui`, `seisei_tagflow` |
| `seisei_openai` | OpenAI-compatible provider (OpenAI, Ollama, other compatible servers) | new |
| `seisei_generator` | Generates schemas and decoders from annotated classes | new |

## Migrating

Public class names did not change, so migrating is a dependency and import
change:

| Old import | New import |
| --- | --- |
| `package:seisei_schema/seisei_schema.dart` | `package:seisei/seisei.dart` |
| `package:seisei_router/seisei_router.dart` | `package:seisei/seisei.dart` |
| `package:seisei_flutter_intents/seisei_flutter_intents.dart` | `package:seisei_intents/seisei_intents.dart` and `package:seisei_intents_flutter/seisei_intents_flutter.dart` |
| `package:seisei_ui/seisei_ui.dart` | `package:seisei_flutter/seisei_flutter.dart` |
| `package:seisei_tagflow/seisei_tagflow.dart` | `package:seisei_flutter/seisei_flutter.dart` |

Other changes to note:

- `seisei_intents` and `seisei_apple` are pure Dart. Their Flutter plugin
  code lives in `seisei_intents_flutter` and `seisei_apple_flutter`, so
  command-line tools and servers can depend on the cores without Flutter.
- Native iOS and macOS hosts import the Swift module `seisei_intents_flutter`
  instead of `seisei_flutter_intents`. The Swift class names
  (`SeiseiFlutterIntentsPlugin`, `SeiseiFlutterIntentsEngineHost`) and the
  method channel `dev.jha.seisei/seisei_flutter_intents` are unchanged, so
  `SeiseiAppleIntents` and existing native callers keep working.
- `seisei_flutter` depends on Flutter and Tagflow. Apps that only need the
  block contracts on the plain Dart VM should stay on `seisei_ui`
  `0.1.0-dev.0` until a Flutter-free contracts library is split out.
- `SeiseiBlock.fromJson` and `SeiseiBlockAction.fromJson` are now factory
  constructors. Call sites are unchanged; only tear-offs of the old static
  methods need updating.

## Retired packages

`packages/discontinued/` holds a final `0.2.0-dev.0` release of each retired
package. Each one only re-exports its new home and marks the library
`@Deprecated`, so existing imports keep compiling with a migration warning.
No new code goes into these packages.

## Publishing (owner)

Release steps, including the publish order, are in
[releasing.md](releasing.md). The order is derived from the pubspec
dependencies by `dart tool/publish.dart --order`, so it includes every
package. After the first release that includes `packages/discontinued/`, mark
each retired package discontinued on pub.dev with its new home as the
replacement.
