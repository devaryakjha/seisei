import 'package:seisei/seisei.dart';
import 'package:seisei_openai/seisei_openai.dart';
import 'package:test/test.dart';

final _schema = ObjectSchema(
  name: 'Post draft',
  description: 'A post.',
  required: const {
    'title': StringSchema(pattern: r'^\S', description: 'Headline.'),
    'rating': IntegerSchema(minimum: 1, maximum: 5),
    'tags': ListSchema(StringSchema(), minItems: 1, maxItems: 3),
    'author': ObjectSchema(
      name: 'Author',
      required: {'name': StringSchema()},
      optional: {'email': StringSchema()},
    ),
  },
  optional: {
    'subtitle': const StringSchema(),
    'contact': const StringSchema().nullable(),
  },
);

void main() {
  group('OpenAiJsonSchemaEncoder', () {
    test('should encode a strict response format', () {
      final format = const OpenAiJsonSchemaEncoder().encodeResponseFormat(
        _schema,
      );

      final jsonSchema = format['json_schema']! as Map<String, Object?>;
      expect(format['type'], 'json_schema');
      expect(jsonSchema['name'], 'Post_draft');
      expect(jsonSchema['strict'], isTrue);
      final schema = jsonSchema['schema']! as Map<String, Object?>;
      final properties = schema['properties']! as Map<String, Object?>;
      expect(schema['description'], 'A post.');
      expect(schema['additionalProperties'], isFalse);
      expect(schema['required'], [
        'title',
        'rating',
        'tags',
        'author',
        'subtitle',
        'contact',
      ]);
      expect(properties['title'], {
        'type': 'string',
        'pattern': r'^\S',
        'description': 'Headline.',
      });
      expect(properties['subtitle'], {
        'anyOf': [
          {'type': 'string'},
          {'type': 'null'},
        ],
      });
      // Already nullable, so not wrapped again.
      expect(properties['contact'], {
        'anyOf': [
          {'type': 'string'},
          {'type': 'null'},
        ],
      });
      final author = properties['author']! as Map<String, Object?>;
      expect(author['required'], ['name', 'email']);
    });

    test('should leave optional fields out of required when not strict', () {
      final schema = const OpenAiJsonSchemaEncoder(
        strict: false,
      ).encodeSchema(_schema);

      final properties = schema['properties']! as Map<String, Object?>;
      expect(schema['required'], isNot(contains('subtitle')));
      expect(schema['required'], contains('title'));
      expect(properties['subtitle'], {'type': 'string'});
    });

    test('should accept strict output with null optional fields', () {
      final output = {
        'title': 'Hello',
        'subtitle': null,
        'rating': 3,
        'tags': ['a'],
        'author': {'name': 'Arya', 'email': null},
        'contact': null,
      };

      expect(_schema.accepts(output), isFalse);
      expect(
        const OpenAiJsonSchemaEncoder().outputSchema(_schema).validate(output),
        isEmpty,
      );
    });

    test('should sanitize response format names', () {
      expect(OpenAiJsonSchemaEncoder.responseFormatName(''), 'response');
      expect(OpenAiJsonSchemaEncoder.responseFormatName('a.b c'), 'a_b_c');
      expect(
        OpenAiJsonSchemaEncoder.responseFormatName('x' * 80).length,
        64,
      );
    });
  });
}
