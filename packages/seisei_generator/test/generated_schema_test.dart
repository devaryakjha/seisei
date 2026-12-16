import 'package:seisei/seisei.dart';
import 'package:test/test.dart';

import 'models/draft.dart';
import 'models/review.dart';

final _author = ObjectSchema(
  name: 'Author',
  description: 'A person credited on a draft.',
  required: const {
    'name': StringSchema(
      description: 'Display name, capitalized.',
      pattern: r'^[A-Z][a-z]+$',
    ),
  },
  optional: {'email': const StringSchema().nullable()},
);

final _messages = {
  'note': const ObjectSchema(
    name: 'NoteMessage',
    description: 'A plain text note.',
    required: {'text': StringSchema()},
  ),
  'image': ObjectSchema(
    name: 'ImageMessage',
    description: 'A link to an image.',
    required: const {'url': StringSchema()},
    optional: {'width': const IntegerSchema().nullable()},
  ),
};

final _message = Schema.tagged('kind', _messages);

final _draft = ObjectSchema(
  name: 'Draft',
  description:
      'A short article drafted by the model.\n\n'
      'Keep it under three paragraphs.',
  required: {
    'title': const StringSchema(
      description: 'Headline shown above the article.',
    ),
    'author': _author,
    'status': const StringSchema(oneOf: ['draft', 'published']),
    'count': const IntegerSchema(minimum: 0, maximum: 10),
    'score': const NumberSchema(
      description: 'Model confidence from 0 to 1.',
      maximum: 1,
    ),
    'is_published': const BooleanSchema(),
    'messages': ListSchema(_message),
  },
  optional: {
    'tags': const ListSchema(
      StringSchema(),
      minItems: 1,
      maxItems: 3,
    ).nullable(),
    'reviewers': ListSchema(_author),
    'summary': const StringSchema().nullable(),
    'pinned': _message.nullable(),
  },
);

final _review = ObjectSchema(
  name: 'Review',
  description: 'A review that refers to schemas declared in another library.',
  required: {
    'reviewer': _author,
    'verdict': const StringSchema(oneOf: ['draft', 'published']),
  },
  optional: {'note': _message.nullable()},
);

Map<String, Object?> _validDraft() => {
  'title': 'Launch notes',
  'author': {'name': 'Ada'},
  'status': 'published',
  'count': 3,
  'score': 1,
  'is_published': true,
  'messages': [
    {'kind': 'note', 'text': 'Ship it'},
    {'kind': 'image', 'url': 'https://example.com/a.png', 'width': 640},
  ],
};

final Matcher _decodeFailed = isA<SeiseiException>().having(
  (e) => e.code,
  'code',
  SeiseiErrorCode.decodeFailed,
);

Draft _decodeDraft(Object? value) =>
    Draft.schema.decodeOutput(value, Draft.fromJson);

void main() {
  group('generated schemas', () {
    test('should match the hand-written schemas', () {
      expect(Draft.schema.toJsonSchema(), _draft.toJsonSchema());
      expect(Author.schema.toJsonSchema(), _author.toJsonSchema());
      expect(
        Schema.tagged('kind', Message.variants).toJsonSchema(),
        _message.toJsonSchema(),
      );
    });

    test('should reference schemas declared in another library', () {
      expect(Review.schema.toJsonSchema(), _review.toJsonSchema());
    });

    test('should validate exactly like the hand-written schema', () {
      final invalid = {
        ..._validDraft(),
        'author': {'name': 'ada'},
        'count': 11,
        'tags': <String>[],
        'messages': [
          {'kind': 'video'},
        ],
      };

      expect(Draft.schema.validate(invalid), _draft.validate(invalid));
      expect(Draft.schema.validate(invalid), isNotEmpty);
    });
  });

  group('generated decoders', () {
    test('should decode every supported field shape', () {
      final draft = _decodeDraft({
        ..._validDraft(),
        'tags': ['ai', 'flutter'],
        'reviewers': [
          {'name': 'Grace', 'email': 'grace@example.com'},
        ],
        'summary': 'Short',
        'pinned': {'kind': 'note', 'text': 'Pinned'},
      });

      expect(draft.title, 'Launch notes');
      expect(draft.author.name, 'Ada');
      expect(draft.author.email, isNull);
      expect(draft.status, Status.published);
      expect(draft.count, 3);
      expect(draft.score, 1.0);
      expect(draft.published, isTrue);
      expect(draft.messages, hasLength(2));
      expect((draft.messages[0] as NoteMessage).text, 'Ship it');
      final image = draft.messages[1] as ImageMessage;
      expect(image.url, 'https://example.com/a.png');
      expect(image.width, 640);
      expect(draft.tags, ['ai', 'flutter']);
      expect(draft.reviewers.single.email, 'grace@example.com');
      expect(draft.summary, 'Short');
      expect((draft.pinned! as NoteMessage).text, 'Pinned');
    });

    test('should apply defaults and nulls for absent optional fields', () {
      final draft = _decodeDraft({..._validDraft(), 'summary': null});

      expect(draft.tags, isNull);
      expect(draft.reviewers, isEmpty);
      expect(draft.summary, isNull);
      expect(draft.pinned, isNull);
    });

    test('should decode maps that are not string keyed at the type level', () {
      final platformMap = <Object?, Object?>{
        ..._validDraft(),
        'author': <Object?, Object?>{'name': 'Ada'},
      };

      expect(_decodeDraft(platformMap).author.name, 'Ada');
    });

    test('should reject invalid output before decoding', () {
      expect(
        () => _decodeDraft({..._validDraft(), 'status': 'archived'}),
        throwsA(_decodeFailed),
      );
    });

    test('should reject an unknown discriminator in a direct decode', () {
      expect(
        () => Message.fromJson({'kind': 'video'}),
        throwsA(_decodeFailed),
      );
    });

    test('should decode positional and cross-library fields', () {
      final review = Review.schema.decodeOutput({
        'reviewer': {'name': 'Ada'},
        'verdict': 'draft',
        'note': {'kind': 'note', 'text': 'Looks good'},
      }, Review.fromJson);

      expect(review.reviewer.name, 'Ada');
      expect(review.verdict, Status.draft);
      expect((review.note! as NoteMessage).text, 'Looks good');
    });
  });
}
