## 0.3.0-dev.0

- The `seisei_tagflow` name returns, as the bridge from Seisei model output
  to the rebuilt pure-Dart `tagflow` documents. It replaces `seisei_flutter`
  (an unreleased `0.2.0-dev.0` of this name only re-exported it):
  render the documents with `tagflow_flutter`'s `TagflowView`.
- `run.markdownDocument()` and `streamMarkdown(chunks)` turn a run's text,
  or any `Stream<String>`, into a tagflow `MarkdownStream`.
- `TagflowOutput.schema` and `TagflowOutput.request(prompt: ...)` ask a
  model for a document of paragraphs, headings, lists, quotes, code,
  dividers, callouts and disclosures. Blocks get ids from their position,
  and every document passes through a `ContentPolicy`. A reply that does not
  match fails with `SeiseiException(decodeFailed)`.
- `run.outputDocument()` and `TagflowOutputStream` turn a run's
  `OutputPatch` events into a document with a `DocumentPatch` per change.
- Depends on tagflow's `rebuild` branch through git until release, and uses
  its
  `decodeBlocks(assignIds: true)`, `diffBlocks` and `DocumentUpdate`.

## 0.1.0-dev.0

- Add an experimental optional Tagflow adapter that maps a narrow
  `seisei_ui` block vocabulary into `TagflowDocument` values and fails fast on
  unsupported blocks, actions, duplicate IDs, and invalid props.
