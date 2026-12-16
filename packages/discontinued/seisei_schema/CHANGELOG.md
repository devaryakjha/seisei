## Unreleased

- **Breaking:** the Dart SDK lower bound is now `3.11.0`, the floor of the
  shared `kiso` package.

## 0.2.0-dev.0

- Discontinued. ObjectSchema, ObjectField, and the schema validation helpers moved into `seisei`; this release
  only re-exports `package:seisei/seisei.dart`.

## 0.1.0-dev.5

- Add `ObjectField.nullValue` for explicit `null` union variants.

## 0.1.0-dev.4

- Add `ObjectField.discriminatedUnion` for tagged object unions with stable
  discriminator validation.

## 0.1.0-dev.3

- Add field-level union validation through `ObjectField.union(variants: ...)`
  while preserving `requiredStringFields`.

## 0.1.0-dev.2

- Add nested object fields, string enum choices, numeric ranges, string
  patterns, and array size constraints to `ObjectSchema`.

## 0.1.0-dev.1

- Add typed flat object fields for strings, integers, numbers, booleans,
  arrays, and optional values while preserving `requiredStringFields`.

## 0.1.0-dev.0

- Add initial object schema validation contracts.
