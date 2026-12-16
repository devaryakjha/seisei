import 'package:seisei/seisei.dart';

/// Encodes a Seisei [ObjectSchema] as a JSON Schema that Anthropic
/// structured outputs accept.
///
/// Every object sets `additionalProperties: false`, as the API requires.
/// Constraints the API does not support (numeric bounds, array lengths and
/// patterns) are left out; Seisei still validates them on the decoded reply.
Map<String, Object?> encodeAnthropicSchema(ObjectSchema schema) =>
    _object(schema);

Map<String, Object?> _object(ObjectSchema schema) {
  final fields = schema.fieldDefinitions;
  return {
    'type': 'object',
    'description': ?schema.description,
    'properties': {
      for (final entry in fields.entries) entry.key: _field(entry.value),
    },
    'required': [
      for (final entry in fields.entries)
        if (entry.value.isRequired) entry.key,
    ],
    'additionalProperties': false,
  };
}

Map<String, Object?> _field(ObjectField field) {
  final value = field.isArray
      ? {'type': 'array', 'items': _single(field)}
      : _single(field);
  return {...value, 'description': ?field.description};
}

Map<String, Object?> _single(ObjectField field) {
  return switch (field.type) {
    ObjectFieldType.object => _object(field.objectSchema!),
    ObjectFieldType.union => {
      'anyOf': [for (final variant in field.variants) _single(variant)],
    },
    ObjectFieldType.discriminatedUnion => {
      'anyOf': [
        for (final entry in field.discriminatorVariants.entries)
          _object(
            ObjectSchema(
              name: entry.value.name,
              description: entry.value.description,
              fields: {
                ...entry.value.fieldDefinitions,
                field.discriminatorKey!: ObjectField.string(
                  enumValues: [entry.key],
                ),
              },
            ),
          ),
      ],
    },
    ObjectFieldType.string => _scalar('string', field),
    ObjectFieldType.integer => _scalar('integer', field),
    ObjectFieldType.number => _scalar('number', field),
    ObjectFieldType.boolean => _scalar('boolean', field),
    ObjectFieldType.nullValue => _scalar('null', field),
  };
}

Map<String, Object?> _scalar(String type, ObjectField field) => {
  'type': type,
  if (field.enumValues.isNotEmpty) 'enum': field.enumValues,
};
