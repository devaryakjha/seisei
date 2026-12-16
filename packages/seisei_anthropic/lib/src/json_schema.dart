import 'package:seisei/seisei.dart';

/// Encodes an [ObjectSchema] as a JSON Schema that Anthropic structured
/// outputs accept.
///
/// Every object sets `additionalProperties: false`, as the API requires.
/// Constraints the API does not support (numeric bounds, list lengths and
/// patterns) are left out; Seisei still validates them on the decoded reply.
Map<String, Object?> encodeAnthropicSchema(ObjectSchema schema) =>
    _encode(schema);

Map<String, Object?> _encode(Schema schema) => {
  ...switch (schema) {
    ObjectSchema() => _object(schema.required, schema.optional),
    ListSchema(:final items) => {'type': 'array', 'items': _encode(items)},
    AnyOfSchema(:final variants) => {
      'anyOf': [for (final variant in variants) _encode(variant)],
    },
    TaggedSchema(:final tag, :final variants) => {
      'anyOf': [
        for (final MapEntry(key: value, value: variant) in variants.entries)
          {
            ..._object(
              {
                tag: StringSchema(oneOf: [value]),
                ...variant.required,
              },
              variant.optional,
            ),
            'description': ?variant.description,
          },
      ],
    },
    StringSchema(:final oneOf) => {
      'type': 'string',
      if (oneOf.isNotEmpty) 'enum': oneOf,
    },
    IntegerSchema() => {'type': 'integer'},
    NumberSchema() => {'type': 'number'},
    BooleanSchema() => {'type': 'boolean'},
    NullSchema() => {'type': 'null'},
    AnyJsonSchema() => <String, Object?>{},
  },
  'description': ?schema.description,
};

Map<String, Object?> _object(
  Map<String, Schema> required,
  Map<String, Schema> optional,
) => {
  'type': 'object',
  'properties': {
    for (final MapEntry(:key, :value) in {...required, ...optional}.entries)
      key: _encode(value),
  },
  'required': required.keys.toList(),
  'additionalProperties': false,
};
