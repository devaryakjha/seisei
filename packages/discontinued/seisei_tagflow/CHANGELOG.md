## Unreleased

- **Breaking:** the Dart SDK lower bound is now `3.11.0`, the floor of the
  shared `kiso` package.

## 0.2.0-dev.0

- Discontinued. The Tagflow adapter moved into `seisei_flutter`; this release
  only re-exports `package:seisei_flutter/seisei_flutter.dart`.

## 0.1.0-dev.0

- Add an experimental optional Tagflow adapter that maps a narrow
  `seisei_ui` block vocabulary into `TagflowDocument` values and fails fast on
  unsupported blocks, actions, duplicate IDs, and invalid props.
