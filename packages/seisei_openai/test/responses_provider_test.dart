@TestOn('vm')
library;

import 'package:seisei/seisei.dart';
import 'package:seisei_openai/seisei_openai.dart';
import 'package:seisei_test/seisei_test.dart';
import 'package:test/test.dart';

import 'support/fake_openai_server.dart';

const _schema = ObjectSchema(
  name: 'Answer',
  required: {'title': StringSchema()},
);

Map<String, Object?> _completed({Map<String, Object?>? incomplete}) => {
  'type': incomplete == null ? 'response.completed' : 'response.incomplete',
  'response': {
    'status': incomplete == null ? 'completed' : 'incomplete',
    'usage': {'input_tokens': 4, 'output_tokens': 6},
    'incomplete_details': ?incomplete,
  },
};

Map<String, Object?> _text(String delta) => {
  'type': 'response.output_text.delta',
  'delta': delta,
};

void main() {
  late FakeOpenAiServer server;
  late OpenAiResponsesProvider provider;

  setUp(() async {
    server = await FakeOpenAiServer.start();
    provider = OpenAiResponsesProvider(
      model: 'gpt-test',
      baseUrl: server.baseUrl,
      headersProvider: () => {'authorization': 'Bearer fresh'},
    );
  });

  tearDown(() async {
    provider.close();
    await server.close();
  });

  GenerationRequest<Map<String, Object?>> structured() =>
      GenerationRequest.structured(
        prompt: 'Name it',
        instructions: 'Be brief.',
        schema: _schema,
        fromJson: (json) => json,
        privacyPolicy: PrivacyPolicy.cloudAllowed,
      );

  test('should stream structured output without storing it', () async {
    server.enqueue(
      SseReply([_text('{"title":'), _text('"Hi"}'), _completed()]),
    );

    final chunks = await provider.stream(structured()).toList();

    expect(chunks.last.value, {'title': 'Hi'});
    expect(chunks.last.usage?.totalTokens, 10);
    expect(chunks.last.finishReason, FinishReason.stop);
    final request = server.requests.single;
    expect(request.uri.path, '/v1/responses');
    expect(request.headers.value('authorization'), 'Bearer fresh');
    expect(request.body, containsPair('store', false));
    expect(request.body, containsPair('stream', true));
    expect(request.body, containsPair('instructions', 'Be brief.'));
    expect(
      (request.body['text']! as Map)['format'],
      containsPair('type', 'json_schema'),
    );
  });

  test('should return tool calls and send their results back', () async {
    const tool = ToolDefinition(
      name: 'lookup',
      description: 'Looks things up.',
      parameters: {'type': 'object'},
    );
    final first = GenerationRequest<String>(
      prompt: 'Find x',
      decode: (raw) => raw as String? ?? '',
      tools: const [tool],
      privacyPolicy: PrivacyPolicy.cloudAllowed,
    );
    server
      ..enqueue(
        SseReply([
          const {
            'type': 'response.output_item.added',
            'item': {
              'type': 'function_call',
              'id': 'fc_1',
              'call_id': 'call_1',
              'name': 'lookup',
            },
          },
          const {
            'type': 'response.function_call_arguments.delta',
            'item_id': 'fc_1',
            'delta': '{"q":"x"}',
          },
          _completed(),
        ]),
      )
      ..enqueue(SseReply([_text('done'), _completed()]));
    final called = await provider.generate(first);
    expect(called.hasValue, isFalse);
    expect(called.toolCalls.single.arguments, {'q': 'x'});

    final answer = await provider.generate(
      first.appending([
        GenerationMessage.assistant(toolCalls: called.toolCalls),
        const GenerationMessage.toolResult(
          ToolResult(callId: 'call_1', name: 'lookup', content: 'found'),
        ),
      ]),
    );
    expect(answer.value, 'done');
    final input = server.requests.last.body['input']! as List<Object?>;
    expect(input.last, {
      'type': 'function_call_output',
      'call_id': 'call_1',
      'output': 'found',
    });
  });

  test('should fail when the stream ends before completing', () async {
    server.enqueue(SseReply([_text('{"title":"Hi"}')]));

    await expectLater(
      provider.generate(structured()),
      throwsSeiseiError(SeiseiErrorCode.providerUnavailable),
    );
  });

  test('should not retry when the ChatGPT plan limit is reached', () async {
    final limited = OpenAiResponsesProvider(
      model: 'gpt-test',
      baseUrl: server.baseUrl,
      retry: const OpenAiRetryPolicy(initialDelay: Duration.zero),
    );
    addTearDown(limited.close);
    server.enqueue(
      const JsonReply({
        'error': {
          'code': OpenAiResponsesProvider.planUsageLimitCode,
          'message': 'Limit reached.',
        },
      }, statusCode: 429),
    );

    final error = await limited
        .generate(structured())
        .then<Object?>((_) => null, onError: (Object e) => e);

    expect(error, isA<RateLimitedException>());
    final source = (error! as RateLimitedException).source;
    expect(
      (source! as OpenAiApiError).code,
      OpenAiResponsesProvider.planUsageLimitCode,
    );
    expect(server.requests, hasLength(1));
  });

  test('should fail when the response fails mid-stream', () async {
    server.enqueue(
      SseReply([
        _text('{"ti'),
        const {
          'type': 'response.failed',
          'response': {
            'error': {
              'code': OpenAiResponsesProvider.planUsageUnavailableCode,
              'message': 'Plan unavailable.',
            },
          },
        },
      ]),
    );

    await expectLater(
      provider.generate(structured()),
      throwsSeiseiError(SeiseiErrorCode.providerUnavailable),
    );
  });

  test('should report truncation when the output limit cuts JSON', () async {
    server.enqueue(
      SseReply([
        _text('{"title":"H'),
        _completed(incomplete: {'reason': 'max_output_tokens'}),
      ]),
    );

    await expectLater(
      provider.generate(structured()),
      throwsSeiseiError(SeiseiErrorCode.truncated),
    );
  });

  test('should refuse requests that must stay on the device', () async {
    await expectLater(
      provider.generate(
        GenerationRequest<String>(prompt: 'Hi', decode: (raw) => '$raw'),
      ),
      throwsA(isA<PrivacyPolicyRejectedException>()),
    );
  });
}
