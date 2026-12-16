# AGENTS.md

Guidance for coding agents working in this repository.

## Workspace

Seisei is a Dart pub workspace (root `pubspec.yaml`) of Dart and Flutter
packages for typed AI contracts in Flutter apps:

- `packages/seisei`: core API, `SeiseiClient`, provider contracts, tools,
  runs, provider routing (pure Dart). Schemas, value patches, envelopes and
  `DecodeException` come from the shared `kiso` package, which
  `package:seisei/seisei.dart` re-exports
- `packages/seisei_test`: deterministic fakes and test utilities (pure Dart)
- `packages/seisei_openai`: OpenAI-compatible HTTP provider (pure Dart; tests
  use a local fake server, never the network)
- `packages/seisei_generator`: `build_runner` generator for `@GenerateSchema`
  classes (pure Dart). Its `test/models/*.g.dart` fixtures are committed; run
  `dart run build_runner build` in that package after changing the generator
  or the fixtures, and the golden test fails until they match
- `packages/seisei_apple`: Apple Foundation Models provider (pure Dart)
- `packages/seisei_apple_flutter`: the iOS/macOS Flutter plugin and
  method-channel backend for `seisei_apple`, with the `SeiseiAppleCore`
  Swift package in `darwin/seisei_apple_flutter`
- `packages/seisei_android`: Gemini Nano provider and backend interface
  (pure Dart); `packages/seisei_android_flutter` is its Android plugin (ML
  Kit GenAI Prompt API, Kotlin)
- `packages/seisei_intents`: app-action contracts, tool mapping and App Intent
  codegen, including the `generate_apple_intents` CLI (pure Dart)
- `packages/seisei_intents_flutter`: the Flutter App Intents runtime bridge
  and iOS/macOS plugin
- `packages/seisei_tagflow`: model output as tagflow documents (pure
  Dart): `run.markdownDocument()`, `TagflowOutput` (block schema, request,
  decode under a `ContentPolicy`) and `TagflowOutputStream` for streamed
  structured output. Depends on `tagflow` by git, so it is
  `publish_to: none` until tagflow is on pub.dev
- `packages/seisei_apple_intents`: `SeiseiAppleIntents` Swift package
- `packages/discontinued/*`: final releases of the retired `seisei_schema`,
  `seisei_router`, `seisei_flutter_intents` and `seisei_ui` packages, and the
  retired, never-published `seisei_flutter` (outside the workspace, not
  analyzed; replaced by `seisei_tagflow` + `tagflow_flutter`); do not add
  code here
- `examples/basic_cli`: offline CLI example
- `examples/chat`: Flutter chat example (`seisei_tagflow` streaming and
  `TagflowView`, structured card, App Intent action); its widget tests run in `tool/validate.dart`

Specs live in `docs/specs/`, architecture notes in `docs/architecture/`.

## Toolchain

- Flutter is pinned in `.fvmrc` (shared with Tagflow); CI reads the same file.
  Use `fvm` or install that exact version.
- Dart SDK constraint for every package is `>=3.14.0 <4.0.0`, and
  `flutter: ">=3.50.0"` for Flutter packages. Flutter 3.50 (Dart 3.14) is
  the floor for the whole Canvas stack.
- Every package shares one version; bump them together.
- Lints come from `very_good_analysis` (same set as Tagflow) via the root
  `analysis_options.yaml`.

## Validation

Run the full gate from the repo root before pushing:

```sh
dart tool/validate.dart
```

It runs `flutter pub get`, `dart format --set-exit-if-changed .`,
`dart analyze --fatal-infos`, `tool/check_readme_snippets.dart` (which
compiles every README Dart block marked `<!-- readme-snippet: check -->`),
every package's tests, the CLI example, and on macOS `swift test` for
`SeiseiAppleIntents` and the `seisei_apple_flutter` bridge core.

The SDK floor is Dart 3.14 and Flutter 3.50 (the first Flutter with Dart
3.14.0). The `minimum-sdk` CI job analyzes and tests the published packages
on Flutter 3.50.0; raise the
pubspec bounds and that job together. Apple-only smoke flags
(`--local-afm`, `--local-pcc`, ...) and `--local-ollama` are local checks, not
CI gates.

## Working agreements

- Keep core packages provider-neutral. Apple, Flutter runtime, and renderer
  code belongs in the optional packages.
- `seisei` depends on `kiso` from pub.dev. To work against a local kiso
  checkout, put a git-ignored `pubspec_overrides.yaml` at the repo root that
  overrides `kiso` with a path (the same file can override `tagflow`). Other
  packages
  use kiso types through `package:seisei/seisei.dart`. Model output that
  fails its schema is a `SeiseiException` (`decodeFailed`); wire and log
  decoding throws kiso's `DecodeException`.
- Only `seisei_tagflow` and the chat example may depend on `tagflow` (and
  only the chat example on `tagflow_flutter`). Both come from git
  (karyalabs/tagflow, pinned to a commit) until tagflow is on pub.dev, and
  the root `pubspec.yaml` overrides `tagflow` to that commit because
  `tagflow_flutter` asks for a hosted one. Bump the commit in all three
  places together. To work against a local tagflow checkout, put a
  git-ignored `pubspec_overrides.yaml` at the repo root that overrides
  `tagflow` (and `tagflow_flutter`) with a path.
- `seisei` stays free of Flutter and renderer dependencies. So do
  `seisei_test`, `seisei_openai`, `seisei_apple`, `seisei_intents`,
  `seisei_generator` and `seisei_tagflow`; `tool/check_pure_dart.dart` (run by `validate.dart`)
  enforces it. Flutter plugin code for a provider or bridge goes in a
  `<name>_flutter` package next to the pure-Dart core.
- Prefer spec-driven changes: update or add a spec in `docs/specs/` for new
  behaviour.
- Use conventional commits, scoped when a scope fits, e.g. `feat(router): x`
  or `fix(apple): y`.
