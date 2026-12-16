// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'review.dart';

// **************************************************************************
// SchemaGenerator
// **************************************************************************

final _$ReviewSchema = ObjectSchema(
  name: 'Review',
  description: 'A review that refers to schemas declared in another library.',
  required: {
    'reviewer': Author.schema,
    'verdict': StringSchema(oneOf: ['draft', 'published']),
  },
  optional: {'note': TaggedSchema('kind', Message.variants).nullable()},
);

Review _$ReviewFromJson(Map<String, Object?> json) => Review(
  Author.fromJson((json['reviewer']! as Map).cast<String, Object?>()),
  verdict: Status.values.byName(json['verdict']! as String),
  note: switch (json['note']) {
    null => null,
    final value => Message.fromJson((value as Map).cast<String, Object?>()),
  },
);
