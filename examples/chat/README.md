# Seisei chat example

A Flutter chat app that streams answers from a Seisei provider and renders
them with tagflow as they arrive, through `seisei_tagflow` and
`tagflow_flutter`.

| Streaming | Finished answer | Structured card |
| --- | --- | --- |
| ![Answer streaming in](doc/screenshots/streaming.png) | ![Finished Markdown answer](doc/screenshots/answer.png) | ![Task card rendered as a tagflow document](doc/screenshots/card.png) |

It shows three things:

- **Streaming Markdown.** `ChatController.ask` starts a `Run` of a
  `GenerationRequest<String>` and calls `run.markdownDocument()` from
  `seisei_tagflow`, which feeds the run's text into a tagflow
  `MarkdownStream`. `TagflowView` renders the current document, and
  finished blocks keep their widgets while the tail grows.
- **Structured output as a document.** The card button asks for a
  `TaskCard` validated by an `ObjectSchema`, builds a `TagflowDocument` of
  typed blocks from it and renders it with `TagflowView`.
- **An app action.** "Add task" invokes the `add_task` `AppActionDefinition`
  through `SeiseiFlutterIntentsRuntime` from `seisei_intents_flutter`. On Apple platforms the same
  definition can be turned into an App Intent with the `generate_apple_intents`
  tool from `seisei_intents`, so Siri and Shortcuts reach the same handler.

## Run

From the repository root, after `flutter pub get`:

```sh
cd examples/chat

# Offline demo provider (default, no keys needed)
flutter run

# Any OpenAI-compatible server
flutter run \
  --dart-define=SEISEI_PROVIDER=openai \
  --dart-define=OPENAI_MODEL=gpt-4o-mini \
  --dart-define=OPENAI_API_KEY=sk-...

# Ollama or LM Studio
flutter run \
  --dart-define=SEISEI_PROVIDER=openai \
  --dart-define=OPENAI_BASE_URL=http://localhost:11434/v1 \
  --dart-define=OPENAI_MODEL=llama3.2

# Apple Foundation Models on a supported iOS or macOS device
flutter run --dart-define=SEISEI_PROVIDER=apple
```

`--dart-define` values are compiled into the app, so the key is only safe on
your own machine for local development. Never build a release this way; see
the `seisei_openai` README for the backend proxy pattern.

The app ships iOS, Android, macOS and web runners. The Apple provider and the
App Intent bridge need an Apple platform; the demo and OpenAI-compatible
providers run everywhere.

## Test

```sh
flutter test
```

The widget tests use the demo provider and run in CI through
`dart tool/validate.dart`.

## Tagflow version

`tagflow` and `tagflow_flutter` are not on pub.dev yet, so the example takes
both from git at the commit pinned in its `pubspec.yaml`, and the root
`pubspec.yaml` overrides `tagflow` to the same commit.
