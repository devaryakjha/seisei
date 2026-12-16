# seisei_flutter

**Discontinued, never published.** Replaced by
[`seisei_tagflow`](../../seisei_tagflow/README.md) together with
[`tagflow_flutter`](https://github.com/karyalabs/tagflow/tree/rebuild/packages/tagflow_flutter).

This package rendered model output through Tagflow `1.0.0-beta.2` native
blocks (`SeiseiNativeBlocks`, `SeiseiNativeBlockStream`) and kept the older
`SeiseiBlock` vocabulary as a shim. Tagflow has since been rebuilt as a pure
Dart document model with a separate Flutter renderer, so:

| Before (`seisei_flutter`) | Now |
| --- | --- |
| `SeiseiNativeBlocks().schema` and `toDocument` | `TagflowOutput.schema`, `TagflowOutput.request`, `TagflowOutput.decode` |
| `SeiseiNativeBlockStream` (`addOps`) | `run.outputDocument()` / `TagflowOutputStream` |
| Streaming Markdown by hand | `run.markdownDocument()` / `streamMarkdown` |
| `Tagflow.document(document)` | `TagflowView(document: document)` from `tagflow_flutter` |
| `SeiseiBlock`, `SeiseiTagflowAdapter` | removed |

The code is kept here for reference only. It is not part of the workspace,
is not analyzed or tested, and gets no new code.
