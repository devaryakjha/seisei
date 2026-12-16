# Optional Tagflow Adapter SPEC

> **Superseded.** `seisei_flutter` and its `SeiseiBlock` vocabulary are
> retired. Model output becomes a tagflow document through
> `seisei_tagflow`; see [seisei-tagflow.md](seisei-tagflow.md). This spec is
> kept as history.

## Status

Active, implemented as an experimental adapter. Since `0.2.0-dev.0` it ships
in `seisei_flutter` (which absorbed `seisei_ui` and `seisei_tagflow`) as the
default renderer.

The current local Tagflow alpha line is stable enough for a narrow compileable
adapter that returns `TagflowDocument` values. The core `seisei` package must
still remain Tagflow-free, and broader UI/layout mapping is intentionally out of
scope until Seisei has stronger renderer-neutral presentation semantics.

## Objective

Provide `SeiseiTagflowAdapter` in `seisei_flutter` as the default adapter that
translates a limited Seisei block vocabulary into Tagflow runtime documents
without adding Tagflow imports to `seisei` or to the renderer-neutral block
contracts.

## Current Tagflow Evidence

Read-only inspection of `/Users/arya/projects/tagflow` on 2026-06-11 found:

- `packages/tagflow/pubspec.yaml` publishes `tagflow` at `1.0.0-alpha.1` with
  `sdk: ">=3.9.0 <4.0.0"` and a direct Flutter dependency.
- `packages/tagflow/lib/tagflow.dart` publicly exports the runtime/document
  model, render registry, theme, and view options from the main barrel.
- `packages/tagflow/lib/src/runtime/document.dart` and
  `document_node.dart` expose concrete public constructors for
  `TagflowDocument` and `TagflowDocumentNode`.
- `packages/tagflow/lib/src/tagflow_widget.dart` exposes
  `Tagflow.document(...)` and `Tagflow.html(...)`, with `Tagflow.document(...)`
  rendering a supplied runtime document through `TagflowComponentRegistry`.
- `packages/tagflow/lib/src/render/component_registry.dart` ships built-in
  semantic renderers for `root`, `container`, `paragraph`, `heading`, `text`,
  `link`, `list`, `listItem`, `blockquote`, `codeBlock`, `inlineCode`, `image`,
  `table`, `tableRow`, `tableCell`, and `horizontalRule`.
- `packages/tagflow/README.md` and `CHANGELOG.md` still explicitly mark the
  line as alpha and subject to change before stable `1.0.0`.

Compatibility was refreshed on 2026-06-12 against Tagflow `1.0.0-alpha.3`.
`dart pub get --dry-run` resolves the current `tagflow: ^1.0.0-alpha.1`
constraint to `1.0.0-alpha.3`, and the adapter still uses public
`TagflowDocument` / `TagflowDocumentNode` constructors that remain exported.
Tagflow's newer native block and patch APIs are intentionally not adopted by
this adapter yet; Seisei keeps its renderer-neutral `SeiseiBlock` contract and
continues to emit a narrow `TagflowDocument` output.

## Seisei Contract Assessment

No block contract API change is required for the current adapter:

- `SeiseiBlock` already provides a stable semantic tree with JSON-compatible
  props.
- `SeiseiBlockSchema` already models supported block types, required props,
  action types, and child constraints.
- `SeiseiBlockAdapter<TOutput>` already allows renderer-specific output types
  without leaking those renderer names into core packages.
- `SeiseiBlockRenderContext.metadata` is sufficient for optional document-level
  metadata such as the rendered Tagflow document ID.

The adapter package should add only package-local validation and mapping logic.
If Seisei later needs renderer-neutral layout variants, authored IDs, styling,
or dynamic patch metadata, those should be designed generically first and not as
Tagflow-only fields on `SeiseiBlock`.

## Implemented Package Shape

`packages/seisei_flutter` is a Flutter package with:

- `sdk: ">=3.14.0 <4.0.0"`, the Flutter 3.50 floor of the Canvas stack
- a direct `tagflow: ^1.0.0-beta.0` dependency
- the renderer-neutral block contracts in the same package
- a `SeiseiTagflowAdapter` that implements
  `SeiseiBlockAdapter<TagflowDocument>`

The adapter returns `TagflowDocument`, not a `Widget`. App code remains free to
choose `Tagflow.document(...)`, custom registries, or custom view options.

## Supported Block Vocabulary

The first implemented adapter is intentionally narrow and content-oriented:

| Seisei block type | Tagflow target |
| --- | --- |
| `root`, `document` | `TagflowDocument` children |
| `container` | `TagflowDocumentNode.container` |
| `paragraph` | `TagflowDocumentNode.paragraph` |
| `heading` | `TagflowDocumentNode.heading` |
| `text` | `TagflowDocumentNode.text` |
| `link` | `TagflowDocumentNode.link` |
| `list` | `TagflowDocumentNode.list` |
| `listItem` | `TagflowDocumentNode.listItem` |
| `blockquote` | `TagflowDocumentNode.blockquote` |
| `codeBlock` | `TagflowDocumentNode.codeBlock` |
| `inlineCode` | `TagflowDocumentNode.inlineCode` |
| `image` | `TagflowDocumentNode.image` |
| `horizontalRule` | `TagflowDocumentNode.horizontalRule` |

The adapter validates block trees before render and fails fast on unsupported
block types, unsupported action types, duplicate block IDs, invalid prop types,
invalid URI payloads, or invalid child placement.

## Current Non-Goals

- Do not add `tagflow` imports to `seisei` or to the block contract files in
  `seisei_flutter`.
- Do not translate Seisei blocks to HTML as the primary adapter strategy.
- Do not treat Tagflow HTML render boundaries, view options, themes, or
  component registries as block contract concepts.
- Do not silently coerce unsupported blocks or actions into Tagflow unsupported
  nodes.
- Do not model Seisei layout-specific primitives such as `row`, `column`,
  grid, forms, or tool execution through this first adapter package.
- Do not claim the current Tagflow alpha surface is stable. The package must
  remain explicitly experimental.

## Remaining Constraints

- Tagflow is still an alpha dependency. The package should be treated as
  experimental until the Tagflow runtime surface settles beyond
  the current alpha line.
- The adapter package raises the minimum SDK for that package only. Seisei core
  packages remain on `sdk: ">=3.6.0 <4.0.0"`.
- The first package does not attempt tables, authored patch updates, renderer
  overrides, or rich presentation hints even though Tagflow has local support
  for some of those concepts.
- Broader Seisei UI vocabulary should only land when another renderer or a
  concrete Seisei app requires the same generic semantics.

## Acceptance Criteria

- Tagflow stays outside the `seisei` dependency graph; apps get it by depending
  on `seisei_flutter`.
- The adapter compiles against the current `tagflow` alpha surface.
- Tests prove unsupported block/action usage fails before rendering.
- Tests prove a narrow supported block set maps to `TagflowDocument` values
  without HTML generation.
- README and pubspec metadata keep the package marked experimental.
