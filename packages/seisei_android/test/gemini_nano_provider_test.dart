import 'dart:async';

import 'package:seisei/seisei.dart';
import 'package:seisei_android/seisei_android.dart';
import 'package:test/test.dart';

const _schema = ObjectSchema(
  name: 'Task',
  fields: {
    'title': ObjectField.string(),
    'priority': ObjectField.integer(minimum: 1, maximum: 3),
  },
);

GenerationRequest<Map<String, Object?>> _structured() {
  return GenerationRequest<Map<String, Object?>>.structured(
    prompt: 'Make a task.',
    schema: _schema,
    fromJson: (json) => json,
  );
}

void main() {
  group('availability', () {
    test('should report on-device capabilities when available', () async {
      final provider = GeminiNanoProvider(backend: _FakeBackend());

      final availability = await provider.availability();

      expect(availability.isAvailable, isTrue);
      expect(
        availability.capabilities,
        containsAll([
          ModelCapability.onDeviceInference,
          ModelCapability.streaming,
          ModelCapability.structuredGeneration,
        ]),
      );
      expect(
        availability.capabilities,
        isNot(contains(ModelCapability.toolCalling)),
      );
    });

    test('should map each platform status to a stable reason', () async {
      final expected = {
        GeminiNanoStatus.downloadable: 'gemini_nano_not_downloaded',
        GeminiNanoStatus.downloading: 'gemini_nano_downloading',
        GeminiNanoStatus.unavailable: 'gemini_nano_unsupported_device',
        GeminiNanoStatus.unsupportedOs: 'android_unsupported_os',
        GeminiNanoStatus.notReady: 'aicore_not_ready',
      };
      for (final MapEntry(key: status, value: reason) in expected.entries) {
        final provider = GeminiNanoProvider(
          backend: _FakeBackend(currentStatus: status),
        );

        final availability = await provider.availability();

        expect(availability.isAvailable, isFalse, reason: '$status');
        expect(availability.reason, reason);
      }
    });

    test('should fail generation with providerUnavailable', () async {
      final backend = _FakeBackend(
        currentStatus: GeminiNanoStatus.downloadable,
      );
      final provider = GeminiNanoProvider(backend: backend);

      await expectLater(
        provider.generate(
          GenerationRequest<String>(prompt: 'Hi', decode: (raw) => '$raw'),
        ),
        throwsA(
          isA<SeiseiException>().having(
            (error) => error.code,
            'code',
            SeiseiErrorCode.providerUnavailable,
          ),
        ),
      );
      expect(backend.prompts, isEmpty);
    });
  });

  group('structured output', () {
    test('should put the schema in the prompt and decode the reply', () async {
      final backend = _FakeBackend(
        replies: ['```json\n{"title": "Ship", "priority": 2}\n```'],
      );
      final provider = GeminiNanoProvider(backend: backend);

      final response = await provider.generate(_structured());

      expect(response.value, {'title': 'Ship', 'priority': 2});
      expect(backend.prompts.single, contains('"priority"'));
      expect(backend.prompts.single, endsWith('Make a task.'));
    });

    test('should retry once with the validation errors', () async {
      final backend = _FakeBackend(
        replies: [
          '{"title": "Ship", "priority": 9}',
          '{"title": "Ship", "priority": 3}',
        ],
      );
      final provider = GeminiNanoProvider(backend: backend);

      final response = await provider.generate(_structured());

      expect(response.value, {'title': 'Ship', 'priority': 3});
      expect(backend.prompts.last, contains('"priority": 9'));
    });

    test('should fail with decodeFailed after a second bad reply', () async {
      final backend = _FakeBackend(replies: ['not json', '{"title": 1}']);
      final provider = GeminiNanoProvider(backend: backend);

      await expectLater(
        provider.generate(_structured()),
        throwsA(
          isA<DecodeException>().having(
            (error) => error.source,
            'source',
            '{"title": 1}',
          ),
        ),
      );
    });
  });

  group('stream', () {
    test('should emit deltas then the validated value', () async {
      final backend = _FakeBackend(
        deltas: ['{"title": ', '"Ship", ', '"priority": 1}'],
      );
      final provider = GeminiNanoProvider(backend: backend);

      final chunks = await provider.stream(_structured()).toList();

      expect(chunks.where((chunk) => !chunk.isDone).map((c) => c.delta), [
        '{"title": ',
        '"Ship", ',
        '"priority": 1}',
      ]);
      expect(chunks.last.isDone, isTrue);
      expect(chunks.last.value, {'title': 'Ship', 'priority': 1});
    });

    test('should map native errors to providerUnavailable', () async {
      final backend = _FakeBackend(
        streamError: const GeminiNanoException('BUSY', 'Try later.'),
      );
      final provider = GeminiNanoProvider(backend: backend);

      await expectLater(
        provider
            .stream(
              GenerationRequest<String>(prompt: 'Hi', decode: (raw) => '$raw'),
            )
            .toList(),
        throwsA(
          isA<SeiseiException>()
              .having(
                (error) => error.code,
                'code',
                SeiseiErrorCode.providerUnavailable,
              )
              .having((error) => error.message, 'message', contains('BUSY')),
        ),
      );
    });
  });
}

final class _FakeBackend implements GeminiNanoBackend {
  _FakeBackend({
    this.currentStatus = GeminiNanoStatus.available,
    List<String> replies = const [],
    this.deltas = const [],
    this.streamError,
  }) : _replies = [...replies];

  final GeminiNanoStatus currentStatus;
  final List<String> _replies;
  final List<String> deltas;
  final GeminiNanoException? streamError;
  final prompts = <String>[];

  @override
  Future<GeminiNanoStatus> status(GeminiNanoConfig config) async =>
      currentStatus;

  @override
  Stream<GeminiNanoDownloadEvent> download(GeminiNanoConfig config) =>
      const Stream.empty();

  @override
  Future<void> warmup(GeminiNanoConfig config) async {}

  @override
  Future<String> generate(GeminiNanoRequest request) async {
    prompts.add(request.prompt);
    return _replies.removeAt(0);
  }

  @override
  Stream<String> stream(GeminiNanoRequest request) async* {
    prompts.add(request.prompt);
    if (streamError case final error?) throw error;
    yield* Stream.fromIterable(deltas);
  }
}
