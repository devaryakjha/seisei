# seisei_generator

`build_runner` generator that derives Seisei `ObjectSchema` definitions and
typed decoders from annotated Dart classes, so structured output does not
need hand-written schema trees.

## Getting started

```yaml
dependencies:
  seisei: ^0.3.0-dev.0

dev_dependencies:
  build_runner: ^2.15.0
  seisei_generator: ^0.3.0-dev.0
```

Annotate classes with `@GenerateSchema()` from `package:seisei/seisei.dart`,
add a `part` directive, and run `dart run build_runner build`.

## Example

```dart
import 'package:seisei/seisei.dart';

part 'draft.g.dart';

enum Status { draft, published }

/// A short article drafted by the model.
@GenerateSchema()
class Draft {
  const Draft({
    required this.title,
    required this.status,
    required this.messages,
    this.tags,
  });

  factory Draft.fromJson(Map<String, Object?> json) => _$DraftFromJson(json);

  static final ObjectSchema schema = _$DraftSchema;

  /// Headline shown above the article.
  final String title;

  final Status status;

  final List<Message> messages;

  @SchemaField(minItems: 1, maxItems: 3)
  final List<String>? tags;
}

@GenerateSchema(discriminatorKey: 'kind')
sealed class Message {
  const Message();
}

@SchemaVariant('note')
class NoteMessage extends Message {
  const NoteMessage({required this.text});

  final String text;
}

@SchemaVariant('image')
class ImageMessage extends Message {
  const ImageMessage({required this.url, this.width});

  final String url;

  final int? width;
}
```

`Draft.schema` is equivalent to this hand-written schema:

```dart
final schema = ObjectSchema(
  name: 'Draft',
  description: 'A short article drafted by the model.',
  required: {
    'title': StringSchema(description: 'Headline shown above the article.'),
    'status': StringSchema(oneOf: ['draft', 'published']),
    'messages': ListSchema(
      TaggedSchema('kind', {
        'note': ObjectSchema(
          name: 'NoteMessage',
          required: {'text': StringSchema()},
        ),
        'image': ObjectSchema(
          name: 'ImageMessage',
          required: {'url': StringSchema()},
          optional: {'width': IntegerSchema().nullable()},
        ),
      }),
    ),
  },
  optional: {
    'tags': ListSchema(StringSchema(), minItems: 1, maxItems: 3).nullable(),
  },
);
```

Validate and decode in one step, for example as a `GenerationRequest`
decoder:

```dart
final request = GenerationRequest<Draft>(
  prompt: 'Draft launch notes.',
  decode: (raw) => Draft.schema.decodeOutput(raw, Draft.fromJson),
);
```

## What is generated

For each class annotated with `@GenerateSchema()`, the `.g.dart` part
declares two private members:

- `_$<Class>Schema`: a kiso `ObjectSchema`, as a `final` (kiso's unions
  and `nullable()` are not const)
- `_$<Class>FromJson`: builds the class from a map that already passed
  validation

For a `sealed` class it declares `_$<Class>Variants` (variant schemas keyed by
discriminator value) and `_$<Class>FromJson`, which dispatches on the
discriminator. Its direct subclasses in the same library become the variants
and need no annotation of their own; `@SchemaVariant('value')` sets a
variant's discriminator value, which otherwise is the class name with a
lowercase first letter.

Fields come from the unnamed constructor's parameters:

| Dart type | Schema |
| --- | --- |
| `String` | `StringSchema()` |
| `int` | `IntegerSchema()` |
| `double`, `num` | `NumberSchema()` |
| `bool` | `BooleanSchema()` |
| enum | `StringSchema(oneOf: [...])` from the value names |
| `@GenerateSchema` class | that class's schema |
| `@GenerateSchema` sealed class | `TaggedSchema(key, variants)` |
| `List<T>` of any of the above | `ListSchema(...)` of the same |

Parameters with a default value become optional fields, and nullable
parameters become optional fields that also accept `null` (`.nullable()`).
An absent or `null` optional field decodes to `null` or to the default.

Descriptions come from `@SchemaField(description: ...)` or, without one, from
the field's doc comment. Class descriptions come from
`@GenerateSchema(description: ...)` or the class doc comment.
`@SchemaField` also sets the JSON key (`name`) and the `minimum`, `maximum`,
`pattern`, `minItems` and `maxItems` constraints. A field description on a
field whose type is another `@GenerateSchema` class is dropped; that class's
own description is used.

## Classes in other libraries

Within one library, generated code refers to the private members directly.
When a field's type is declared in another library, the generated code uses
that class's public members instead, so expose them:

```dart
static final ObjectSchema schema = _$AuthorSchema;
factory Author.fromJson(Map<String, Object?> json) => _$AuthorFromJson(json);
```

For a sealed class, expose `static final Map<String, ObjectSchema> variants =
_$MessageVariants;` and a `fromJson` factory. Import such libraries without a
prefix.

## Not supported

Generic classes, recursive schemas, `Map` fields, nullable list elements, and
sealed classes as a top-level schema (`ObjectSchema` is always an object
root). The generator reports each with a build error that names the field.
