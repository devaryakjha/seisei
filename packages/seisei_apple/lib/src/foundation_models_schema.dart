import 'dart:convert';
import 'dart:io';

import 'package:seisei/seisei.dart';

import 'package:seisei_apple/src/apple_foundation_models_provider.dart';

/// Encodes an [ObjectSchema] into FoundationModels `GenerationSchema` JSON.
///
/// It covers the shapes verified against FoundationModels JSON encoding:
/// nested named objects, string enums, `anyOf` unions (including
/// `nullable()`), tagged unions, numeric ranges, string patterns, lists and
/// optional fields. Objects and unions go under `$defs`; [Schema.json] is
/// not supported. Descriptions are not sent.
final class FoundationModelsSchemaEncoder {
  /// Creates a FoundationModels schema encoder.
  const FoundationModelsSchemaEncoder();

  /// Encodes [schema] as a JSON-compatible FoundationModels schema map.
  Map<String, Object?> encodeObject(ObjectSchema schema) {
    final definitions = _SchemaDefinitions();
    final encoded = _encodeObjectSchema(
      schema,
      schema.name ?? 'Response',
      definitions,
    );
    if (definitions.values.isEmpty) {
      return encoded;
    }

    return {r'$defs': definitions.values, ...encoded};
  }

  /// Encodes [schema] as pretty JSON.
  String encodeObjectString(ObjectSchema schema) {
    return const JsonEncoder.withIndent('  ').convert(encodeObject(schema));
  }

  /// Writes [schema] to a temporary JSON file and returns the file.
  Future<File> writeObjectFile(
    ObjectSchema schema, {
    Directory? directory,
    String? fileName,
  }) async {
    final targetDirectory =
        directory ??
        await Directory.systemTemp.createTemp('seisei_afm_schema_');
    final targetFile = File.fromUri(
      targetDirectory.uri.resolve(fileName ?? 'schema.json'),
    );

    return targetFile.writeAsString(encodeObjectString(schema));
  }

  /// Metadata for passing [schemaFile] through [AppleFoundationModelsProvider].
  // ignore: remove_deprecations_in_breaking_versions, removed in 0.4.0.
  @Deprecated(
    'Set GenerationRequest.schema instead. Removed in seisei_apple 0.4.0.',
  )
  Map<String, Object?> metadataForFile(File schemaFile) {
    return {
      AppleFoundationModelsProvider.schemaPathMetadataKey: schemaFile.path,
    };
  }

  Map<String, Object?> _encodeObjectSchema(
    ObjectSchema schema,
    String name,
    _SchemaDefinitions definitions, {
    Map<String, Schema> leading = const {},
  }) {
    final fields = {...leading, ...schema.required, ...schema.optional};
    fields.keys.forEach(_checkFieldName);
    return {
      'additionalProperties': false,
      'required': [...leading.keys, ...schema.required.keys],
      'type': 'object',
      'properties': {
        for (final MapEntry(:key, :value) in fields.entries)
          key: _encode(value, '${name}_${key}_union', definitions),
      },
      'x-order': fields.keys.toList(),
      'title': name,
    };
  }

  void _checkFieldName(String field) {
    if (field.isEmpty) {
      throw ArgumentError.value(
        field,
        'schema.fields',
        'FoundationModels schema field names must not be empty.',
      );
    }
    if (field.contains('.')) {
      throw ArgumentError.value(
        field,
        'schema.fields',
        'Use nested object fields instead of dotted field paths.',
      );
    }
  }

  /// Encodes one value. Objects and unions become `$defs` entries;
  /// [unionTitle] names a union defined here.
  Map<String, Object?> _encode(
    Schema schema,
    String unionTitle,
    _SchemaDefinitions definitions,
  ) {
    switch (schema) {
      case ObjectSchema(:final name):
        if (name == null || name.isEmpty) {
          throw ArgumentError.value(
            name,
            'schema.name',
            'Nested object schemas must have a name.',
          );
        }
        definitions.add(name, _encodeObjectSchema(schema, name, definitions));
        return {r'$ref': '#/\$defs/$name'};
      case ListSchema(:final items, :final minItems, :final maxItems):
        return {
          'type': 'array',
          'items': _encode(items, '${unionTitle}_item', definitions),
          'minItems': ?minItems,
          'maxItems': ?maxItems,
        };
      case AnyOfSchema(:final variants):
        return _union(unionTitle, definitions, [
          for (final variant in variants)
            _encode(variant, '${unionTitle}_variant', definitions),
        ]);
      case TaggedSchema(:final tag, :final variants):
        return _union(unionTitle, definitions, [
          for (final MapEntry(key: value, value: variant) in variants.entries)
            _variant(tag, value, variant, unionTitle, definitions),
        ]);
      case StringSchema(:final oneOf, :final pattern):
        return {
          'type': 'string',
          if (oneOf.isNotEmpty) 'enum': oneOf,
          'pattern': ?pattern,
        };
      case NumberSchema(:final minimum, :final maximum):
        return {
          'type': schema is IntegerSchema ? 'integer' : 'number',
          'minimum': ?minimum,
          'maximum': ?maximum,
        };
      case BooleanSchema():
        return {'type': 'boolean'};
      case NullSchema():
        return {'type': 'null'};
      case AnyJsonSchema():
        throw ArgumentError.value(
          schema,
          'schema',
          'FoundationModels cannot generate arbitrary JSON values.',
        );
    }
  }

  Map<String, Object?> _union(
    String title,
    _SchemaDefinitions definitions,
    List<Map<String, Object?>> variants,
  ) {
    definitions.add(title, {'title': title, 'anyOf': variants});
    return {r'$ref': '#/\$defs/$title'};
  }

  Map<String, Object?> _variant(
    String tag,
    String value,
    ObjectSchema schema,
    String unionTitle,
    _SchemaDefinitions definitions,
  ) {
    final name = '${schema.name ?? unionTitle}_$value';
    definitions.add(
      name,
      _encodeObjectSchema(
        schema,
        name,
        definitions,
        leading: {
          tag: StringSchema(oneOf: [value]),
        },
      ),
    );
    return {r'$ref': '#/\$defs/$name'};
  }
}

final class _SchemaDefinitions {
  final Map<String, Object?> values = {};

  void add(String name, Map<String, Object?> schema) {
    final existing = values[name];
    if (existing == null) {
      values[name] = schema;
      return;
    }
    if (const JsonEncoder().convert(existing) !=
        const JsonEncoder().convert(schema)) {
      throw ArgumentError.value(
        name,
        'schema.name',
        'Nested object schema names must map to a single shape.',
      );
    }
  }
}
