import 'dart:convert';

import 'package:seisei/seisei.dart';
import 'package:seisei_test/seisei_test.dart';
import 'package:test/test.dart';

const _note = ObjectSchema(name: 'Note', required: {'text': StringSchema()});

void main() {
  test('should replay a recorded run with no model', () async {
    final notes = <String>[];
    final save = Tool<String, String>(
      name: 'save',
      description: 'Saves a note.',
      input: _note,
      decode: (json) => json['text']! as String,
      effect: Effect.write,
      handler: (text) {
        notes.add(text);
        return 'saved';
      },
    );
    final request = GenerationRequest<String>(
      prompt: 'Remember milk.',
      decode: (raw) => raw! as String,
    );

    final recorded = SeiseiClient(
      provider: ScriptedProvider(
        id: 'model',
        replies: const [
          ScriptedReply.toolCalls([
            ToolCall(id: 'a', name: 'save', arguments: {'text': 'milk'}),
          ]),
          ScriptedReply.value('Saved.', deltas: ['Saved.']),
        ],
      ),
    ).run(request, tools: [save]);
    await for (final event in recorded.events) {
      if (event is ApprovalNeeded) {
        recorded.decide(event.call.id, const Decision.approve());
      }
    }
    final saved = RunLog.fromJson(
      jsonDecode(jsonEncode(recorded.log.toJson())) as Map<String, Object?>,
    );

    final replayed = await replayRun(
      saved,
      (client) => client.run(request, tools: [save]),
    );

    expect(await replayed.result, 'Saved.');
    expect(replayed.log.events, saved.events);
    expect(notes, ['milk', 'milk']);
  });
}
