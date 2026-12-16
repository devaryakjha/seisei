import 'package:seisei/seisei.dart';
import 'package:seisei_tagflow/seisei_tagflow.dart';
import 'package:seisei_test/seisei_test.dart';
import 'package:tagflow/tagflow.dart';
import 'package:test/test.dart';

void main() {
  test('should stream a run answer into a Markdown document', () async {
    final client = SeiseiClient(
      provider: ScriptedProvider(
        id: 'scripted',
        replies: [
          const ScriptedReply.value(
            'done',
            deltas: ['# Plan\n\n', 'Walk the ', '[dog](javascript:x).'],
          ),
        ],
      ),
    );
    final answer = client
        .run(GenerationRequest(prompt: 'Plan', decode: (raw) => '$raw'))
        .markdownDocument();

    final last = await answer.updates.last;

    expect(last.isClosed, isTrue);
    final [heading, paragraph] = answer.document.blocks;
    expect(
      heading,
      HeadingBlock(id: 'b0', level: 1, spans: [Span('Plan')]),
    );
    final spans = (paragraph as ParagraphBlock).spans;
    expect(plainText(spans), 'Walk the dog.');
    expect(spans.map((span) => span.link), everyElement(isNull));
  });

  test('should decode a structured reply with ids and the policy', () async {
    final client = SeiseiClient(
      provider: ScriptedProvider(
        id: 'scripted',
        replies: [
          const ScriptedReply.value({
            'blocks': [
              {
                'type': 'heading',
                'level': 2,
                'spans': ['Steps'],
              },
              {
                'type': 'list',
                'ordered': null,
                'items': [
                  {
                    'spans': [
                      {'text': 'Open', 'link': 'javascript:alert(1)'},
                    ],
                    'checked': false,
                  },
                ],
              },
            ],
          }),
        ],
      ),
    );

    final response = await client.generate(
      TagflowOutput.request(prompt: 'Steps'),
    );
    final document = response.value;

    expect(document.blocks, [
      HeadingBlock(id: 'b0', level: 2, spans: [Span('Steps')]),
      ListBlock(
        id: 'b1',
        items: [
          ListItem(
            id: 'b1.0',
            checked: false,
            children: [
              ParagraphBlock(id: 'b1.0.0', spans: [Span('Open')]),
            ],
          ),
        ],
      ),
    ]);
  });

  test('should turn streamed output ops into document patches', () {
    final stream = TagflowOutputStream();
    final updates = <TagflowOutputUpdate>[];
    stream.updates.listen(updates.add);

    stream
      ..add([ValueOp.add('/blocks', <Object?>[])])
      ..add([
        ValueOp.add('/blocks/-', {
          'type': 'paragraph',
          'spans': ['Hel'],
        }),
      ])
      ..add([ValueOp.replace('/blocks/0/spans/0', 'Hello')])
      // Not a valid block yet: a heading without its level.
      ..add([
        ValueOp.add('/blocks/-', {'type': 'heading'}),
      ])
      ..add([ValueOp.add('/blocks/1/level', 2)])
      ..add([
        ValueOp.add('/blocks/1/spans', ['Next']),
      ])
      ..close();

    expect([for (final u in updates) u.patch.ops.length], [1, 1, 1, 0]);
    expect(stream.document.revision, 3);
    expect(stream.document.blocks, [
      ParagraphBlock(id: 'b0', spans: [Span('Hello')]),
      HeadingBlock(id: 'b1', level: 2, spans: [Span('Next')]),
    ]);
    expect(updates.last.isClosed, isTrue);
  });

  test('should fail an invalid structured reply with decodeFailed', () {
    expect(
      () => TagflowOutput.decode({
        'blocks': [
          {'type': 'image', 'url': 'https://example.com/a.png'},
        ],
      }),
      throwsA(
        isA<SeiseiException>().having(
          (error) => error.code,
          'code',
          SeiseiErrorCode.decodeFailed,
        ),
      ),
    );
  });
}
