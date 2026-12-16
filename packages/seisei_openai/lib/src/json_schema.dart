import 'package:seisei/seisei.dart';

/// Encodes Seisei [ObjectSchema]s as OpenAI `json_schema` response formats.
///
/// Nested objects are inlined rather than placed under `$defs`, because
/// several OpenAI-compatible servers only support local, inline schemas.
final class OpenAiJsonSchemaEncoder {
  /// Creates an encoder.
  ///
  /// With [strict] set, the encoder follows OpenAI structured output rules:
  /// every object lists all of its properties as required and sets
  /// `additionalProperties` to false, and optional fields accept `null`
  /// instead. Seisei validation treats a `null` optional field as absent, so
  /// strict output still validates against the original schema.
  const OpenAiJsonSchemaEncoder({this.strict = true});

  /// Whether to emit an OpenAI strict-mode schema.
  final bool strict;

  /// Encodes [schema] as a JSON Schema object.
  Map<String, Object?> encodeSchema(ObjectSchema schema) {
    return encodeJsonSchema(schema, strict: strict);
  }

  /// Encodes [schema] as a chat completions `response_format` value.
  Map<String, Object?> encodeResponseFormat(ObjectSchema schema) {
    return {
      'type': 'json_schema',
      'json_schema': {
        'name': responseFormatName(schema.name),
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
