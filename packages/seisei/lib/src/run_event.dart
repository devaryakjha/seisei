import 'package:kiso/kiso.dart';
import 'package:meta/meta.dart';
import 'package:seisei/src/error.dart';
import 'package:seisei/src/tool.dart';

/// Something that happened during a `Run`.
///
/// Every event is plain data and round-trips through [toJson] and
/// [RunEvent.fromJson], so a whole run can be saved as a [RunLog] and
/// replayed in a test. Step numbers count model generations from 1.
@immutable
sealed class RunEvent {
  const RunEvent();

  /// Decodes an event written by [toJson].
  ///
  /// Throws a [DecodeException] for an unknown `type` or a missing field,
  /// with a JSON Pointer into [json].
  factory RunEvent.fromJson(Map<String, Object?> json) {
    final type = json['type'];
    int step() => _read<int>(json, 'step');
    return switch (type) {
      'text_delta' => TextDelta(step: step(), text: _read(json, 'text')),
      'output_patch' => OutputPatch(
        step: step(),
        ops: _list(json, 'ops', ValueOp.fromJson),
      ),
      'step_finished' => StepFinished(
        step: step(),
        toolCalls: _list(
          json,
          'toolCalls',
          (call) => ToolCall.fromJson(_map(call)),
        ),
        output: json['output'],
      ),
      'tool_requested' => ToolRequested(
        step: step(),
        call: _at('/call', () => ToolCall.fromJson(_read(json, 'call'))),
        effect: _effect(json),
      ),
      'approval_needed' => ApprovalNeeded(
        step: step(),
        call: _at('/call', () => ToolCall.fromJson(_read(json, 'call'))),
        effect: _effect(json),
      ),
      'approval_decided' => ApprovalDecided(
        step: step(),
        callId: _read(json, 'callId'),
        approved: _read(json, 'approved'),
        reason: _read<String?>(json, 'reason'),
      ),
      'tool_finished' => ToolFinished(
        step: step(),
        result: _at(
          '/result',
          () => ToolResult.fromJson(_read(json, 'result')),
        ),
      ),
      'run_finished' => RunFinished(output: json['output']),
      'run_failed' => RunFailed(
        code: _errorCode(json),
        message: _read(json, 'message'),
      ),
      _ => throw DecodeException(
        'Unknown run event type "$type".',
        path: '/type',
        source: json,
      ),
    };
  }

  /// Stable snake_case name of this kind of event.
  String get type;

  /// This event as JSON.
  Map<String, Object?> toJson();

  @override
  bool operator ==(Object other) =>
      other is RunEvent && jsonEquals(other.toJson(), toJson());

  @override
  int get hashCode => jsonHash(toJson());

  @override
  String toString() => 'RunEvent(${toJson()})';
}

/// Text the model wrote, as it arrives.
final class TextDelta extends RunEvent {
  /// Creates a text delta.
  const TextDelta({required this.step, required this.text});

  /// Generation this text belongs to.
  final int step;

  /// The new text.
  final String text;

  @override
  String get type => 'text_delta';

  @override
  Map<String, Object?> toJson() => {'type': type, 'step': step, 'text': text};
}

/// Changes to the structured output so far, so a preview can fill in while
/// the model writes. Apply them in order with [applyValueOps].
final class OutputPatch extends RunEvent {
  /// Creates an output patch.
  const OutputPatch({required this.step, required this.ops});

  /// Generation these changes belong to.
  final int step;

  /// Value patch ops with JSON Pointer paths, applied in order.
  final List<ValueOp> ops;

  @override
  String get type => 'output_patch';

  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'step': step,
    'ops': [for (final op in ops) op.toJson()],
  };
}

/// The model finished one generation, either calling [toolCalls] or
/// answering with [output].
final class StepFinished extends RunEvent {
  /// Creates a finished step.
  const StepFinished({
    required this.step,
    required this.toolCalls,
    this.output,
  });

  /// Generation that finished.
  final int step;

  /// Tools the model asked to call, in order. Empty when it answered.
  final List<ToolCall> toolCalls;

  /// The model's answer as JSON, before decoding. `null` when it only
  /// called tools.
  final Object? output;

  @override
  String get type => 'step_finished';

  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'step': step,
    'toolCalls': [for (final call in toolCalls) call.toJson()],
    'output': output,
  };
}

/// The model asked to call a tool the run knows.
final class ToolRequested extends RunEvent {
  /// Creates a tool request.
  const ToolRequested({
    required this.step,
    required this.call,
    required this.effect,
  });

  /// Generation that made the call.
  final int step;

  /// The call.
  final ToolCall call;

  /// What the tool can do.
  final Effect effect;

  @override
  String get type => 'tool_requested';

  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'step': step,
    'call': call.toJson(),
    'effect': effect.name,
  };
}

/// A call is waiting for the app to answer with `Run.decide`.
final class ApprovalNeeded extends RunEvent {
  /// Creates an approval request.
  const ApprovalNeeded({
    required this.step,
    required this.call,
    required this.effect,
  });

  /// Generation that made the call.
  final int step;

  /// The call waiting for a decision.
  final ToolCall call;

  /// What the tool can do, which is why approval is needed.
  final Effect effect;

  @override
  String get type => 'approval_needed';

  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'step': step,
    'call': call.toJson(),
    'effect': effect.name,
  };
}

/// A call was approved or denied, by the app or by the approval policy.
final class ApprovalDecided extends RunEvent {
  /// Creates a decision record.
  const ApprovalDecided({
    required this.step,
    required this.callId,
    required this.approved,
    this.reason,
  });

  /// Generation that made the call.
  final int step;

  /// The call decided on.
  final String callId;

  /// Whether the call ran.
  final bool approved;

  /// Why it was denied, when a reason was given.
  final String? reason;

  @override
  String get type => 'approval_decided';

  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'step': step,
    'callId': callId,
    'approved': approved,
    'reason': ?reason,
  };
}

/// A tool call finished, failed or was denied. [result] is what the model
/// sees.
final class ToolFinished extends RunEvent {
  /// Creates a tool result record.
  const ToolFinished({required this.step, required this.result});

  /// Generation that made the call.
  final int step;

  /// The result sent back to the model.
  final ToolResult result;

  @override
  String get type => 'tool_finished';

  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'step': step,
    'result': result.toJson(),
  };
}

/// The run ended with an answer. `Run.result` holds it decoded.
final class RunFinished extends RunEvent {
  /// Creates a finish record.
  const RunFinished({this.output});

  /// The final answer as JSON, before decoding.
  final Object? output;

  @override
  String get type => 'run_finished';

  @override
  Map<String, Object?> toJson() => {'type': type, 'output': output};
}

/// The run ended without an answer: a provider error, the step limit, or a
/// cancel.
final class RunFailed extends RunEvent {
  /// Creates a failure record.
  const RunFailed({required this.code, required this.message});

  /// Why the run failed.
  final SeiseiErrorCode code;

  /// What went wrong, for logs.
  final String message;

  @override
  String get type => 'run_failed';

  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'code': code.name,
    'message': message,
  };
}

/// The events of one run, in order, as a saveable JSON document.
@immutable
final class RunLog {
  /// Creates a log of [events].
  RunLog(List<RunEvent> events) : events = List.unmodifiable(events);

  /// Decodes a log written by [toJson].
  ///
  /// Throws a [DecodeException] with [ResultCode.unsupportedVersion] for
  /// another version, and with [ResultCode.invalid] for another format or a
  /// bad event, with a JSON Pointer to the failing value.
  factory RunLog.fromJson(Map<String, Object?> json) =>
      jsonFormat.decode(json).body;

  /// Envelope format name.
  static const format = 'seisei.run_log';

  /// Envelope format version. Version 2 carries [OutputPatch.ops] as value
  /// patch ops with JSON Pointer paths.
  static const version = 2;

  /// The envelope codec behind [toJson] and [RunLog.fromJson].
  static final JsonFormat<RunLog> jsonFormat = JsonFormat(
    format,
    version: version,
    schema: const ObjectSchema(
      required: {'events': ListSchema(ObjectSchema(allowUnknown: true))},
    ),
    decode: (body) {
      final events = (body! as Map)['events']! as List<Object?>;
      return RunLog([
        for (var i = 0; i < events.length; i++)
          _at(
            '/body/events/$i',
            () => RunEvent.fromJson(_map(events[i])),
          ),
      ]);
    },
    encode: (log) => {
      'events': [for (final event in log.events) event.toJson()],
    },
  );

  /// Events, oldest first.
  final List<RunEvent> events;

  /// This log in the shared envelope: `format`, `version` and `body`.
  Map<String, Object?> toJson() => jsonFormat.encode(this);

  @override
  bool operator ==(Object other) =>
      other is RunLog && jsonEquals(other.toJson(), toJson());

  @override
  int get hashCode => events.length;
}

/// Runs [decode], prefixing the path of any [DecodeException] with [path].
T _at<T>(String path, T Function() decode) {
  try {
    return decode();
  } on DecodeException catch (error) {
    throw DecodeException(
      error.message,
      code: error.code,
      path: '$path${error.path}',
      source: error.source,
    );
  }
}

List<T> _list<T>(
  Map<String, Object?> json,
  String key,
  T Function(Object? item) decode,
) {
  final items = _read<List<Object?>>(json, key);
  return [
    for (var i = 0; i < items.length; i++)
      _at('/$key/$i', () => decode(items[i])),
  ];
}

Effect _effect(Map<String, Object?> json) {
  final name = _read<String>(json, 'effect');
  for (final effect in Effect.values) {
    if (effect.name == name) return effect;
  }
  throw DecodeException(
    'Unknown tool effect "$name".',
    path: '/effect',
    source: json,
  );
}

SeiseiErrorCode _errorCode(Map<String, Object?> json) {
  final name = _read<String>(json, 'code');
  for (final code in SeiseiErrorCode.values) {
    if (code.name == name) return code;
  }
  throw DecodeException(
    'Unknown error code "$name".',
    path: '/code',
    source: json,
  );
}

T _read<T>(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is T) return value;
  throw DecodeException(
    'Expected "$key" to be a $T.',
    path: '/$key',
    source: json,
  );
}

Map<String, Object?> _map(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map && value.keys.every((key) => key is String)) {
    return value.cast<String, Object?>();
  }
  throw DecodeException('Expected a JSON object.', source: value);
}
