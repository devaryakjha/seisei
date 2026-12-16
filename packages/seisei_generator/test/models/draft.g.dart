// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'draft.dart';

// **************************************************************************
// SchemaGenerator
// **************************************************************************

final _$MessageVariants = <String, ObjectSchema>{
  'note': _$NoteMessageSchema,
  'image': _$ImageMessageSchema,
};

Message _$MessageFromJson(Map<String, Object?> json) => switch (json['kind']) {
  'note' => _$NoteMessageFromJson(json),
  'image' => _$ImageMessageFromJson(json),
  final value => throw SeiseiException(
    SeiseiErrorCode.decodeFailed,
    'Unknown Message discriminator: $value.',
    source: json,
  ),
};

final _$AuthorSchema = ObjectSchema(
  name: 'Author',
  description: 'A person credited on a draft.',
  required: {
    'name': StringSchema(
      pattern: '^[A-Z][a-z]+\$',
      description: 'Display name, capitalized.',
    ),
  },
  optional: {'email': StringSchema().nullable()},
);

Author _$AuthorFromJson(Map<String, Object?> json) => Author(
  name: json['name']! as String,
  email: switch (json['email']) {
    null => null,
    final value => value as String,
  },
);

final _$NoteMessageSchema = ObjectSchema(
  name: 'NoteMessage',
  description: 'A plain text note.',
  required: {'text': StringSchema()},
);

NoteMessage _$NoteMessageFromJson(Map<String, Object?> json) =>
    NoteMessage(text: json['text']! as String);

final _$ImageMessageSchema = ObjectSchema(
  name: 'ImageMessage',
  description: 'A link to an image.',
  required: {'url': StringSchema()},
  optional: {'width': IntegerSchema().nullable()},
);

ImageMessage _$ImageMessageFromJson(Map<String, Object?> json) => ImageMessage(
  url: json['url']! as String,
  width: switch (json['width']) {
    null => null,
    final value => value as int,
  },
);

final _$DraftSchema = ObjectSchema(
  name: 'Draft',
  description:
      'A short article drafted by the model.\n\nKeep it under three paragraphs.',
  required: {
    'title': StringSchema(description: 'Headline shown above the article.'),
    'author': _$AuthorSchema,
    'status': StringSchema(oneOf: ['draft', 'published']),
    'count': IntegerSchema(minimum: 0, maximum: 10),
    'score': NumberSchema(
      maximum: 1.0,
      description: 'Model confidence from 0 to 1.',
    ),
    'is_published': BooleanSchema(),
    'messages': ListSchema(TaggedSchema('kind', _$MessageVariants)),
  },
  optional: {
    'tags': ListSchema(StringSchema(), minItems: 1, maxItems: 3).nullable(),
    'reviewers': ListSchema(_$AuthorSchema),
    'summary': StringSchema().nullable(),
    'pinned': TaggedSchema('kind', _$MessageVariants).nullable(),
  },
);

Draft _$DraftFromJson(Map<String, Object?> json) => Draft(
  title: json['title']! as String,
  author: _$AuthorFromJson((json['author']! as Map).cast<String, Object?>()),
  status: Status.values.byName(json['status']! as String),
  count: json['count']! as int,
  score: (json['score']! as num).toDouble(),
  published: json['is_published']! as bool,
  messages: [
    for (final item in json['messages']! as List)
      _$MessageFromJson((item as Map).cast<String, Object?>()),
  ],
  tags: switch (json['tags']) {
    null => null,
    final value => [for (final item in value as List) item as String],
  },
  reviewers: switch (json['reviewers']) {
    null => const [],
    final value => [
      for (final item in value as List)
        _$AuthorFromJson((item as Map).cast<String, Object?>()),
    ],
  },
  summary: switch (json['summary']) {
    null => null,
    final value => value as String,
  },
  pinned: switch (json['pinned']) {
    null => null,
    final value => _$MessageFromJson((value as Map).cast<String, Object?>()),
  },
);
