import 'dart:async';
import 'dart:convert';

import 'package:kiso/kiso.dart';
import 'package:meta/meta.dart';
import 'package:seisei/src/output.dart';

/// What running a [Tool] can do to the world outside the model.
///
/// Approval policies decide on effects rather than on tool names, so "ask
/// before anything that writes or leaves the device" is one rule.
enum Effect {
  /// Only reads app state. Running it twice changes nothing.
  read,

  /// Changes app state on this device.
  write,

  /// Reaches outside the app: the network, another app, a message sent.
  external,
}

/// A typed tool the model may call during a run.
///
/// The model sends JSON arguments. They are validated against [input] and
/// decoded with `decode` before `handler` runs, and the handler's output is
/// turned back into JSON with `encode`. Invalid arguments and handler
/// exceptions go back to the model as error results, so it can recover.
///
/// ```dart
/// final addTile = Tool<AddTile, TileRef>(
///   name: 'board.add_tile',
///   description: 'Adds a tile to the current board.',
///   input: AddTile.schema,
///   decode: AddTile.fromJson,
///   encode: (ref) => ref.toJson(),
///   effect: Effect.write,
///   handler: board.add,
/// );
/// ```
final class Tool<I, O> {
  /// Creates a tool.
  ///
  /// [encode] may be left out when [O] is already JSON-compatible.
  Tool({
    required this.name,
    required this.description,
    required ObjectSchema this.input,
    required I Function(Map<String, Object?> json) decode,
    required this.effect,
    required FutureOr<O> Function(I input) handler,
    Object? Function(O output)? encode,
  }) : _decode = decode,
       _handler = handler,
       _encode = encode,
       _parameters = input.toJsonSchema() {
    if (name.trim().isEmpty) {
      throw ArgumentError.value(name, 'name', 'Must not be blank.');
    }
  }

  Tool._json({
    required this.name,
    required this.description,
    required Map<String, Object?> parameters,
    required this.effect,
    required FutureOr<O> Function(I input) handler,
    required I Function(Map<String, Object?> json) decode,
  }) : input = null,
       _parameters = parameters,
       _decode = decode,
       _handler = handler,
       _encode = null;

  /// A tool whose arguments are described by a raw JSON Schema [parameters]
  /// map and passed to [handler] as decoded JSON.
  ///
  /// Seisei does not validate the arguments, so [handler] must. Prefer the
  /// typed constructor; this is for schemas that come from elsewhere, such
  /// as app actions declared by the host platform.
  static Tool<Map<String, Object?>, Object?> json({
    required String name,
    required String description,
    required Effect effect,
    required FutureOr<Object?> Function(Map<String, Object?> arguments) handler,
    Map<String, Object?> parameters = const {},
  }) {
    return Tool._json(
      name: name,
      description: description,
      parameters: parameters,
      effect: effect,
      handler: handler,
      decode: (json) => json,
    );
  }

  /// Stable tool name, unique within a run.
  final String name;

  /// What the tool does, written for the model.
  final String description;

  /// Shape of the arguments the model must send, or `null` for a [Tool.json]
  /// tool.
  final ObjectSchema? input;

  /// What running the tool can do. Approval policies decide on this.
  final Effect effect;

  final I Function(Map<String, Object?> json) _decode;
  final FutureOr<O> Function(I input) _handler;
  final Object? Function(O output)? _encode;
  final Map<String, Object?> _parameters;

  /// The provider-neutral definition sent to the model.
  ToolDefinition get definition => ToolDefinition(
    name: name,
    description: description,
    parameters: _parameters,
  );

  /// Validates and decodes [call]'s arguments, runs the handler and returns
  /// the result for the model.
  ///
  /// Never throws for bad arguments or a failing handler: both come back as
  /// a [ToolResult] with [ToolResult.isError] set.
  Future<ToolResult> invoke(ToolCall call) async {
    final input = this.input;
    final arguments = input == null
        ? call.arguments
        : input.dropAbsentNulls(call.arguments)! as Map<String, Object?>;
    final errors = input?.validate(arguments) ?? const [];
    if (errors.isNotEmpty) {
      return ToolResult(
        callId: call.id,
        name: name,
        content: {
          'error': 'invalid_arguments',
          'details': [
            for (final error in errors) '$error: ${error.message}',
          ],
        },
        isError: true,
      );
    }
    try {
      final output = await _handler(_decode(arguments));
      final encode = _encode;
      return ToolResult(
        callId: call.id,
        name: name,
        content: encode == null ? output : encode(output),
      );
    } on Exception catch (error) {
      return ToolResult(
        callId: call.id,
        name: name,
        content: {'error': 'failed', 'message': '$error'},
        isError: true,
      );
    }
  }
}

/// App-defined tool callable by a provider.
@immutable
final class ToolDefinition {
  /// Creates a tool definition.
  const ToolDefinition({
    required this.name,
    required this.description,
    this.parameters = const {},
  });

  /// Stable tool name.
  final String name;

  /// Human-readable description.
  final String description;

  /// JSON-compatible parameter schema.
  final Map<String, Object?> parameters;
}

/// A tool call requested by a model.
@immutable
final class ToolCall {
  /// Creates a tool call.
  const ToolCall({
    required this.id,
    required this.name,
    this.arguments = const {},
  });

  /// Decodes a call written by [toJson].
  ///
  /// Throws a [DecodeException] when a field is missing or has the wrong
  /// type.
  factory ToolCall.fromJson(Map<String, Object?> json) {
    _callSchema.check(json);
    return ToolCall(
      id: json['id']! as String,
      name: json['name']! as String,
      arguments: (json['arguments']! as Map).cast<String, Object?>(),
    );
  }

  static const _callSchema = ObjectSchema(
    required: {
      'id': StringSchema(),
      'name': StringSchema(),
      'arguments': ObjectSchema(allowUnknown: true),
    },
  );

  /// Stable call identifier, used to match the [ToolResult].
  final String id;

  /// Tool name.
  final String name;

  /// JSON-compatible arguments.
  final Map<String, Object?> arguments;

  /// This call as JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'arguments': arguments,
  };

  @override
  bool operator ==(Object other) {
    return other is ToolCall &&
        other.id == id &&
        other.name == name &&
        jsonEquals(other.arguments, arguments);
  }

  @override
  int get hashCode => Object.hash(id, name, jsonHash(arguments));

  @override
  String toString() => 'ToolCall($id $name ${jsonEncode(arguments)})';
}

/// The result of running a [ToolCall], sent back to the model in a
/// `GenerationMessage.toolResult`.
@immutable
final class ToolResult {
  /// Creates a result for the call with [callId].
  ///
  /// [content] must be JSON-compatible. Set [isError] when the tool failed or
  /// was rejected, so the model can recover instead of trusting [content].
  const ToolResult({
    required this.callId,
    required this.name,
    required this.content,
    this.isError = false,
  });

  /// Decodes a result written by [toJson].
  ///
  /// Throws a [DecodeException] when a field is missing or has the wrong
  /// type.
  factory ToolResult.fromJson(Map<String, Object?> json) {
    _resultSchema.check(json);
    return ToolResult(
      callId: json['callId']! as String,
      name: json['name']! as String,
      content: json['content'],
      isError: json['isError']! as bool,
    );
  }

  static const _resultSchema = ObjectSchema(
    required: {
      'callId': StringSchema(),
      'name': StringSchema(),
      'content': AnyJsonSchema(),
      'isError': BooleanSchema(),
    },
  );

  /// [ToolCall.id] of the call this answers.
  final String callId;

  /// [ToolCall.name] of the call this answers.
  final String name;

  /// JSON-compatible result.
  final Object? content;

  /// Whether the tool failed or was rejected.
  final bool isError;

  /// [content] as text, the way most providers send tool results.
  String get contentText {
    final value = content;
    return value is String ? value : jsonEncode(value);
  }

  /// This result as JSON.
  Map<String, Object?> toJson() => {
    'callId': callId,
    'name': name,
    'content': content,
    'isError': isError,
  };

  @override
  bool operator ==(Object other) {
    return other is ToolResult &&
        other.callId == callId &&
        other.name == name &&
        other.isError == isError &&
        jsonEquals(other.content, content);
  }

  @override
  int get hashCode => Object.hash(callId, name, isError, jsonHash(content));

  @override
  String toString() => 'ToolResult($callId $name: $contentText)';
}
