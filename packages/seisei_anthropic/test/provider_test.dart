@TestOn('vm')
library;

import 'package:seisei/seisei.dart';
import 'package:seisei_anthropic/seisei_anthropic.dart';
import 'package:test/test.dart';

import 'support/fake_anthropic_server.dart';

void main() {
  late FakeAnthropicServer server;
  late AnthropicProvider provider;

  setUp(() async {
    server = await FakeAnthropicServer.start();
    provider = AnthropicProvider(
      model: 'claude-sonnet-5-5',
      apiKey: 'sk-ant-test',
      baseUrl: server.baseUrl,
    );
  });

  tearDown(() async {
    provider.close();
    await server.close();
  });

  test('should generate text and send the Messages API shape', () async {
    server.enqueue(
      FakeReply.json(
        messageBody([
          {'type': 'text', 'text': 'Hi there'},
        ]),
      ),
    );

    final response = await provider.generate(
      GenerationRequest<String>(
        prompt: 'Say hi',
        instructions: 'Be brief.',
        decode: (raw) => raw! as String,
        privacyPolicy: PrivacyPolicy.cloudAllowed,
      ),
    );

    expect(response.value, 'Hi there');
    expect(response.finishReason, FinishReason.stop);
    expect(response.usage?.totalTokens, 8);
    final request = server.requests.single;
    expect(request.headers.value('x-api-key'), 'sk-ant-test');
    expect(
      request.headers.value('anthropic-version'),
      AnthropicProvider.defaultApiVersion,
    );
    expect(request.body['model'], 'claude-sonnet-5-5');
    expect(request.body['system'], 'Be brief.');
    expect(request.body['max_tokens'], 16000);
    expect(request.body['messages'], [
      {
        'role': 'user',
        'content': [
          {'type': 'text', 'text': 'Say hi'},
        ],
      },
    ]);
  });

  test('should request and validate structured output', () async {
    const schema = ObjectSchema(
      name: 'Draft',
      fields: {
        'title': ObjectField.string(),
        'tags': ObjectField.string(isArray: true, isRequired: false),
      },
    );
    server.enqueue(
      FakeReply.json(
        messageBody([
          {'type': 'text', 'text': '{"title":"Hello"}'},
        ]),
      ),
    );

    final response = await provider.generate(
      GenerationRequest<Map<String, Object?>>(
        prompt: 'Draft a post',
        schema: schema,
        decode: (raw) => Map<String, Object?>.from(raw! as Map),
        privacyPolicy: PrivacyPolicy.cloudAllowed,
      ),
    );

    expect(response.value, {'title': 'Hello'});
    expect(server.requests.single.body['output_config'], {
      'format': {
        'type': 'json_schema',
        'schema': {
          'type': 'object',
          'properties': {
            'title': {'type': 'string'},
            'tags': {
              'type': 'array',
              'items': {'type': 'string'},
            },
          },
          'required': ['title'],
          'additionalProperties': false,
        },
      },
    });
  });

  test('should stream text, then a tool call, and replay it', () async {
    const tool = ToolDefinition(
      name: 'get_weather',
      description: 'Weather for a city.',
      parameters: {
        'type': 'object',
        'properties': {
          'city': {'type': 'string'},
        },
      },
    );
    server.enqueue(
      const FakeReply.sse([
        {
          'type': 'message_start',
          'message': {
            'model': 'claude-sonnet-5-5',
            'usage': {'input_tokens': 4, 'output_tokens': 1},
          },
        },
        {
          'type': 'content_block_start',
          'index': 0,
          'content_block': {'type': 'thinking', 'thinking': ''},
        },
        {
          'type': 'content_block_delta',
          'index': 0,
          'delta': {'type': 'signature_delta', 'signature': 'sig'},
        },
        {
          'type': 'content_block_start',
          'index': 1,
          'content_block': {'type': 'text', 'text': ''},
        },
        {
          'type': 'content_block_delta',
          'index': 1,
          'delta': {'type': 'text_delta', 'text': 'Checking.'},
        },
        {
          'type': 'content_block_start',
          'index': 2,
          'content_block': {
            'type': 'tool_use',
            'id': 'toolu_1',
            'name': 'get_weather',
            'input': <String, Object?>{},
          },
        },
        {
          'type': 'content_block_delta',
          'index': 2,
          'delta': {'type': 'input_json_delta', 'partial_json': '{"city":'},
        },
        {
          'type': 'content_block_delta',
          'index': 2,
          'delta': {'type': 'input_json_delta', 'partial_json': '"Pune"}'},
        },
        {
          'type': 'message_delta',
          'delta': {'stop_reason': 'tool_use'},
          'usage': {'output_tokens': 9},
        },
        {'type': 'message_stop'},
      ]),
    );

    final chunks = await provider
        .stream(
          GenerationRequest<String>(
            prompt: 'Weather in Pune?',
            tools: const [tool],
            decode: (raw) => raw as String? ?? '',
            privacyPolicy: PrivacyPolicy.cloudAllowed,
          ),
        )
        .toList();

    expect(chunks.first.delta, 'Checking.');
    final last = chunks.last;
    expect(last.isDone, isTrue);
    expect(last.finishReason, FinishReason.toolCalls);
    expect(last.usage?.outputTokens, 9);
    expect(last.toolCalls, [
      const ToolCall(
        id: 'toolu_1',
        name: 'get_weather',
        arguments: {'city': 'Pune'},
      ),
    ]);
    expect(server.requests.single.body['tools'], [
      {
        'name': 'get_weather',
        'description': 'Weather for a city.',
        'input_schema': tool.parameters,
      },
    ]);

    // The next turn sends the assistant reply back with its thinking block.
    server.enqueue(
      FakeReply.json(
        messageBody([
          {'type': 'text', 'text': 'Sunny.'},
        ]),
      ),
    );
    await provider.generate(
      GenerationRequest<String>.conversation(
        messages: [
          const GenerationMessage.user('Weather in Pune?'),
          GenerationMessage.assistant(
            text: 'Checking.',
            toolCalls: last.toolCalls,
          ),
          const GenerationMessage.toolResult(
            ToolResult(
              callId: 'toolu_1',
              name: 'get_weather',
              content: 'Sunny',
            ),
          ),
        ],
        tools: const [tool],
        decode: (raw) => raw! as String,
        privacyPolicy: PrivacyPolicy.cloudAllowed,
      ),
    );
    final messages = server.requests.last.body['messages']! as List;
    expect(messages[1], {
      'role': 'assistant',
      'content': [
        {'type': 'thinking', 'thinking': '', 'signature': 'sig'},
        {'type': 'text', 'text': 'Checking.'},
        {
          'type': 'tool_use',
          'id': 'toolu_1',
          'name': 'get_weather',
          'input': {'city': 'Pune'},
        },
      ],
    });
    expect(messages[2], {
      'role': 'user',
      'content': [
        {'type': 'tool_result', 'tool_use_id': 'toolu_1', 'content': 'Sunny'},
      ],
    });
  });

  test('should map HTTP 429 to rateLimited with retryAfter', () async {
    server.enqueue(
      const FakeReply.json(
        {
          'type': 'error',
          'error': {'type': 'rate_limit_error', 'message': 'Slow down'},
        },
        statusCode: 429,
        headers: {'retry-after': '7'},
      ),
    );

    final failure = provider.generate(
      GenerationRequest<String>(
        prompt: 'Say hi',
        decode: (raw) => raw! as String,
        privacyPolicy: PrivacyPolicy.cloudAllowed,
      ),
    );

    await expectLater(
      failure,
      throwsA(
        isA<RateLimitedException>()
            .having((e) => e.code, 'code', SeiseiErrorCode.rateLimited)
            .having(
              (e) => e.retryAfter,
              'retryAfter',
              const Duration(seconds: 7),
            )
            .having((e) => e.message, 'message', isNot(contains('sk-ant'))),
      ),
    );
  });
}
