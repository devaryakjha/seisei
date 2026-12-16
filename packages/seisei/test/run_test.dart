import 'dart:convert';

import 'package:seisei/seisei.dart';
import 'package:seisei_test/seisei_test.dart';
import 'package:test/test.dart';

const _city = ObjectSchema(name: 'City', required: {'city': StringSchema()});

final _weather = Tool<String, String>(
  name: 'weather',
  description: 'Current weather in a city.',
  input: _city,
  decode: (json) => json['city']! as String,
  effect: Effect.read,
  handler: (city) => 'sunny in $city',
);

final _saved = <String>[];
final _save = Tool<String, String>(
  name: 'save',
  description: 'Saves a note.',
  input: _city,
  decode: (json) => json['city']! as String,
  effect: Effect.write,
  handler: (city) {
    _saved.add(city);
    return 'saved';
  },
);

GenerationRequest<String> _request() => GenerationRequest<String>(
  prompt: 'Weather in Pune?',
  decode: (raw) => raw! as String,
);

ToolCall _call(String id, String tool, [String city = 'Pune']) =>
    ToolCall(id: id, name: tool, arguments: {'city': city});

void main() {
  setUp(_saved.clear);

  test(
    'should run read tools at once and wait for approval on writes',
    () async {
      final run = SeiseiClient(
        provider: ScriptedProvider(
          id: 'model',
          replies: [
            ScriptedReply.toolCalls([
              _call('a', 'weather'),
              _call('b', 'save'),
            ]),
            const ScriptedReply.value('Done.', deltas: ['Do', 'ne.']),
          ],
        ),
      ).run(_request(), tools: [_weather, _save]);

      await for (final event in run.events) {
        if (event is ApprovalNeeded) {
          expect(_saved, isEmpty);
          run.decide(event.call.id, const Decision.approve());
        }
      }

      expect(await run.result, 'Done.');
      expect(_saved, ['Pune']);
      expect(run.log.events.map((e) => e.type), [
        'step_finished',
        'tool_requested',
        'tool_finished',
        'tool_requested',
        'approval_needed',
        'approval_decided',
        'tool_finished',
        'text_delta',
        'text_delta',
        'step_finished',
        'run_finished',
      ]);
    },
  );

  test('should tell the model about denied calls and bad arguments', () async {
    final provider = ScriptedProvider(
      id: 'model',
      replies: [
        ScriptedReply.toolCalls([
          _call('a', 'save'),
          const ToolCall(id: 'b', name: 'weather'),
        ]),
        const ScriptedReply.value('Okay.'),
      ],
    );
    final run = SeiseiClient(provider: provider).run(
      _request(),
      tools: [_weather, _save],
      approve: const ApprovalPolicy(deny: {Effect.write}),
    );

    expect(await run.result, 'Okay.');
    expect(_saved, isEmpty);
    final results = provider.requests.last.messages
        .map((m) => m.toolResult)
        .nonNulls;
    expect(results.map((r) => r.isError), [true, true]);
  });

  test('should fail at the step limit and when cancelled', () async {
    final looping = SeiseiClient(
      provider: ScriptedProvider(
        id: 'model',
        replies: [
          ScriptedReply.toolCalls([_call('a', 'weather')]),
          ScriptedReply.toolCalls([_call('b', 'weather')]),
        ],
      ),
    ).run(_request(), tools: [_weather], maxSteps: 2);
    await expectLater(
      looping.result,
      throwsA(
        isA<SeiseiException>().having(
          (e) => e.code,
          'code',
          SeiseiErrorCode.toolStepLimitExceeded,
        ),
      ),
    );

    final waiting = SeiseiClient(
      provider: ScriptedProvider(
        id: 'model',
        replies: [
          ScriptedReply.toolCalls([_call('a', 'save')]),
        ],
      ),
    ).run(_request(), tools: [_save]);
    await waiting.events.firstWhere((e) => e is ApprovalNeeded);
    waiting.cancel();
    await expectLater(
      waiting.result,
      throwsA(
        isA<SeiseiException>().having(
          (e) => e.code,
          'code',
          SeiseiErrorCode.cancelled,
        ),
      ),
    );
    expect(_saved, isEmpty);
    expect(waiting.log.events.last, isA<RunFailed>());
  });

  test('should round-trip a run log through JSON', () async {
    final run = SeiseiClient(
      provider: ScriptedProvider(
        id: 'model',
        replies: [
          ScriptedReply.toolCalls([_call('a', 'weather')]),
          const ScriptedReply.value('Sunny.', deltas: ['Sunny.']),
        ],
      ),
    ).run(_request(), tools: [_weather]);
    await run.result;

    final log = RunLog([
      ...run.log.events,
      OutputPatch(step: 2, ops: [ValueOp.add('/tags/-', 'a/b')]),
    ]);
    final json = jsonDecode(jsonEncode(log.toJson())) as Map<String, Object?>;
    expect(json['version'], 2);
    expect(RunLog.fromJson(json), log);
    expect(
      () => RunLog.fromJson({...json, 'version': 1}),
      throwsA(
        isA<DecodeException>().having(
          (e) => e.code,
          'code',
          ResultCode.unsupportedVersion,
        ),
      ),
    );
    expect(
      () => RunEvent.fromJson(const {'type': 'surprise'}),
      throwsA(isA<DecodeException>().having((e) => e.path, 'path', '/type')),
    );
  });
}
