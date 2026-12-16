import 'package:seisei/seisei.dart';
import 'package:tagflow/tagflow.dart';

/// Asks a model for a tagflow document as structured output.
///
/// The model fills in [schema]: `{"blocks": [...]}`, where each block has a
/// `type` and the fields of its tagflow JSON form, minus the `id`. Models
/// should not invent ids, so [decode] gives every block a stable id from
/// its position (`b0`, `b1`, `b1.0`, ...), decodes the result with
/// [TagflowJson] and applies a [ContentPolicy], because model output is
/// untrusted data.
///
/// ```dart
/// final run = client.run(
///   TagflowOutput.request(prompt: 'Plan a three-step morning routine.'),
/// );
/// final preview = run.outputDocument();
/// TagflowView(document: await run.result);
/// ```
abstract final class TagflowOutput {
  /// Name of the schema's root object.
  static const schemaName = 'TagflowDocument';

  /// The reply schema: `{"blocks": [...]}` of paragraphs, headings, lists,
  /// quotes, code, dividers, callouts and disclosures.
  ///
  /// Lists hold one line of text per item, and quotes, callouts and
  /// disclosures hold paragraphs, lists and code, because a schema for a
  /// model cannot describe an open-ended tree.
  static final ObjectSchema schema = ObjectSchema(
    name: schemaName,
    description: 'Rich content as tagflow blocks, in reading order.',
    required: {'blocks': Schema.list(_block)},
  );

  /// A request for a document about [prompt], decoded with [decode] under
  /// [policy].
  ///
  /// [instructions] are sent as written; the schema already tells the model
  /// what shape to write.
  static GenerationRequest<TagflowDocument> request({
    required String prompt,
    String? instructions,
    ContentPolicy policy = const ContentPolicy(),
    GenerationOptions options = const GenerationOptions(),
    PrivacyPolicy privacyPolicy = PrivacyPolicy.onDevicePreferred,
    List<ToolDefinition> tools = const [],
    Map<String, Object?> metadata = const {},
    Duration? timeout,
    CancellationToken? cancellation,
  }) => GenerationRequest<TagflowDocument>(
    prompt: prompt,
    schema: schema,
    decode: (output) => decode(output, policy: policy),
    instructions: instructions,
    options: options,
    privacyPolicy: privacyPolicy,
    tools: tools,
    metadata: metadata,
    timeout: timeout,
    cancellation: cancellation,
  );

  /// Turns a reply that matches [schema] into a document under [policy].
  ///
  /// Throws a [SeiseiException] with [SeiseiErrorCode.decodeFailed] when
  /// [output] does not match [schema].
  static TagflowDocument decode(
    Object? output, {
    ContentPolicy policy = const ContentPolicy(),
  }) {
    final json = schema.checkOutput(output);
    final blocks = json['blocks']! as List<Object?>;
    return policy.apply(TagflowDocument(blocks: decodeModelBlocks(blocks)));
  }
}

/// Decodes model-written [blocks] that each match the block schema of
/// [TagflowOutput.schema], giving them ids from their position. The caller
/// applies the content policy.
///
/// Throws a [SeiseiException] with [SeiseiErrorCode.decodeFailed] when
/// tagflow rejects a block.
List<Block> decodeModelBlocks(List<Object?> blocks) {
  final withIds = [
    for (final (i, block) in blocks.indexed) _withIds(block, 'b$i'),
  ];
  try {
    return TagflowJson.decodeBlocks(withIds, path: '/blocks');
  } on DecodeException catch (error) {
    throw SeiseiException(
      SeiseiErrorCode.decodeFailed,
      '${error.path}: ${error.message}',
      source: blocks,
    );
  }
}

/// Whether one model-written block matches the block schema of
/// [TagflowOutput.schema].
bool acceptsModelBlock(Object? block) => _block.accepts(block);

/// [block] in tagflow's JSON form: with [id] and ids for its children, and
/// each list item's text wrapped in an item holding one paragraph.
Object? _withIds(Object? block, String id) {
  if (block is! Map) return block;
  final json = {...block.cast<String, Object?>(), 'id': id};
  if (json['children'] case final List<Object?> children) {
    json['children'] = [
      for (final (i, child) in children.indexed) _withIds(child, '$id.$i'),
    ];
  }
  if (json['items'] case final List<Object?> items) {
    json['items'] = [
      for (final (i, item) in items.indexed)
        if (item case final Map<Object?, Object?> item)
          {
            'type': 'item',
            'id': '$id.$i',
            'checked': ?item['checked'],
            'children': [
              {'type': 'paragraph', 'id': '$id.$i.0', 'spans': item['spans']},
            ],
          }
        else
          item,
    ];
  }
  return json;
}

final Schema _spans = Schema.list(
  Schema.anyOf([
    const Schema.string(),
    Schema.object(
      required: {'text': const Schema.string()},
      optional: {
        'marks': Schema.list(
          Schema.string(oneOf: [for (final mark in Mark.values) mark.name]),
        ),
        'link': const Schema.string(description: 'An absolute URL.'),
      },
    ),
  ]),
  description:
      'Text runs. Plain text is a string; styled text or a link is '
      '{"text", "marks", "link"}.',
);

final Schema _list = Schema.object(
  required: {
    'items': Schema.list(
      Schema.object(
        required: {'spans': _spans},
        optional: {
          'checked': const Schema.boolean(
            description: 'Set only on task items.',
          ),
        },
      ),
    ),
  },
  optional: {'ordered': const Schema.boolean()},
);

final Schema _paragraph = Schema.object(required: {'spans': _spans});

const Schema _code = Schema.object(
  required: {'text': Schema.string()},
  optional: {'language': Schema.string()},
);

final Schema _children = Schema.list(
  Schema.tagged('type', {
    'paragraph': _paragraph,
    'list': _list,
    'code': _code,
  }),
);

final Schema _block = Schema.tagged('type', {
  'paragraph': _paragraph,
  'heading': Schema.object(
    required: {
      'level': const Schema.integer(minimum: 1, maximum: 6),
      'spans': _spans,
    },
  ),
  'list': _list,
  'quote': Schema.object(required: {'children': _children}),
  'code': _code,
  'divider': const Schema.object(),
  'callout': Schema.object(
    required: {
      'tone': Schema.string(
        oneOf: [for (final tone in CalloutTone.values) tone.name],
      ),
      'children': _children,
    },
    optional: {'title': _spans},
  ),
  'disclosure': Schema.object(
    required: {'summary': _spans, 'children': _children},
    optional: {'expanded': const Schema.boolean()},
  ),
});
