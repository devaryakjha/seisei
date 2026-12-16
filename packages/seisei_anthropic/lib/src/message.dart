import 'package:seisei/seisei.dart';

/// Assistant output from one Anthropic Messages API call.
///
/// `AnthropicProvider` puts this in [GenerationResponse.rawValue] and in the
/// terminal [GenerationChunk.rawValue] of a stream, so apps can read the
/// stop reason, usage and raw content blocks alongside the decoded value.
final class AnthropicMessage {
  /// Creates a message.
  const AnthropicMessage({
    this.text,
    this.toolCalls = const [],
    this.content = const [],
    this.stopReason,
    this.model,
    this.usage = const {},
    this.raw,
  });

  /// Text of the reply's `text` blocks, joined, or null when there were
  /// none, for example when the model only called tools.
  final String? text;

  /// Tool calls from the reply's `tool_use` blocks, in order.
  final List<ToolCall> toolCalls;

  /// The reply's content blocks as the API returned them, including any
  /// `thinking` blocks. For a stream they are assembled from the events.
  final List<Map<String, Object?>> content;

  /// The stop reason, such as `end_turn`, `max_tokens`, `tool_use` or
  /// `refusal`.
  final String? stopReason;

  /// Model name reported by the API.
  final String? model;

  /// Token usage reported by the API, when present.
  final Map<String, Object?> usage;

  /// Raw response body for a non-streamed message.
  ///
  /// Streamed messages are assembled from many events, so this is null.
  final Object? raw;
}
