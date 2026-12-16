import 'package:seisei/seisei.dart';

/// Encodes [ObjectSchema]s as OpenAI `json_schema` response formats.
///
/// Nested objects are inlined rather than placed under `$defs`, because
/// several OpenAI-compatible servers only support local, inline schemas.
final class OpenAiJsonSchemaEncoder {
  /// Creates an encoder.
  ///
  /// With [strict] set, the encoder follows OpenAI structured output rules:
  /// every object lists all of its properties as required and sets
  /// `additionalProperties` to false, and optional fields accept `null`
  /// instead. Check strict output against [outputSchema], which accepts
  /// those `null`s.
  const OpenAiJsonSchemaEncoder({this.strict = true});

  /// Whether to emit an OpenAI strict-mode schema.
  final bool strict;

  /// The schema the model is asked to follow: [schema] itself, or in
  /// [strict] mode a copy whose optional fields are required and nullable.
  ObjectSchema wireSchema(ObjectSchema schema) =>
      strict ? _strictObject(schema, wire: true) : schema;

  /// The schema a reply is checked against: [schema] itself, or in [strict]
  /// mode a copy whose optional fields also accept `null`. They stay
  /// optional, because not every OpenAI-compatible server enforces strict
  /// mode.
  ObjectSchema outputSchema(ObjectSchema schema) =>
      strict ? _strictObject(schema, wire: false) : schema;

  /// Encodes [schema] as a JSON Schema object.
  Map<String, Object?> encodeSchema(ObjectSchema schema) =>
      wireSchema(schema).toJsonSchema();

  /// Encodes [schema] as a chat completions `response_format` value.
  Map<String, Object?> encodeResponseFormat(ObjectSchema schema) {
    return {
      'type': 'json_schema',
      'json_schema': {
        'name': responseFormatName(schema.name ?? ''),
        'strict': strict,
        'schema': encodeSchema(schema),
      },
    };
  }

  /// Returns a response format name allowed by OpenAI for [schemaName].
  ///
  /// Names may only contain letters, digits, underscores, and dashes, and
  /// are at most 64 characters long.
  static String responseFormatName(String schemaName) {
    final sanitized = schemaName.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_');
    if (sanitized.isEmpty) {
      return 'response';
    }
    return sanitized.length > 64 ? sanitized.substring(0, 64) : sanitized;
  }
}

ObjectSchema _strictObject(ObjectSchema schema, {required bool wire}) {
  final optional = {
    for (final MapEntry(:key, :value) in schema.optional.entries)
      key: _nullable(_strict(value, wire: wire)),
  };
  return ObjectSchema(
    required: {
      for (final MapEntry(:key, :value) in schema.required.entries)
        key: _strict(value, wire: wire),
      if (wire) ...optional,
    },
    optional: wire ? const {} : optional,
    allowUnknown: schema.allowUnknown,
    name: schema.name,
    description: schema.description,
  );
}

Schema _nullable(Schema schema) =>
    schema.accepts(null) ? schema : schema.nullable();

Schema _strict(Schema schema, {required bool wire}) => switch (schema) {
  ObjectSchema() => _strictObject(schema, wire: wire),
  ListSchema() => ListSchema(
    _strict(schema.items, wire: wire),
    minItems: schema.minItems,
    maxItems: schema.maxItems,
    description: schema.description,
  ),
  AnyOfSchema() => AnyOfSchema([
    for (final variant in schema.variants) _strict(variant, wire: wire),
  ], description: schema.description),
  TaggedSchema() => TaggedSchema(schema.tag, {
    for (final MapEntry(:key, :value) in schema.variants.entries)
      key: _strictObject(value, wire: wire),
  }, description: schema.description),
  StringSchema() ||
  NumberSchema() ||
  BooleanSchema() ||
  NullSchema() ||
  AnyJsonSchema() => schema,
};
