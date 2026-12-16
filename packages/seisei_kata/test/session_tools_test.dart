import 'package:kata/agent.dart';
import 'package:kata/kata.dart';
import 'package:seisei/seisei.dart';
import 'package:seisei_kata/seisei_kata.dart';
import 'package:seisei_test/seisei_test.dart';
import 'package:test/test.dart';

const tiles = [
  ArrangementTile(
    id: 'news',
    label: 'News',
    placement: GridPlacement(column: 0, row: 0, width: 4, height: 2),
  ),
  ArrangementTile(
    id: 'weather',
    label: 'Weather',
    placement: GridPlacement(column: 4, row: 0, width: 3),
  ),
];

void main() {
  late Arrangement board;
  late AgentSession session;
  setUp(() {
    board = Arrangement.grid(tiles: tiles);
    session = AgentSession(
      grants: {
        'board': board.grant(
          visible: ['news', 'weather'],
          writable: ['weather'],
        ),
      },
    );
    addTearDown(board.dispose);
  });

  Map<String, Object?> apply(Object intent, int revision) => {
    'grant': 'board',
    'revision': revision,
    'intent': intent,
  };

  test('should move a tile when the model calls the apply tool', () async {
    final client = SeiseiClient(
      provider: ScriptedProvider(
        id: 'scripted',
        replies: [
          ScriptedReply.toolCalls([
            ToolCall(
              id: '1',
              name: 'kata_apply',
              arguments: apply({
                'type': 'arrangement.grab',
                'id': 'weather',
              }, 0),
            ),
          ]),
          const ScriptedReply.value('done'),
        ],
      ),
    );
    final run = client.run(
      GenerationRequest(
        prompt: 'Grab the weather tile',
        decode: (raw) => '$raw',
      ),
      tools: session.tools(),
      approve: ApprovalPolicy.allowAll,
    );
    await run.result;

    final finished = run.log.events.whereType<ToolFinished>().single;
    final content = finished.result.content! as Map<String, Object?>;
    expect(content['code'], 'changed');
    expect(board.state.grabbed, 'weather');
  });

  test('should report denied and stale requests as results', () async {
    final tools = {for (final tool in session.tools()) tool.name: tool};
    Future<Map<String, Object?>> call(Map<String, Object?> args) async =>
        (await tools['kata_apply']!.invoke(
              ToolCall(id: '1', name: 'kata_apply', arguments: args),
            )).content!
            as Map<String, Object?>;

    expect(
      (await call(
        apply({'type': 'arrangement.grab', 'id': 'news'}, 0),
      ))['code'],
      'denied',
    );
    final stale = await call(
      apply({'type': 'arrangement.grab', 'id': 'weather'}, 9),
    );
    expect(stale['code'], 'stale');
    expect((stale['grants']! as Map<String, Object?>).keys, ['board']);

    session.revoke();
    final described = await tools['kata_describe']!.invoke(
      const ToolCall(id: '2', name: 'kata_describe'),
    );
    expect(described.content, {'code': 'revoked'});
  });
}
