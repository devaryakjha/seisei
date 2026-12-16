# seisei_tagflow

Seisei model output as [tagflow](https://github.com/karyalabs/tagflow)
documents. Pure Dart; render the documents with `tagflow_flutter`'s
`TagflowView`.

- **Markdown answers.** `run.markdownDocument()` streams a run's text into a
  tagflow `MarkdownStream`, closed when the run ends. `streamMarkdown`
  does the same for any `Stream<String>`.
- **Structured documents.** `TagflowOutput.request(prompt: ...)` asks the
  model for `{"blocks": [...]}` (paragraphs, headings, lists, quotes, code,
  dividers, callouts and disclosures). The model writes no ids: each block
  gets one from its position, then `TagflowJson` decodes it.
- **Streaming structured output.** `run.outputDocument()` turns the run's
  `OutputPatch` events into a document with a `DocumentPatch` per change,
  the same `document` and `updates` shape as `MarkdownStream`.

Model output is untrusted, so every document passes through a tagflow
`ContentPolicy` (by default `http`, `https` and `mailto` links only).

`tagflow` is not on pub.dev yet, so this package depends on it by git and
is not published.

<!-- readme-snippet: check -->
```dart
import 'package:seisei/seisei.dart';
import 'package:seisei_tagflow/seisei_tagflow.dart';
import 'package:tagflow/tagflow.dart';

Future<TagflowDocument> answer(SeiseiClient client) async {
  final run = client.run(
    GenerationRequest<String>(
      prompt: 'Explain value patches in two paragraphs.',
      decode: (raw) => '$raw',
    ),
  );
  final markdown = run.markdownDocument();
  // One update per change; the stream ends when the run does.
  await for (final update in markdown.updates) {
    print(update.document.revision);
  }
  return markdown.document;
}

Future<TagflowDocument> plan(SeiseiClient client) {
  final run = client.run(
    TagflowOutput.request(prompt: 'Plan a three-step morning routine.'),
  );
  final preview = run.outputDocument();
  preview.updates.listen((update) => print(update.patch.ops.length));
  return run.result;
}
```
