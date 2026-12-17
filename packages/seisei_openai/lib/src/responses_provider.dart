import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' as http_parser;
import 'package:seisei/seisei.dart';
import 'package:seisei_openai/src/json_schema.dart';
import 'package:seisei_openai/src/partial_json.dart';
import 'package:seisei_openai/src/retry.dart';
import 'package:seisei_openai/src/sse.dart';

/// Seisei provider for the OpenAI Responses API (`POST {baseUrl}/responses`).
///
/// It always streams over the wire and, by default, sends `store: false`, so
/// OpenAI keeps no copy of the conversation. Both are what Sign in with
/// ChatGPT requires, which makes this the provider for a person's ChatGPT
/// plan as well as for an API key: give it a [headersProvider] that returns
/// a fresh bearer token, as `package:seisei_chatgpt` does.
///
/// Requests leave the device, so it serves only
/// [PrivacyPolicy.cloudAllowed].
final class OpenAiResponsesProvider implements SeiseiProvider {
  /// Creates a provider for [model].
  ///
  /// [apiKey] is sent as a bearer token. [headersProvider] runs before every
  /// attempt and its headers win, so it can supply a short-lived token
  /// instead. [capabilities] defaults to [defaultCapabilities].
  OpenAiResponsesProvider({
    required this.model,
    Uri? baseUrl,
    this.apiKey,
    this.headers = const {},
    this.headersProvider,
    this.id = 'openai_responses',
    this.store = false,
    this.strictSchemas = true,
    this.retry,
    Set<ModelCapability>? capabilities,
    http.Client? httpClient,
  }) : baseUrl = baseUrl ?? defaultBaseUrl,
       capabilities = Set.unmodifiable(
         (capabilities ?? defaultCapabilities).difference({
           ModelCapability.onDeviceInference,
         }),
       ),
       _client = httpClient ?? http.Client(),
       _ownsClient = httpClient == null;

  /// The OpenAI API base URL.
  static final Uri defaultBaseUrl = Uri.parse('https://api.openai.com/v1');

  /// Capabilities reported when none are configured.
  ///
  /// The Responses API has no stop sequences or seed.
  static final Set<ModelCapability> defaultCapabilities = Set.unmodifiable({
    ModelCapability.structuredGeneration,
    ModelCapability.streaming,
    ModelCapability.toolCalling,
    ModelCapability.multiTurn,
  });

  /// Error code OpenAI sends when the app has used up the share of the
  /// person's ChatGPT plan that they allowed it.
  ///
  /// It arrives as a [RateLimitedException] whose `source` is an
  /// [OpenAiApiError] with this code. Do not retry it: the person raises the
  /// limit in ChatGPT's settings, under Usage.
  static const planUsageLimitCode = 'subscription_sharing_usage_limit_exceeded';

  /// Error code OpenAI sends when the person's ChatGPT plan cannot be used
  /// by apps right now, for example on a plan without app sharing.
  static const planUsageUnavailableCode =
      'subscription_sharing_usage_unavailable';

  /// [GenerationResponse.metadata] key for the response's `status`.
  static const statusMetadataKey = 'seisei.openai.status';

  @override
  final String id;

  /// Model sent with every request, such as a slug from `GET /models`.
  final String model;

  /// Base URL that `responses` is resolved against.
  final Uri baseUrl;

  /// Bearer token, if any.
  final String? apiKey;

  /// Extra headers sent with every request.
  final Map<String, String> headers;

  /// Returns headers for each attempt, such as
  /// `{'authorization': 'Bearer $token'}` with a token refreshed when it is
  /// about to expire.
  ///
  /// An error it throws fails the request with
  /// [SeiseiErrorCode.unauthorized].
  final FutureOr<Map<String, String>> Function()? headersProvider;

  /// Whether OpenAI may store responses. Sign in with ChatGPT requires
  /// `false`, the default.
  final bool store;

  /// Whether response schemas use strict mode.
  final bool strictSchemas;

  /// Retries for rate limits and transient server errors, or `null` to fail
  /// on the first error. The plan usage limit is never retried.
  final OpenAiRetryPolicy? retry;

  /// Capabilities of the configured model.
  final Set<ModelCapability> capabilities;

  final http.Client _client;
  final bool _ownsClient;

  /// The URL requests are sent to.
  Uri get responsesUrl {
    final path = baseUrl.path.endsWith('/')
        ? '${baseUrl.path}responses'
        : '${baseUrl.path}/responses';
    return baseUrl.replace(path: path);
  }

  /// Closes the HTTP client if this provider created it.
  void close() {
    if (_ownsClient) _client.close();
  }

  /// Reports configuration readiness without contacting the server.
  @override
  Future<ProviderAvailability> availability() async {
    if (model.trim().isEmpty) {
      return const ProviderAvailability.unavailable(
        'No model is configured for the OpenAI Responses provider.',
      );
    }
    return ProviderAvailability.available(capabilities: capabilities);
  }

  @override
  Future<GenerationResponse<T>> generate<T>(
    GenerationRequest<T> request,
  ) async {
    GenerationChunk<T>? last;
    await for (final chunk in _streamChecked(request, streaming: false)) {
      last = chunk;
    }
    final done = last!;
    final reply = done.rawValue! as OpenAiResponse;
    final metadata = {statusMetadataKey: reply.status};
    if (done.value == null && done.toolCalls.isNotEmpty) {
      return GenerationResponse<T>.toolCalls(
        toolCalls: done.toolCalls,
        providerId: id,
        finishReason: done.finishReason ?? FinishReason.toolCalls,
        usage: done.usage,
        rawValue: reply,
        metadata: metadata,
      );
    }
    return GenerationResponse<T>(
      value: done.value as T,
      toolCalls: done.toolCalls,
      providerId: id,
      finishReason: done.finishReason,
      usage: done.usage,
      rawValue: reply,
      metadata: metadata,
    );
  }

  @override
  Stream<GenerationChunk<T>> stream<T>(GenerationRequest<T> request) =>
      _streamChecked(request, streaming: true);

  Stream<GenerationChunk<T>> _streamChecked<T>(
    GenerationRequest<T> request, {
    required bool streaming,
  }) async* {
    await _check(request, streaming: streaming);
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
    final response = await _send(request, abort);
    final schema = request.schema;
    final content = StringBuffer();
    final refusal = StringBuffer();
    final calls = <String, _CallBuilder>{};
    final parser = schema == null ? null : PartialJsonParser();
    Object? previousSnapshot;
    String? status;
    String? incompleteReason;
    var usage = const <String, Object?>{};

    await for (final data in serverSentData(
      response.stream,
      onError: (error) => abort.isAborted
          ? abort.exception
          : SeiseiException(
              SeiseiErrorCode.providerUnavailable,
              'The connection to $responsesUrl was lost while streaming.',
              source: error,
            ),
    )) {
      if (data == '[DONE]') break;
      final event = _decodeJson(data);
      if (event is! Map) continue;
      switch (event['type']) {
        case 'response.output_text.delta':
          final text = event['delta'];
          if (text is! String || text.isEmpty) continue;
          content.write(text);
          var ops = const <ValueOp>[];
          T? partialValue;
          if (parser != null) {
            final snapshot = parser.add(text);
            if (snapshot != null) {
              ops = diffJson(
                previousSnapshot ?? _emptySnapshotFor(snapshot),
                snapshot,
              );
              previousSnapshot = snapshot;
              partialValue = _tryDecode(request, snapshot);
            }
          }
          yield GenerationChunk<T>(
            providerId: id,
            delta: text,
            partialValue: partialValue,
            outputOps: ops,
            rawValue: event,
          );
        case 'response.refusal.delta':
          if (event['delta'] case final String text) refusal.write(text);
        case 'response.output_item.added' || 'response.output_item.done':
          final item = event['item'];
          if (item is Map && item['type'] == 'function_call') {
            final key = '${item['id'] ?? item['call_id']}';
            calls.putIfAbsent(key, _CallBuilder.new).item(item);
          }
        case 'response.function_call_arguments.delta':
          final key = '${event['item_id']}';
          if (event['delta'] case final String delta) {
            calls.putIfAbsent(key, _CallBuilder.new).arguments.write(delta);
          }
        case 'response.completed' || 'response.incomplete':
          final body = event['response'];
          if (body is Map) {
            status = body['status'] as String? ?? 'completed';
            if (body['usage'] case final Map<Object?, Object?> raw) {
              usage = _stringKeyed(raw);
            }
            if (body['incomplete_details'] case final Map<Object?, Object?> d) {
              incompleteReason = d['reason'] as String?;
            }
          } else {
            status = 'completed';
          }
        case 'response.failed':
          final body = event['response'];
          final error = body is Map ? body['error'] : null;
          throw _apiError(
            error is Map ? _stringKeyed(error) : const {},
            source: event,
          );
        case 'error':
          throw _apiError(_stringKeyed(event), source: event);
      }
      if (status != null) break;
    }

    if (status == null) {
      throw SeiseiException(
        SeiseiErrorCode.providerUnavailable,
        'The response stream from $responsesUrl ended before the response '
        'completed.',
      );
    }
    if (refusal.isNotEmpty) {
      throw SeiseiException(
        SeiseiErrorCode.refused,
        'The model refused: $refusal',
      );
    }

    final toolCalls = [for (final call in calls.values) call.build()];
    final reply = OpenAiResponse(
      status: status,
      text: content.isEmpty ? null : content.toString(),
      toolCalls: toolCalls,
      incompleteReason: incompleteReason,
      usage: usage,
    );
    final finishReason = switch (incompleteReason) {
      'max_output_tokens' => FinishReason.length,
      'content_filter' => FinishReason.contentFilter,
      null when reply.text == null && toolCalls.isNotEmpty =>
        FinishReason.toolCalls,
      null => FinishReason.stop,
      _ => FinishReason.other,
    };
    if (finishReason == FinishReason.contentFilter && reply.text == null) {
      throw SeiseiException(
        SeiseiErrorCode.refused,
        'The reply was blocked by the content filter.',
        source: reply,
      );
    }
    final onlyTools = reply.text == null && toolCalls.isNotEmpty;
    yield GenerationChunk<T>(
      providerId: id,
      value: onlyTools ? null : _decodeValue(request, reply, finishReason),
      toolCalls: toolCalls,
      finishReason: finishReason,
      usage: usage.isEmpty
          ? null
          : GenerationUsage(
              inputTokens: (usage['input_tokens'] as num?)?.toInt(),
              outputTokens: (usage['output_tokens'] as num?)?.toInt(),
            ),
      rawValue: reply,
      isDone: true,
    );
  }

  Future<void> _check<T>(
    GenerationRequest<T> request, {
    required bool streaming,
  }) async {
    final available = await availability();
    if (!available.isAvailable) {
      throw SeiseiException(
        SeiseiErrorCode.providerUnavailable,
        available.reason ?? 'The OpenAI Responses provider is unavailable.',
      );
    }
    final unsupported = {
      ...request.requiredCapabilities,
      if (streaming) ModelCapability.streaming,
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

  Future<http.StreamedResponse> _send<T>(
    GenerationRequest<T> request,
    GenerationAbort abort,
  ) async {
    final body = jsonEncode(requestBody(request));
    for (var attempt = 1; ; attempt++) {
      SeiseiException failure;
      var retryable = false;
      Duration? retryAfter;
      try {
        abort.throwIfAborted();
        final httpRequest =
            http.AbortableRequest(
                'POST',
                responsesUrl,
                abortTrigger: abort.trigger,
              )
              ..headers.addAll(await _headers())
              ..body = body;
        final response = await abort.guard(_client.send(httpRequest));
        final status = response.statusCode;
        if (status >= 200 && status < 300) return response;
        final errorBody = await abort.guard(response.stream.bytesToString());
        failure = _httpError(status, errorBody, response.headers);
        final planLimit =
            failure.source is OpenAiApiError &&
            (failure.source! as OpenAiApiError).code == planUsageLimitCode;
        retryable = !planLimit && _retryableStatuses.contains(status);
        if (failure is RateLimitedException) retryAfter = failure.retryAfter;
      } on SeiseiException {
        if (abort.isAborted) throw abort.exception;
        rethrow;
      } on Object catch (error) {
        if (abort.isAborted) throw abort.exception;
        failure = SeiseiException(
          SeiseiErrorCode.providerUnavailable,
          'Could not reach the OpenAI Responses API at $responsesUrl.',
          source: error,
        );
        retryable = true;
      }
      final delay = retryable
          ? retry?.delayAfter(attempt, retryAfter: retryAfter)
          : null;
      if (delay == null) throw failure;
      await abort.guard(Future<void>.delayed(delay));
    }
  }

  static const _retryableStatuses = {408, 429, 500, 502, 503, 504};

  Future<Map<String, String>> _headers() async {
    var provided = const <String, String>{};
    if (headersProvider case final provider?) {
      try {
        provided = await provider();
      } on Object catch (error) {
        throw SeiseiException(
          SeiseiErrorCode.unauthorized,
          'Could not get credentials for the OpenAI Responses API: $error',
          source: error,
        );
      }
    }
    return {
      'content-type': 'application/json',
      'accept': 'text/event-stream',
      if (apiKey case final key? when key.isNotEmpty)
        'authorization': 'Bearer $key',
      ...headers,
      ...provided,
    };
  }

  /// The JSON body sent for [request].
  Map<String, Object?> requestBody<T>(GenerationRequest<T> request) {
    final schema = request.schema;
    final options = request.options;
    return {
      'model': model,
      'instructions': ?request.instructions,
      'input': [for (final message in request.messages) ..._input(message)],
      'store': store,
      'stream': true,
      'temperature': ?options.temperature,
      'max_output_tokens': ?options.maxOutputTokens,
      if (schema != null)
        'text': {
          'format': {
            'type': 'json_schema',
            'name': OpenAiJsonSchemaEncoder.responseFormatName(
              schema.name ?? '',
            ),
            'strict': strictSchemas,
            'schema': OpenAiJsonSchemaEncoder(
              strict: strictSchemas,
            ).encodeSchema(schema),
          },
        },
      if (request.tools.isNotEmpty)
        'tools': [
          for (final tool in request.tools)
            {
              'type': 'function',
              'name': tool.name,
              'description': tool.description,
              'parameters': tool.parameters.isEmpty
                  ? const {'type': 'object', 'properties': <String, Object?>{}}
                  : tool.parameters,
              'strict': false,
            },
        ],
    };
  }

  List<Map<String, Object?>> _input(GenerationMessage message) {
    return switch (message.role) {
      GenerationRole.system => [
        {'role': 'system', 'content': message.text},
      ],
      GenerationRole.user => [
        {'role': 'user', 'content': message.text},
      ],
      GenerationRole.assistant => [
        if (message.text case final String text when text.isNotEmpty)
          {'role': 'assistant', 'content': text},
        for (final call in message.toolCalls)
          {
            'type': 'function_call',
            'call_id': call.id,
            'name': call.name,
            'arguments': jsonEncode(call.arguments),
          },
      ],
      GenerationRole.tool => [
        {
          'type': 'function_call_output',
          'call_id': message.toolResult!.callId,
          'output': message.toolResult!.contentText,
        },
      ],
    };
  }

  T _decodeValue<T>(
    GenerationRequest<T> request,
    OpenAiResponse reply,
    FinishReason finishReason,
  ) {
    try {
      final schema = request.schema;
      if (schema == null) return request.decode(reply.text);
      final Object? parsed;
      try {
        parsed = jsonDecode(reply.text ?? '');
      } on FormatException catch (error) {
        throw SeiseiException(
          SeiseiErrorCode.decodeFailed,
          'The ${schema.name ?? 'structured'} response is not valid JSON: '
          '${error.message}',
          source: reply.text,
        );
      }
      OpenAiJsonSchemaEncoder(
        strict: strictSchemas,
      ).outputSchema(schema).checkOutput(parsed);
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
      throw SeiseiException(
        SeiseiErrorCode.decodeFailed,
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

  SeiseiException _apiError(Map<String, Object?> error, {Object? source}) {
    final apiError = OpenAiApiError(
      code: error['code'] as String?,
      message: error['message'] as String? ?? 'Unknown error.',
      raw: source,
    );
    return switch (apiError.code) {
      planUsageLimitCode || 'rate_limit_exceeded' => RateLimitedException(
        apiError.code == planUsageLimitCode
            ? 'This app has used the share of your ChatGPT plan you allowed '
                  'it. Raise the limit in ChatGPT settings, under Usage.'
            : apiError.message,
        source: apiError,
      ),
      'invalid_api_key' || 'token_expired' => SeiseiException(
        SeiseiErrorCode.unauthorized,
        apiError.message,
        source: apiError,
      ),
      _ => SeiseiException(
        SeiseiErrorCode.providerUnavailable,
        'The OpenAI Responses API failed: ${apiError.message}',
        source: apiError,
      ),
    };
  }

  SeiseiException _httpError(
    int status,
    String body,
    Map<String, String> headers,
  ) {
    var error = <String, Object?>{};
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] is Map) {
        error = _stringKeyed(decoded['error'] as Map<Object?, Object?>);
      }
    } on FormatException {
      // Not JSON: the status alone describes the failure.
    }
    final apiError = OpenAiApiError(
      code: error['code'] as String?,
      message: error['message'] as String? ?? 'HTTP $status',
      status: status,
      raw: body,
    );
    final message =
        'The OpenAI Responses API returned HTTP $status: ${apiError.message}';
    if (apiError.code == planUsageLimitCode) {
      return _apiError(error, source: body);
    }
    if (status == 429) {
      return RateLimitedException(
        message,
        retryAfter: _retryAfter(headers['retry-after']),
        source: apiError,
      );
    }
    return SeiseiException(
      switch (status) {
        401 || 403 => SeiseiErrorCode.unauthorized,
        408 || 504 => SeiseiErrorCode.timeout,
        _ => SeiseiErrorCode.providerUnavailable,
      },
      message,
      source: apiError,
    );
  }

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
}

/// An error the OpenAI API reported, found as the `source` of the
/// [SeiseiException] a request fails with.
final class OpenAiApiError {
  /// Creates an error.
  const OpenAiApiError({
    required this.message,
    this.code,
    this.status,
    this.raw,
  });

  /// OpenAI's error code, such as
  /// [OpenAiResponsesProvider.planUsageLimitCode].
  final String? code;

  /// OpenAI's message.
  final String message;

  /// The HTTP status, when the error came with one.
  final int? status;

  /// The body or event that carried the error.
  final Object? raw;

  @override
  String toString() => 'OpenAiApiError(${code ?? status}: $message)';
}

/// A finished Responses API reply: the final chunk's `rawValue`.
final class OpenAiResponse {
  /// Creates a reply.
  const OpenAiResponse({
    required this.status,
    this.text,
    this.toolCalls = const [],
    this.incompleteReason,
    this.usage = const {},
  });

  /// `completed` or `incomplete`.
  final String status;

  /// The output text, if the model wrote any.
  final String? text;

  /// The functions the model called.
  final List<ToolCall> toolCalls;

  /// Why the response is incomplete, such as `max_output_tokens`.
  final String? incompleteReason;

  /// Token usage as reported.
  final Map<String, Object?> usage;
}

final class _CallBuilder {
  String? _callId;
  String? _name;
  String? _finalArguments;
  final arguments = StringBuffer();

  void item(Map<Object?, Object?> item) {
    _callId = item['call_id'] as String? ?? _callId;
    _name = item['name'] as String? ?? _name;
    if (item['arguments'] case final String value when value.isNotEmpty) {
      _finalArguments = value;
    }
  }

  ToolCall build() {
    final name = _name ?? '';
    final source = (_finalArguments ?? arguments.toString()).trim();
    final Object? decoded;
    try {
      decoded = source.isEmpty ? const <String, Object?>{} : jsonDecode(source);
    } on FormatException catch (error) {
      throw SeiseiException(
        SeiseiErrorCode.decodeFailed,
        'Arguments for tool "$name" are not valid JSON: ${error.message}',
        source: source,
      );
    }
    if (decoded is! Map) {
      throw SeiseiException(
        SeiseiErrorCode.decodeFailed,
        'Arguments for tool "$name" are not a JSON object.',
        source: source,
      );
    }
    return ToolCall(
      id: _callId ?? '',
      name: name,
      arguments: _stringKeyed(decoded),
    );
  }
}

Object? _decodeJson(String source) {
  try {
    return jsonDecode(source);
  } on FormatException catch (error) {
    throw SeiseiException(
      SeiseiErrorCode.decodeFailed,
      'The OpenAI Responses API sent invalid JSON: ${error.message}',
      source: source,
    );
  }
}

Object? _emptySnapshotFor(Object? snapshot) => switch (snapshot) {
  Map<Object?, Object?> _ => const <Object?, Object?>{},
  List<Object?> _ => const <Object?>[],
  _ => null,
};

Map<String, Object?> _stringKeyed(Map<Object?, Object?> value) =>
    value.map((key, mapValue) => MapEntry('$key', mapValue));
