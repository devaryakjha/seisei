import 'dart:convert';

import 'package:seisei/seisei.dart';

/// Prompts a model without native schema support for JSON that matches an
/// [ObjectSchema], and checks its reply.
///
/// The model is not constrained while decoding: the schema travels in the
/// prompt as JSON Schema, and [parse] validates the reply.
final class JsonStructuredOutput {
  /// Creates a structured output helper for [schema].
  const JsonStructuredOutput(this.schema);

  /// Shape the reply must take.
  final ObjectSchema schema;

  /// Returns the preamble that asks for one JSON object matching [schema].
  String preamble() {
    return 'Reply with one JSON object and nothing else: no prose and no '
        'Markdown code fence. The object must match this JSON Schema:\n'
        '${jsonEncode(encodeSchema(schema))}';
  }

  /// Returns a follow-up preamble after [previousReply] failed with
  /// [problem], for one retry.
  String retryPreamble(String previousReply, String problem) {
    return '${preamble()}\n\nYour previous reply was rejected ($problem):\n'
        '$previousReply\nReply again with a corrected JSON object.';
  }

  /// Parses [text] as a JSON object and validates it against [schema].
  ///
  /// Tolerates a Markdown code fence or text around the object. Throws a
  /// [DecodeException] whose source is [text] when the reply is not a JSON
  /// object or does not match.
  Map<String, Object?> parse(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(_extractObject(text));
    } on FormatException catch (error) {
      throw DecodeException(
        'The reply is not JSON: ${error.message}',
        source: text,
      );
    }
    final errors = schema.validate(decoded);
    if (errors.isNotEmpty) {
      throw DecodeException(
        errors.map((error) => '${error.path}: ${error.code}').join(', '),
        source: text,
      );
    }
    return (decoded! as Map).cast<String, Object?>();
  }

  String _extractObject(String text) {
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end < start) return text.trim();
    return text.substring(start, end + 1);
  }

  /// Encodes [schema] as a compact JSON Schema object.
  static Map<String, Object?> encodeSchema(ObjectSchema schema) {
    final fields = schema.fieldDefinitions;
    return {
      'type': 'object',
      'description': ?schema.description,
      'properties': {
        for (final entry in fields.entries)
          entry.key: _encodeField(entry.value),
      },
      'required': [
        for (final entry in fields.entries)
          if (entry.value.isRequired) entry.key,
      ],
    };
  }

  static Map<String, Object?> _encodeField(ObjectField field) {
    final value = field.isArray
        ? {
            'type': 'array',
            'items': _encodeValue(field),
            'minItems': ?field.minItems,
            'maxItems': ?field.maxItems,
          }
        : _encodeValue(field);
    return {...value, 'description': ?field.description};
  }

  static Map<String, Object?> _encodeValue(ObjectField field) {
    return switch (field.type) {
      ObjectFieldType.object => encodeSchema(field.objectSchema!),
      ObjectFieldType.union => {
        'anyOf': [for (final variant in field.variants) _encodeValue(variant)],
      },
      ObjectFieldType.discriminatedUnion => {
        'anyOf': [
          for (final MapEntry(:key, :value)
              in field.discriminatorVariants.entries)
            encodeSchema(
              ObjectSchema(
                name: value.name,
                description: value.description,
                fields: {
                  ...value.fieldDefinitions,
                  field.discriminatorKey!: ObjectField.string(
                    enumValues: [key],
                  ),
                },
              ),
            ),
        ],
      },
      ObjectFieldType.string => {
        'type': 'string',
        if (field.enumValues.isNotEmpty) 'enum': field.enumValues,
        'pattern': ?field.pattern,
      },
      ObjectFieldType.integer || ObjectFieldType.number => {
        'type': field.type == ObjectFieldType.integer ? 'integer' : 'number',
        'minimum': ?field.minimum,
        'maximum': ?field.maximum,
      },
      ObjectFieldType.boolean => {'type': 'boolean'},
      ObjectFieldType.nullValue => {'type': 'null'},
    };
  }
}
