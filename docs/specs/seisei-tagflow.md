# seisei_tagflow: model output as tagflow documents

Status: implemented on the `rebuild` branch (seisei #58). Replaces
`seisei_flutter` (see [native-blocks.md](native-blocks.md)), which targeted
Tagflow `1.0.0-beta.2`.

## Why

Tagflow was rebuilt as a pure Dart document model (`tagflow`: sealed
`Block`s and `Span`s, `TagflowDocument`, kiso tree patches, `TagflowJson`,
`ContentPolicy`, `MarkdownStream`) and a separate Flutter renderer
(`tagflow_flutter`: `TagflowView`). Seisei no longer needs a Flutter package
of its own to show model output: a small pure-Dart bridge is enough, and it
runs on servers and in tests too.

## Shape

`packages/seisei_tagflow` is pure Dart (guarded by
`tool/check_pure_dart.dart`) and depends on `seisei`, `tagflow` and `kiso`.

- **Markdown.** `run.markdownDocument()` feeds a run's `TextDelta`s into a
  tagflow `MarkdownStream` and closes it when the run finishes or fails.
  Text from a later step starts a new paragraph. `streamMarkdown(chunks)`
  does the same for any `Stream<String>`. The `MarkdownAdapter`'s policy
  checks links and images.
- **Structured.** `TagflowOutput.schema` is a kiso `ObjectSchema`:
  `{"blocks": [...]}`, a union tagged on `type` over paragraph, heading,
  list, quote, code, divider, callout and disclosure. Blocks have the fields
  of their `TagflowJson` form, spans have its span shape (a string, or
  `{text, marks, link}`), with three simplifications for models:
  - no `id`s;
  - a list item is `{spans, checked?}`, one line of text;
  - quotes, callouts and disclosures hold paragraphs, lists and code only,
    because a model schema cannot describe an open-ended tree.

  `TagflowOutput.decode` checks the reply with `checkOutput`, gives every
  block an id from its position (`b0`, `b1.0`, `b1.0.0`, like
  `MarkdownAdapter`), decodes it with `TagflowJson` and applies the
  `ContentPolicy`. A reply that fails the schema or tagflow's decoder is a
  `SeiseiException` with `decodeFailed`. `TagflowOutput.request(prompt:)`
  is a `GenerationRequest<TagflowDocument>` that decodes this way.
- **Streaming structured output.** `TagflowOutputStream` applies a run's
  `OutputPatch` ops to the JSON so far (an empty object at the start of
  each step) with `applyValueOps`, decodes the longest run of leading blocks
  that each match the block schema, applies the policy and diffs the
  top-level blocks by id into `BlockOp`s. Position ids keep a block's id
  while its text grows, so the diff is a `replace`. It exposes `document`
  and `updates` (`TagflowOutputUpdate` with `document`, `patch` and
  `isClosed`), like `MarkdownStream`. `run.outputDocument()` feeds one from
  a run and closes it when the run ends.

## Dependency

`tagflow` is not on pub.dev yet. `seisei_tagflow` and the chat example
depend on `tagflow` and `tagflow_flutter` by git (karyalabs/tagflow,
`packages/tagflow` and `packages/tagflow_flutter`, pinned to a commit).
Pub resolves a git dependency on a package that is itself a workspace
member of another repository. `tagflow_flutter` asks for a hosted `tagflow`,
so the root `pubspec.yaml` overrides `tagflow` to the same git commit.
pub.dev refuses git dependencies, so `seisei_tagflow` is `publish_to: none`
and not in `tool/publish.dart` until tagflow is published.

Only `seisei_tagflow` and the chat example may depend on `tagflow`.
