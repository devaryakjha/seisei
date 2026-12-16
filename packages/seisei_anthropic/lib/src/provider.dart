import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' as http_parser;
import 'package:seisei/seisei.dart';
import 'package:seisei_anthropic/src/json_schema.dart';
import 'package:seisei_anthropic/src/message.dart';
import 'package:seisei_anthropic/src/partial_json.dart';
import 'package:seisei_anthropic/src/retry.dart';

/// Seisei provider for the Anthropic Messages API (`POST /v1/messages`).
///
/// It is a cloud provider: it never reports
/// [ModelCapability.onDeviceInference] and only serves requests whose
/// [GenerationRequest.privacyPolicy] is [PrivacyPolicy.cloudAllowed].
///
/// The API key is the app's to supply, for example the user's own key. The
/// provider sends it in the `x-api-key` header and never logs it or puts it
/// in an error message.
final class AnthropicProvider implements SeiseiProvider {
  /// Creates a provider for [model], such as `claude-sonnet-5-5`.
  ///
  /// [baseUrl] defaults to the Anthropic API; point it at a proxy that
  /// speaks the same API if you have one. [maxOutputTokens] is the
  /// `max_tokens` sent when the request's
  /// [GenerationOptions.maxOutputTokens] is not set; the API requires one.
  ///
  /// [capabilities] lists what the model supports. It defaults to
  /// [defaultCapabilities]. [ModelCapability.onDeviceInference] is always
  /// removed.
  AnthropicProvider({
    required this.model,
    required String apiKey,
    Uri? baseUrl,
    this.apiVersion = defaultApiVersion,
    this.maxOutputTokens = 16000,
    this.headers = const {},
    this.retry,
    this.id = 'anthropic',
    Set<ModelCapability>? capabilities,
    http.Client? httpClient,
  }) : _apiKey = apiKey,
       baseUrl = baseUrl ?? defaultBaseUrl,
       capabilities = Set.unmodifiable(
         (capabilities ?? defaultCapabilities).difference({
           ModelCapability.onDeviceInference,
         }),
       ),
       _client = httpClient ?? http.Client(),
       _ownsClient = httpClient == null;

  /// The Anthropic API base URL.
  static final Uri defaultBaseUrl = Uri.parse('https://api.anthropic.com/v1');

  /// The `anthropic-version` header sent by default.
  ///
  /// This version rejects `temperature`, so the provider does not send
  /// [GenerationOptions.temperature].
  static const defaultApiVersion = '2026-10-21';

  /// Capabilities reported when none are configured.
  static final Set<ModelCapability> defaultCapabilities = Set.unmodifiable({
    ModelCapability.structuredGeneration,
    ModelCapability.streaming,
    ModelCapability.toolCalling,
    ModelCapability.multiTurn,
    ModelCapability.stopSequences,
  });

  /// [GenerationRequest.metadata] key for extra request body fields Seisei
  /// has no typed option for, such as `thinking` or
  /// `output_config: {'effort': 'low'}`. They are merged into the body
  /// before Seisei's own fields; `output_config` is merged key by key.
  static const requestOptionsMetadataKey = 'seisei.anthropic.requestOptions';

  /// [GenerationResponse.metadata] key for the stop reason.
  static const stopReasonMetadataKey = 'seisei.anthropic.stopReason';

  /// [GenerationResponse.metadata] key for reported token usage.
  static const usageMetadataKey = 'seisei.anthropic.usage';

  @override
  final String id;

  /// Model name sent with every request.
  final String model;

  /// Base URL that `messages` is resolved against.
  final Uri baseUrl;

  /// The `anthropic-version` header value.
  final String apiVersion;

  /// `max_tokens` used when the request does not set one.
  final int maxOutputTokens;

  /// Extra headers sent with every request, such as `anthropic-beta`.
  final Map<String, String> headers;

  /// Retries for rate limits and transient server errors, or `null` to fail
  /// on the first error.
  final AnthropicRetryPolicy? retry;

  /// Capabilities of the configured model.
  final Set<ModelCapability> capabilities;

  final String _apiKey;
  final http.Client _client;
  final bool _ownsClient;

  /// Content of recent replies that called tools, keyed by the first tool
  /// call id, so a tool loop can send them back with their `thinking`
  /// blocks, which [GenerationMessage] does not carry.
  final _replayed = <String, List<Map<String, Object?>>>{};
  static const _replayLimit = 32;

  /// The Messages API URL requests are sent to.
  Uri get messagesUrl {
    final path = baseUrl.path.endsWith('/')
        ? '${baseUrl.path}messages'
        : '${baseUrl.path}/messages';
    return baseUrl.replace(path: path);
  }

  /// Closes the HTTP client if this provider created it.
  void close() {
    if (_ownsClient) _client.close();
  }

  /// Reports configuration readiness without contacting the API.
  @override
  Future<ProviderAvailability> availability() async {
    if (model.trim().isEmpty) {
      return const ProviderAvailability.unavailable(
        'No model is configured for the Anthropic provider.',
      );
    }
    if (_apiKey.trim().isEmpty) {
      return const ProviderAvailability.unavailable(
        'No API key is configured for the Anthropic provider.',
      );
    }
    return ProviderAvailability.available(capabilities: capabilities);
  }

  @override
  Future<GenerationResponse<T>> generate<T>(
    GenerationRequest<T> request,
  ) async {
    await _check(request);
    final abort = GenerationAbort(
      timeout: request.timeout,
      cancellation: request.cancellation,
    );
    final String body;
    try {
      final response = await _send(request, stream: false, abort: abort);
      body = await abort.guard(response.stream.bytesToString());
    } on SeiseiException {
      rethrow;
    } on Object catch (error) {
      throw abort.isAborted ? abort.exception : _unreachable(error);
    } finally {
      abort.close();
    }

    final decoded = _decodeJson(body);
    if (decoded is! Map) {
      throw const SeiseiException(
        SeiseiErrorCode.decodeFailed,
        'The Anthropic response is not a JSON object.',
      );
    }
    final content = [
      if (decoded['content'] case final List<Object?> blocks)
        for (final block in blocks.whereType<Map<Object?, Object?>>())
          _stringKeyed(block),
    ];
    final message = _message(
      content: content,
      stopReason: decoded['stop_reason'] as String?,
      model: decoded['model'] as String?,
      usage: switch (decoded['usage']) {
        final Map<Object?, Object?> usage => _stringKeyed(usage),
        _ => const {},
      },
      raw: decoded,
    );
    return _response(request, message);
  }

  @override
  Stream<GenerationChunk<T>> stream<T>(GenerationRequest<T> request) async* {
    await _check(request, additional: {ModelCapability.streaming});
    final abort = GenerationAbort(
      timeout: request.timeout,
      cancellation: request.cancellation,
    );
    try {
      yield* _stream(request, abort);
    } finally {
      abort.close();
    }
  }

  Stream<GenerationChunk<T>> _stream<T>(
    GenerationRequest<T> request,
    GenerationAbort abort,
  ) async* {
    final response = await _send(request, stream: true, abort: abort);
    final blocks = SplayTreeMap<int, _BlockBuilder>();
    final parser = request.schema == null ? null : PartialJsonParser();
    Object? previousSnapshot;
    String? stopReason;
    String? responseModel;
    final usage = <String, Object?>{};

    await for (final data in _serverSentData(
      response.stream,
      onError: (error) => abort.isAborted
          ? abort.exception
          : SeiseiException(
              SeiseiErrorCode.providerUnavailable,
              'The connection to $messagesUrl was lost while streaming.',
              source: error,
            ),
    )) {
      final event = _decodeJson(data);
      if (event is! Map) continue;
      switch (event['type']) {
        case 'error':
          throw _apiError(event['error'], fallbackStatus: null);
        case 'message_start':
          final message = event['message'];
          if (message is Map) {
            responseModel = message['model'] as String?;
            if (message['usage'] case final Map<Object?, Object?> start) {
              usage.addAll(_stringKeyed(start));
            }
          }
        case 'content_block_start':
          final index = event['index'] as int? ?? blocks.length;
          if (event['content_block'] case final Map<Object?, Object?> block) {
            blocks[index] = _BlockBuilder(_stringKeyed(block));
          }
        case 'content_block_delta':
          final builder = blocks[event['index'] as int? ?? -1];
          final delta = event['delta'];
          if (builder == null || delta is! Map) continue;
          final text = builder.add(delta);
          if (text == null || text.isEmpty) continue;
          var patches = const <StructuredPatch>[];
          T? partialValue;
          if (parser?.add(text) case final snapshot?) {
            patches = diffStructuredValues(
              previousSnapshot ?? _emptySnapshotFor(snapshot),
              snapshot,
            );
            previousSnapshot = snapshot;
            partialValue = _tryDecode(request, snapshot);
          }
          yield GenerationChunk<T>(
            providerId: id,
            delta: text,
            partialValue: partialValue,
            structuredPatches: patches,
            rawValue: event,
          );
        case 'message_delta':
          if (event['delta'] case final Map<Object?, Object?> delta) {
            stopReason = delta['stop_reason'] as String? ?? stopReason;
          }
          if (event['usage'] case final Map<Object?, Object?> deltaUsage) {
            usage.addAll(_stringKeyed(deltaUsage));
          }
        case 'message_stop':
          break;
      }
    }

    final message = _message(
      content: [for (final builder in blocks.values) builder.build()],
      stopReason: stopReason,
      model: responseModel,
      usage: usage,
    );
    final result = _response(request, message);
    yield GenerationChunk<T>(
      providerId: id,
      value: result.hasValue ? result.value : null,
      toolCalls: result.toolCalls,
      finishReason: result.finishReason,
      usage: result.usage,
      rawValue: message,
      isDone: true,
    );
  }

  Future<void> _check<T>(
    GenerationRequest<T> request, {
    Set<ModelCapability> additional = const {},
  }) async {
    final available = await availability();
    if (!available.isAvailable) {
      throw SeiseiException(
        SeiseiErrorCode.providerUnavailable,
        available.reason ?? 'The Anthropic provider is unavailable.',
      );
    }
    final unsupported = {
      ...request.requiredCapabilities,
      ...additional,
    }.difference(available.capabilities);
    if (unsupported.isNotEmpty) {
      throw UnsupportedCapabilityException(
        providerId: id,
        unsupportedCapabilities: unsupported,
      );
    }
    if (request.privacyPolicy != PrivacyPolicy.cloudAllowed) {
      throw PrivacyPolicyRejectedException(request.privacyPolicy, id);
    }
  }

  /// Sends [request] and returns a successful response, retrying under
  /// [retry]. Fails with a [SeiseiException].
  Future<http.StreamedResponse> _send<T>(
    GenerationRequest<T> request, {
    required bool stream,
    required GenerationAbort abort,
  }) async {
    final body = jsonEncode(_body(request, stream: stream));
    for (var attempt = 1; ; attempt++) {
      SeiseiException failure;
      var retryable = false;
      Duration? retryAfter;
      try {
        abort.throwIfAborted();
        final httpRequest =
            http.AbortableRequest(
                'POST',
                messagesUrl,
                abortTrigger: abort.trigger,
              )
              ..headers.addAll({
                'content-type': 'application/json',
                'accept': 'application/json, text/event-stream',
                'anthropic-version': apiVersion,
                'x-api-key': _apiKey,
                ...headers,
              })
              ..body = body;
        final response = await abort.guard(_client.send(httpRequest));
        final status = response.statusCode;
        if (status >= 200 && status < 300) return response;
        final errorBody = await abort.guard(response.stream.bytesToString());
        failure = _httpError(status, errorBody, response.headers);
        retryable = _retryableStatuses.contains(status);
        if (failure is RateLimitedException) retryAfter = failure.retryAfter;
      } on SeiseiException {
        if (abort.isAborted) throw abort.exception;
        rethrow;
      } on Object catch (error) {
        if (abort.isAborted) throw abort.exception;
        failure = _unreachable(error);
        retryable = true;
      }
      final delay = retryable
          ? retry?.delayAfter(attempt, retryAfter: retryAfter)
          : null;
      if (delay == null) throw failure;
      await abort.guard(Future<void>.delayed(delay));
    }
  }

  static const _retryableStatuses = {408, 429, 500, 502, 503, 504, 529};

  Map<String, Object?> _body<T>(
    GenerationRequest<T> request, {
    required bool stream,
  }) {
    final extra = switch (request.metadata[requestOptionsMetadataKey]) {
      final Map<Object?, Object?> map => _stringKeyed(map),
      _ => const <String, Object?>{},
    };
    final schema = request.schema;
    final options = request.options;
    final system = [
      ?request.instructions,
      for (final message in request.messages)
        if (message.role == GenerationRole.system) ?message.text,
    ];
    final outputConfig = {
      if (extra['output_config'] case final Map<Object?, Object?> config)
        ..._stringKeyed(config),
      if (schema != null)
        'format': {
          'type': 'json_schema',
          'schema': encodeAnthropicSchema(schema),
        },
    };
    return {
      ...extra,
      'model': model,
      'max_tokens': options.maxOutputTokens ?? maxOutputTokens,
      if (system.isNotEmpty) 'system': system.join('\n\n'),
      'messages': _messages(request.messages),
      if (options.stopSequences.isNotEmpty)
        'stop_sequences': options.stopSequences,
      if (outputConfig.isNotEmpty) 'output_config': outputConfig,
      if (request.tools.isNotEmpty)
        'tools': [
          for (final tool in request.tools)
            {
              'name': tool.name,
              'description': tool.description,
              'input_schema': tool.parameters.isEmpty
                  ? const {
                      'type': 'object',
                      'properties': <String, Object?>{},
                    }
                  : tool.parameters,
            },
        ],
      'stream': stream,
    };
  }

  /// Maps Seisei messages to Anthropic turns. System messages go to the
  /// top-level `system` field; consecutive turns with the same role are
  /// merged, so parallel tool results share one user turn as the API
  /// expects.
  List<Map<String, Object?>> _messages(List<GenerationMessage> messages) {
    final turns = <({String role, List<Map<String, Object?>> content})>[];
    void add(String role, List<Map<String, Object?>> content) {
      if (content.isEmpty) return;
      if (turns.isNotEmpty && turns.last.role == role) {
        turns.last.content.addAll(content);
      } else {
        turns.add((role: role, content: [...content]));
      }
    }

    for (final message in messages) {
      switch (message.role) {
        case GenerationRole.system:
          break;
        case GenerationRole.user:
          add('user', [_text(message.text ?? '')]);
        case GenerationRole.assistant:
          final replay = message.toolCalls.isEmpty
              ? null
              : _replayed[message.toolCalls.first.id];
          add(
            'assistant',
            replay ??
                [
                  if (message.text case final text? when text.isNotEmpty)
                    _text(text),
                  for (final call in message.toolCalls)
                    {
                      'type': 'tool_use',
                      'id': call.id,
                      'name': call.name,
                      'input': call.arguments,
                    },
                ],
          );
        case GenerationRole.tool:
          final result = message.toolResult!;
          add('user', [
            {
              'type': 'tool_result',
              'tool_use_id': result.callId,
              'content': result.contentText,
              if (result.isError) 'is_error': true,
            },
          ]);
      }
    }
    return [
      for (final turn in turns) {'role': turn.role, 'content': turn.content},
    ];
  }

  static Map<String, Object?> _text(String text) => {
    'type': 'text',
    'text': text,
  };

  AnthropicMessage _message({
    required List<Map<String, Object?>> content,
    required String? stopReason,
    required String? model,
    required Map<String, Object?> usage,
    Object? raw,
  }) {
    final texts = [
      for (final block in content)
        if (block['type'] == 'text') block['text'] as String? ?? '',
    ];
    final toolCalls = [
      for (final block in content)
        if (block['type'] == 'tool_use')
          ToolCall(
            id: block['id'] as String? ?? '',
            name: block['name'] as String? ?? '',
            arguments: switch (block['input']) {
              final Map<Object?, Object?> input => _stringKeyed(input),
              _ => const {},
            },
          ),
    ];
    if (toolCalls.isNotEmpty) {
      _replayed[toolCalls.first.id] = content;
      if (_replayed.length > _replayLimit) {
        _replayed.remove(_replayed.keys.first);
      }
    }
    return AnthropicMessage(
      text: texts.isEmpty ? null : texts.join(),
      toolCalls: toolCalls,
      content: content,
      stopReason: stopReason,
      model: model,
      usage: usage,
      raw: raw,
    );
  }

  GenerationResponse<T> _response<T>(
    GenerationRequest<T> request,
    AnthropicMessage message,
  ) {
    if (message.stopReason == 'refusal') {
      throw SeiseiException(
        SeiseiErrorCode.refused,
        'The model declined the request.',
        source: message,
      );
    }
    final metadata = {
      stopReasonMetadataKey: ?message.stopReason,
      if (message.usage.isNotEmpty) usageMetadataKey: message.usage,
    };
    final usage = message.usage.isEmpty
        ? null
        : GenerationUsage(
            inputTokens: (message.usage['input_tokens'] as num?)?.toInt(),
            outputTokens: (message.usage['output_tokens'] as num?)?.toInt(),
          );
    final finishReason = switch (message.stopReason) {
      null => null,
      'end_turn' || 'stop_sequence' => FinishReason.stop,
      'max_tokens' || 'model_context_window_exceeded' => FinishReason.length,
      'tool_use' => FinishReason.toolCalls,
      _ => FinishReason.other,
    };
    if (message.text == null && message.toolCalls.isNotEmpty) {
      return GenerationResponse<T>.toolCalls(
        toolCalls: message.toolCalls,
        providerId: id,
        finishReason: finishReason ?? FinishReason.toolCalls,
        usage: usage,
        rawValue: message,
        metadata: metadata,
      );
    }
    return GenerationResponse<T>(
      value: _decodeValue(request, message, finishReason),
      toolCalls: message.toolCalls,
      providerId: id,
      finishReason: finishReason,
      usage: usage,
      rawValue: message,
      metadata: metadata,
    );
  }

  T _decodeValue<T>(
    GenerationRequest<T> request,
    AnthropicMessage message,
    FinishReason? finishReason,
  ) {
    try {
      final schema = request.schema;
      if (schema == null) return request.decode(message.text);
      final Object? parsed;
      try {
        parsed = jsonDecode(message.text ?? '');
      } on FormatException catch (error) {
        throw DecodeException(
          'The ${schema.name} response is not valid JSON: ${error.message}',
          source: message.text,
        );
      }
      final errors = schema.validate(parsed);
      if (errors.isNotEmpty) {
        throw DecodeException(
          errors.map((error) => '${error.path}: ${error.code}').join(', '),
          source: parsed,
        );
      }
      return request.decode(parsed);
    } on SeiseiException catch (error) {
      if (finishReason == FinishReason.length &&
          error.code == SeiseiErrorCode.decodeFailed) {
        throw SeiseiException(
          SeiseiErrorCode.truncated,
          'The reply hit the output token limit before it was complete: '
          '${error.message}',
          source: error,
        );
      }
      rethrow;
    } on Object catch (error) {
      throw DecodeException(
        'The response decoder failed: $error',
        source: error,
      );
    }
  }

  T? _tryDecode<T>(GenerationRequest<T> request, Object? snapshot) {
    try {
      return request.decode(snapshot);
    } on Object {
      return null;
    }
  }

  SeiseiException _httpError(
    int status,
    String body,
    Map<String, String> headers,
  ) {
    Object? error;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) error = decoded['error'];
    } on FormatException {
      error = null;
    }
    return _apiError(
      error,
      fallbackStatus: status,
      retryAfter: _retryAfter(headers['retry-after']),
    );
  }

  /// Maps an API `error` object, from an HTTP error body or a stream
  /// `error` event, to a [SeiseiException].
  SeiseiException _apiError(
    Object? error, {
    required int? fallbackStatus,
    Duration? retryAfter,
  }) {
    final type = error is Map ? error['type'] as String? : null;
    final detail = error is Map ? error['message'] as String? : null;
    final message =
        'The Anthropic API returned '
        '${fallbackStatus == null ? 'an error' : 'HTTP $fallbackStatus'}'
        '${type == null ? '' : ' ($type)'}'
        '${detail == null ? '.' : ': $detail'}';
    if (fallbackStatus == 429 || type == 'rate_limit_error') {
      return RateLimitedException(
        message,
        retryAfter: retryAfter,
        source: error,
      );
    }
    final code = switch ((fallbackStatus, type)) {
      (401 || 403, _) || (_, 'authentication_error' || 'permission_error') =>
        SeiseiErrorCode.unauthorized,
      (408 || 504, _) || (_, 'timeout_error') => SeiseiErrorCode.timeout,
      _ => SeiseiErrorCode.providerUnavailable,
    };
    return SeiseiException(code, message, source: error);
  }

  /// Parses a `retry-after` header: seconds, or an HTTP date.
  Duration? _retryAfter(String? value) {
    if (value == null) return null;
    final seconds = int.tryParse(value.trim());
    if (seconds != null) return Duration(seconds: seconds);
    try {
      final wait = http_parser.parseHttpDate(value).difference(DateTime.now());
      return wait.isNegative ? Duration.zero : wait;
    } on FormatException {
      return null;
    }
  }

  SeiseiException _unreachable(Object error) {
    return SeiseiException(
      SeiseiErrorCode.providerUnavailable,
      'Could not reach the Anthropic API at $messagesUrl.',
      source: error,
    );
  }
}

/// Assembles one content block from `content_block_start` and its deltas.
final class _BlockBuilder {
  _BlockBuilder(Map<String, Object?> start) : _block = {...start};

  final Map<String, Object?> _block;
  final _text = StringBuffer();
  final _json = StringBuffer();
  final _thinking = StringBuffer();
  final _signature = StringBuffer();

  /// Applies [delta] and returns the reply text it adds, if any.
  String? add(Map<Object?, Object?> delta) {
    switch (delta['type']) {
      case 'text_delta':
        final text = delta['text'] as String? ?? '';
        _text.write(text);
        return text;
      case 'input_json_delta':
        _json.write(delta['partial_json'] as String? ?? '');
      case 'thinking_delta':
        _thinking.write(delta['thinking'] as String? ?? '');
      case 'signature_delta':
        _signature.write(delta['signature'] as String? ?? '');
    }
    return null;
  }

  Map<String, Object?> build() {
    switch (_block['type']) {
      case 'text':
        _block['text'] = '${_block['text'] ?? ''}$_text';
      case 'thinking':
        _block['thinking'] = '${_block['thinking'] ?? ''}$_thinking';
        if (_signature.isNotEmpty) _block['signature'] = '$_signature';
      case 'tool_use':
        final source = _json.toString().trim();
        if (source.isEmpty) break;
        final Object? input;
        try {
          input = jsonDecode(source);
        } on FormatException catch (error) {
          throw DecodeException(
            'Input for tool "${_block['name']}" is not valid JSON: '
            '${error.message}',
            source: source,
          );
        }
        if (input is! Map) {
          throw DecodeException(
            'Input for tool "${_block['name']}" is not a JSON object.',
            source: source,
          );
        }
        _block['input'] = input;
    }
    return _block;
  }
}

/// Splits a `text/event-stream` body into the `data` of each event.
///
/// Transport errors are passed to [onError] and the result is thrown.
Stream<String> _serverSentData(
  Stream<List<int>> bytes, {
  required SeiseiException Function(Object error) onError,
}) async* {
  final data = <String>[];
  final lines = bytes
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .handleError(
        (Object error) => throw onError(error),
        test: (error) => error is! SeiseiException,
      );
  await for (final line in lines) {
    if (line.isEmpty) {
      if (data.isNotEmpty) {
        yield data.join('\n');
        data.clear();
      }
      continue;
    }
    if (line.startsWith('data:')) {
      final value = line.substring(5);
      data.add(value.startsWith(' ') ? value.substring(1) : value);
    }
  }
  if (data.isNotEmpty) yield data.join('\n');
}

Object? _decodeJson(String source) {
  try {
    return jsonDecode(source);
  } on FormatException catch (error) {
    throw SeiseiException(
      SeiseiErrorCode.decodeFailed,
      'The Anthropic API returned invalid JSON: ${error.message}',
      source: source,
    );
  }
}

Object? _emptySnapshotFor(Object? snapshot) {
  return switch (snapshot) {
    Map<Object?, Object?> _ => const <Object?, Object?>{},
    List<Object?> _ => const <Object?>[],
    _ => null,
  };
}

Map<String, Object?> _stringKeyed(Map<Object?, Object?> value) {
  return value.map((key, mapValue) => MapEntry('$key', mapValue));
}
