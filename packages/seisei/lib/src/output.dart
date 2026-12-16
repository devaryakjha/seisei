import 'package:kiso/kiso.dart';
import 'package:seisei/src/error.dart';

/// Checks model output against a structured output [ObjectSchema].
///
/// Model output is data, not a wire format, so a mismatch is a
/// [SeiseiException] with [SeiseiErrorCode.decodeFailed] rather than a
/// [DecodeException].
extension SchemaOutput on ObjectSchema {
  /// Returns [output] as a JSON object when it matches this schema.
  ///
  /// Otherwise throws a [SeiseiException] with
  /// [SeiseiErrorCode.decodeFailed] whose message lists every [SchemaError]
  /// (`/title: string.expected`). Its source is [source], or [output] when
  /// [source] is left out.
  JsonMap checkOutput(Object? output, {Object? source}) {
    final errors = validate(output);
    if (errors.isNotEmpty) {
      throw SeiseiException(
        SeiseiErrorCode.decodeFailed,
        errors.join(', '),
        source: source ?? output,
      );
    }
    return (output! as Map).cast<String, Object?>();
  }

  /// Checks [output] with [checkOutput], then decodes it with [fromJson].
  T decodeOutput<T>(Object? output, T Function(JsonMap json) fromJson) =>
      fromJson(checkOutput(output));
}
