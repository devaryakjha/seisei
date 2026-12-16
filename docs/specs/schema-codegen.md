# Schema Codegen

## Goal

Let apps describe structured output once, as a Dart class, and get both the
kiso `ObjectSchema` and a typed decoder. Tracks
[#5](https://github.com/devaryakjha/seisei/issues/5).

## Packages

- `seisei` owns the annotations (`GenerateSchema`, `SchemaField`,
  `SchemaVariant`) so model classes depend only on the core package.
- `seisei_generator` is a pure Dart `build_runner` generator. It is a dev
  dependency of apps and never ships at runtime.

The annotation is `GenerateSchema`; the schema types it targets come from
kiso.

## Generated surface

Each annotated library gets one shared `.g.dart` part. All generated members
are private:

- object class `X`: `final _$XSchema` and `X _$XFromJson(Map<String, Object?>)`
- sealed class `U`: `final _$UVariants` (`Map<String, ObjectSchema>`) and
  `U _$UFromJson(Map<String, Object?>)`, which dispatches on the
  discriminator and throws `SeiseiException(decodeFailed)` for an unknown
  value

The members are `final`, not `const`, because kiso's `anyOf`, `tagged` and
`nullable()` schemas cannot be const. Decoders assume their input already
passed validation, which is what `schema.decodeOutput(value, X.fromJson)`
guarantees. Nested maps are
read with `(value as Map).cast<String, Object?>()` so platform-channel maps
decode too.

Same-library references use the private members. A field whose type lives in
another library refers to `Type.schema` / `Type.variants` and
`Type.fromJson`; the generator fails with instructions when those are
missing.

## Mapping

| Dart | kiso schema |
| --- | --- |
| `String` | `StringSchema` |
| `int` | `IntegerSchema` |
| `double`, `num` | `NumberSchema` (decoded with `toDouble()` for `double`) |
| `bool` | `BooleanSchema` |
| enum | `StringSchema` with `oneOf` from the value names |
| `@GenerateSchema` class | that class's `ObjectSchema` |
| `@GenerateSchema` sealed class | `TaggedSchema` over its direct, concrete subclasses in the same library |
| `List<T>` | `ListSchema` of `T`'s schema |

- Fields are the unnamed constructor's parameters, positional or named.
- A default value makes the field optional; a nullable type makes it
  optional and `nullable()`. Absent or `null` values decode to `null` or the
  default.
- `SchemaField` sets the JSON key, description, and the existing
  `minimum`/`maximum` (numbers), `pattern` (non-enum strings) and
  `minItems`/`maxItems` (lists) constraints. A constraint on the wrong type is
  a build error.
- Descriptions fall back to doc comments. Wrapped lines are joined with
  spaces; blank lines keep paragraphs.
- Discriminator values default to the subclass name with a lowercase first
  letter. Variants must not declare the discriminator key.

## Descriptions

Every kiso schema has an optional `description`. Validation ignores it.
`toJsonSchema()` and the OpenAI and Anthropic encoders forward it as JSON
Schema `description`; the Apple encoder does not yet, until its
FoundationModels JSON form is verified locally. A description on a field
whose type is another generated class is dropped, because the field refers
to that class's schema as is.

## Out of scope

Generic classes, recursive schemas, `Map` fields, nullable list elements,
field-level non-discriminated unions, and sealed classes as a root schema.
