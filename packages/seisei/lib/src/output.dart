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
  ///
  /// A `null` on an optional field that does not accept `null` counts as
  /// absent and is dropped first, because models often write `null` for a
  /// field they leave out. See [dropAbsentNulls].
  JsonMap checkOutput(Object? output, {Object? source}) {
    final cleaned = dropAbsentNulls(output);
    final errors = validate(cleaned);
    if (errors.isNotEmpty) {
      throw SeiseiException(
        SeiseiErrorCode.decodeFailed,
        errors.join(', '),
        source: source ?? output,
      );
    }
    return (cleaned! as Map).cast<String, Object?>();
  }

  /// Checks [output] with [checkOutput], then decodes it with [fromJson].
  T decodeOutput<T>(Object? output, T Function(JsonMap json) fromJson) =>
      fromJson(checkOutput(output));

  /// Returns [value] without the `null`s on optional fields that do not
  /// accept `null`, at any depth, so they read as absent. Everything else is
  /// left for [validate] to judge.
  Object? dropAbsentNulls(Object? value) => _dropNulls(this, value);
}

Object? _dropNulls(Schema schema, Object? value) {
  switch (schema) {
    case ObjectSchema(:final required, :final optional) when value is Map:
      final cleaned = <String, Object?>{};
      for (final MapEntry(:key, value: field) in value.entries) {
        final fieldSchema = required[key] ?? optional[key];
        final absent =
            field == null &&
            optional.containsKey(key) &&
            fieldSchema!.validate(null).isNotEmpty;
        if (absent) continue;
        cleaned['$key'] = fieldSchema == null
            ? field
            : _dropNulls(fieldSchema, field);
      }
      return cleaned;
    case ListSchema(:final items) when value is List:
      return [for (final item in value) _dropNulls(items, item)];
    case TaggedSchema(:final tag, :final variants) when value is Map:
      return switch (variants[value[tag]]) {
        final variant? => _dropNulls(variant, value),
        null => value,
      };
    case AnyOfSchema(:final variants):
      for (final variant in variants) {
        final cleaned = _dropNulls(variant, value);
        if (variant.validate(cleaned).isEmpty) return cleaned;
      }
      return value;
    default:
      return value;
  }
}
