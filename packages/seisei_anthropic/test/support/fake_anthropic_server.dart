import 'dart:convert';
import 'dart:io';

/// A request the fake server received.
final class RecordedRequest {
  RecordedRequest({required this.headers, required this.body});

  final HttpHeaders headers;
  final Map<String, Object?> body;
}

/// A scripted reply: a JSON body, or server-sent events when [events] is
/// set.
final class FakeReply {
  const FakeReply.json(
    this.body, {
    this.statusCode = 200,
    this.headers = const {},
  }) : events = null;

  const FakeReply.sse(List<Map<String, Object?>> this.events)
    : body = null,
      statusCode = 200,
      headers = const {};

  final Object? body;
  final List<Map<String, Object?>>? events;
  final int statusCode;
  final Map<String, String> headers;
}

/// Local server that replays scripted Messages API replies.
final class FakeAnthropicServer {
  FakeAnthropicServer._(this._server) {
    _server.listen(_handle);
  }

  static Future<FakeAnthropicServer> start() async => FakeAnthropicServer._(
    await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
  );

  final HttpServer _server;
  final List<FakeReply> _replies = [];
  final List<RecordedRequest> requests = [];

  Uri get baseUrl => Uri.parse('http://127.0.0.1:${_server.port}/v1');

  void enqueue(FakeReply reply) => _replies.add(reply);

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final source = await utf8.decoder.bind(request).join();
    requests.add(
      RecordedRequest(
        headers: request.headers,
        body: jsonDecode(source) as Map<String, Object?>,
      ),
    );
    final response = request.response;
    final reply = _replies.removeAt(0);
    response.statusCode = reply.statusCode;
    reply.headers.forEach(response.headers.set);
    if (reply.events case final events?) {
      response.headers.contentType = ContentType('text', 'event-stream');
      for (final event in events) {
        response.write(
          'event: ${event['type']}\ndata: ${jsonEncode(event)}\n\n',
        );
        await response.flush();
      }
    } else {
      response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(reply.body));
    }
    await response.close();
  }
}

/// A non-streamed Messages API reply.
Map<String, Object?> messageBody(
  List<Map<String, Object?>> content, {
  String stopReason = 'end_turn',
}) => {
  'id': 'msg_1',
  'type': 'message',
  'role': 'assistant',
  'model': 'claude-sonnet-5-5',
  'content': content,
  'stop_reason': stopReason,
  'usage': {'input_tokens': 3, 'output_tokens': 5},
};
