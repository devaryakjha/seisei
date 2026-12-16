import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' as flutter_test;
import 'package:seisei/seisei.dart';
import 'package:seisei_apple/seisei_apple.dart';
import 'package:seisei_apple_flutter/seisei_apple_flutter.dart';
import 'package:test/test.dart';

void main() {
  test('method channel backend maps native availability', () async {
    const channel = MethodChannel('test.seisei/availability');
    final binding = flutter_test.TestWidgetsFlutterBinding.ensureInitialized();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      expect(call.method, 'availability');
      return {'systemAvailable': true, 'reason': null};
    });
    addTearDown(() {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });

    final backend = MethodChannelAppleFoundationModelsBackend(channel: channel);
    final availability = await backend.availability();

    expect(availability.systemAvailable, isTrue);
    expect(availability.reason, isNull);
  });

  test(
    'method channel backend sends plain system generation requests',
    () async {
      const channel = MethodChannel('test.seisei/respond');
      final binding =
          flutter_test.TestWidgetsFlutterBinding.ensureInitialized();
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        expect(call.method, 'respond');
        expect(call.arguments, {
          'requestId': 0,
          'prompt': 'Hello',
          'mode': 'system',
        });
        return 'native-ok';
      });
      addTearDown(() {
        binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      });

      final backend = MethodChannelAppleFoundationModelsBackend(
        channel: channel,
      );
      final response = await backend.respond(
        const AppleFoundationModelsRequest(
          prompt: 'Hello',
          mode: AppleFoundationModelsMode.system,
        ),
      );

      expect(response, 'native-ok');
    },
  );

  test(
    'method channel backend forwards schema-backed generation requests',
    () async {
      const channel = MethodChannel('test.seisei/respond-schema');
      final binding =
          flutter_test.TestWidgetsFlutterBinding.ensureInitialized();
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        expect(call.method, 'respond');
        expect(call.arguments, {
          'requestId': 0,
          'prompt': 'Reply as JSON.',
          'mode': 'system',
          'schemaPath': '/tmp/schema.json',
        });
        return {'answer': 'native-ok'};
      });
      addTearDown(() {
        binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      });

      final backend = MethodChannelAppleFoundationModelsBackend(
        channel: channel,
      );
      final response = await backend.respond(
        const AppleFoundationModelsRequest(
          prompt: 'Reply as JSON.',
          mode: AppleFoundationModelsMode.system,
          schemaPath: '/tmp/schema.json',
        ),
      );

      expect(response, {'answer': 'native-ok'});
    },
  );

  group('method channel backend streams', () {
    const channel = MethodChannel('test.seisei/stream-method');
    const streamChannel = EventChannel('test.seisei/stream-events');
    late List<MethodCall> calls;
    late flutter_test.MockStreamHandlerEventSink events;
    var listens = 0;
    var cancels = 0;

    /// Answers `startStream` with [onStart], which sends the stream's events.
    void install(
      void Function(int requestId, Map<Object?, Object?> arguments) onStart,
    ) {
      calls = [];
      listens = 0;
      cancels = 0;
      final binding =
          flutter_test.TestWidgetsFlutterBinding.ensureInitialized();
      binding.defaultBinaryMessenger
        ..setMockStreamHandler(
          streamChannel,
          flutter_test.MockStreamHandler.inline(
            onListen: (_, sink) {
              listens++;
              events = sink;
            },
            onCancel: (_) => cancels++,
          ),
        )
        ..setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'startStream') {
            final arguments = call.arguments as Map<Object?, Object?>;
            onStart(arguments['requestId']! as int, arguments);
          }
          return null;
        });
      addTearDown(() {
        binding.defaultBinaryMessenger
          ..setMockStreamHandler(streamChannel, null)
          ..setMockMethodCallHandler(channel, null);
      });
    }

    MethodChannelAppleFoundationModelsBackend backend() {
      return MethodChannelAppleFoundationModelsBackend(
        channel: channel,
        streamChannel: streamChannel,
      );
    }

    const request = AppleFoundationModelsRequest(
      prompt: 'Hello',
      mode: AppleFoundationModelsMode.system,
      schema: {'type': 'object'},
    );

    test('should send chunks and a done event for its request id', () async {
      install((requestId, arguments) {
        expect(arguments, {
          'requestId': requestId,
          'prompt': 'Hello',
          'mode': 'system',
          'schema': '{"type":"object"}',
        });
        events
          ..success({'requestId': requestId, 'type': 'chunk', 'value': 'he'})
          // Events for other streams are ignored.
          ..success({'requestId': 99, 'type': 'chunk', 'value': 'x'})
          ..success({'requestId': requestId, 'type': 'chunk', 'value': 'llo'})
          ..success({'requestId': requestId, 'type': 'done', 'value': 'hello'});
      });

      final chunks = await backend().stream(request).toList();

      expect(chunks, [
        'he',
        'llo',
        {'done': true, 'value': 'hello'},
      ]);
      expect(cancels, 1, reason: 'the shared channel closes when idle');
    });

    test('should run two streams at once on one channel', () async {
      final started = <int>[];
      install((requestId, _) => started.add(requestId));
      final bridge = backend();

      final first = bridge.stream(request).toList();
      final second = bridge.stream(request).toList();
      await pumpEventQueue();
      expect(started, [0, 1]);
      expect(listens, 1);

      events
        ..success({'requestId': 1, 'type': 'chunk', 'value': 'b'})
        ..success({'requestId': 0, 'type': 'chunk', 'value': 'a'})
        ..success({'requestId': 1, 'type': 'done', 'value': 'b'})
        ..success({'requestId': 0, 'type': 'done', 'value': 'a'});

      expect(await first, [
        'a',
        {'done': true, 'value': 'a'},
      ]);
      expect(await second, [
        'b',
        {'done': true, 'value': 'b'},
      ]);
    });

    test('should cancel one stream and leave the other running', () async {
      install((_, _) {});
      final bridge = backend();

      final first = bridge.stream(request).listen((_) {});
      final second = bridge.stream(request).toList();
      await pumpEventQueue();

      await first.cancel();
      expect(
        calls.where((call) => call.method == 'cancel').map((c) => c.arguments),
        [
          {'requestId': 0},
        ],
      );
      expect(cancels, 0, reason: 'the other stream still listens');

      events.success({'requestId': 1, 'type': 'done', 'value': 'b'});
      expect(await second, [
        {'done': true, 'value': 'b'},
      ]);
    });

    test('should surface a native error as a backend exception', () async {
      install((requestId, _) {
        events.success({
          'requestId': requestId,
          'type': 'error',
          'code': 'rate_limited',
          'message': 'rateLimited',
        });
      });

      await expectLater(
        backend().stream(request).toList(),
        throwsA(
          isA<AppleFoundationModelsBackendException>().having(
            (e) => e.code,
            'code',
            'rate_limited',
          ),
        ),
      );
    });

    test('should fail a stream on an unknown event type', () async {
      install((requestId, _) {
        events.success({'requestId': requestId, 'type': 'progress'});
      });

      await expectLater(
        backend().stream(request).toList(),
        throwsA(isA<DecodeException>()),
      );
    });
  });

  test(
    'method channel backend sends session ids and closes sessions',
    () async {
      const channel = MethodChannel('test.seisei/sessions');
      final calls = <MethodCall>[];
      final binding =
          flutter_test.TestWidgetsFlutterBinding.ensureInitialized();
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call);
        return 'ok';
      });
      addTearDown(() {
        binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      });

      final backend = MethodChannelAppleFoundationModelsBackend(
        channel: channel,
      );
      await backend.respond(
        const AppleFoundationModelsRequest(
          prompt: 'Hi',
          mode: AppleFoundationModelsMode.system,
          sessionId: 'chat',
        ),
      );
      await backend.closeSession('chat');

      expect(calls.first.arguments, containsPair('sessionId', 'chat'));
      expect(calls.last.method, 'closeSession');
      expect(calls.last.arguments, {'sessionId': 'chat'});
    },
  );

  test('method channel backend rejects respond for a stream request', () {
    final backend = MethodChannelAppleFoundationModelsBackend(
      channel: const MethodChannel('test.seisei/rejects'),
    );

    expect(
      () => backend.respond(
        const AppleFoundationModelsRequest(
          prompt: 'Hello',
          mode: AppleFoundationModelsMode.system,
          stream: true,
        ),
      ),
      throwsUnsupportedError,
    );
  });

  test('method channel backend should cancel an aborted respond', () async {
    const channel = MethodChannel('test.seisei/cancel');
    final binding = flutter_test.TestWidgetsFlutterBinding.ensureInitialized();
    final reply = Completer<Object?>();
    final calls = <MethodCall>[];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call);
      if (call.method == 'cancel') {
        reply.complete('late');
        return null;
      }
      return reply.future;
    });
    addTearDown(() {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });
    final abort = Completer<void>();

    final response =
        MethodChannelAppleFoundationModelsBackend(
          channel: channel,
        ).respond(
          AppleFoundationModelsRequest(
            prompt: 'Hi',
            mode: AppleFoundationModelsMode.system,
            abortTrigger: abort.future,
          ),
        );
    abort.complete();
    await response;

    expect(calls.map((call) => call.method), ['respond', 'cancel']);
    expect(calls.last.arguments, {'requestId': 0});
  });
}
