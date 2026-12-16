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
        '${jsonEncode(schema.toJsonSchema())}';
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
  /// [SeiseiException] with [SeiseiErrorCode.decodeFailed] whose source is
  /// [text] when the reply is not a JSON object or does not match.
  Map<String, Object?> parse(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(_extractObject(text));
    } on FormatException catch (error) {
      throw SeiseiException(
        SeiseiErrorCode.decodeFailed,
        'The reply is not JSON: ${error.message}',
        source: text,
      );
    }
    return schema.checkOutput(decoded, source: text);
  }

  String _extractObject(String text) {
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end < start) return text.trim();
    return text.substring(start, end + 1);
  }
}
