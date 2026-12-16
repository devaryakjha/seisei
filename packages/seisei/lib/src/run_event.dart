import 'package:meta/meta.dart';
import 'package:seisei/src/error.dart';
import 'package:seisei/src/structured_patch.dart';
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
  /// Throws a [DecodeException] for an unknown `type` or a missing field.
  factory RunEvent.fromJson(Map<String, Object?> json) {
    final type = json['type'];
    int step() => _read<int>(json, 'step');
    return switch (type) {
      'text_delta' => TextDelta(step: step(), text: _read(json, 'text')),
      'output_patch' => OutputPatch(
        step: step(),
        patches: [
          for (final patch in _read<List<Object?>>(json, 'patches'))
            _patchFromJson(_map(patch)),
        ],
      ),
      'step_finished' => StepFinished(
        step: step(),
        toolCalls: [
          for (final call in _read<List<Object?>>(json, 'toolCalls'))
            ToolCall.fromJson(_map(call)),
        ],
        output: json['output'],
      ),
      'tool_requested' => ToolRequested(
        step: step(),
        call: ToolCall.fromJson(_read(json, 'call')),
        effect: _effect(_read(json, 'effect')),
      ),
      'approval_needed' => ApprovalNeeded(
        step: step(),
        call: ToolCall.fromJson(_read(json, 'call')),
        effect: _effect(_read(json, 'effect')),
      ),
      'approval_decided' => ApprovalDecided(
        step: step(),
        callId: _read(json, 'callId'),
        approved: _read(json, 'approved'),
        reason: _read<String?>(json, 'reason'),
      ),
      'tool_finished' => ToolFinished(
        step: step(),
        result: ToolResult.fromJson(_read(json, 'result')),
      ),
      'run_finished' => RunFinished(output: json['output']),
      'run_failed' => RunFailed(
        code: _errorCode(_read(json, 'code')),
        message: _read(json, 'message'),
      ),
      _ => throw DecodeException('Unknown run event type.', source: type),
    };
  }

  /// Stable snake_case name of this kind of event.
  String get type;

  /// This event as JSON.
  Map<String, Object?> toJson();

  @override
  bool operator ==(Object other) =>
      other is RunEvent && _jsonEquals(other.toJson(), toJson());

  @override
  int get hashCode => toJson().toString().hashCode;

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
/// the model writes.
final class OutputPatch extends RunEvent {
  /// Creates an output patch.
  const OutputPatch({required this.step, required this.patches});

  /// Generation these changes belong to.
  final int step;

  /// Changes, applied in order.
  final List<StructuredPatch> patches;

  @override
  String get type => 'output_patch';

  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'step': step,
    'patches': [for (final patch in patches) _patchToJson(patch)],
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
  /// Throws a [DecodeException] for another format or version.
  factory RunLog.fromJson(Map<String, Object?> json) {
    if (json['format'] != format || json['version'] != version) {
      throw DecodeException(
        'Expected a $format log, version $version.',
        source: {'format': json['format'], 'version': json['version']},
      );
    }
    final body = _map(json['body']);
    return RunLog([
      for (final event in _read<List<Object?>>(body, 'events'))
        RunEvent.fromJson(_map(event)),
    ]);
  }

  /// Envelope format name.
  static const format = 'seisei.run_log';

  /// Envelope format version.
  static const version = 1;

  /// Events, oldest first.
  final List<RunEvent> events;

  /// This log in the shared envelope: `format`, `version` and `body`.
  Map<String, Object?> toJson() => {
    'format': format,
    'version': version,
    'body': {
      'events': [for (final event in events) event.toJson()],
    },
  };

  @override
  bool operator ==(Object other) =>
      other is RunLog && _jsonEquals(other.toJson(), toJson());

  @override
  int get hashCode => events.length;
}

Map<String, Object?> _patchToJson(StructuredPatch patch) => {
  'op': patch.operation.name,
  'path': patch.path,
  if (patch.operation != StructuredPatchOperation.remove) 'value': patch.value,
};

StructuredPatch _patchFromJson(Map<String, Object?> json) {
  final path = [
    for (final segment in _read<List<Object?>>(json, 'path'))
      if (segment is String || segment is int)
        segment!
      else
        throw DecodeException('Bad patch path segment.', source: segment),
  ];
  return switch (json['op']) {
    'add' => StructuredPatch.add(path: path, value: json['value']),
    'replace' => StructuredPatch.replace(path: path, value: json['value']),
    'remove' => StructuredPatch.remove(path: path),
    final op => throw DecodeException('Unknown patch op.', source: op),
  };
}

Effect _effect(String name) {
  for (final effect in Effect.values) {
    if (effect.name == name) return effect;
  }
  throw DecodeException('Unknown tool effect.', source: name);
}

SeiseiErrorCode _errorCode(String name) {
  for (final code in SeiseiErrorCode.values) {
    if (code.name == name) return code;
  }
  throw DecodeException('Unknown error code.', source: name);
}

T _read<T>(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is T) return value;
  throw DecodeException('Expected "$key" to be a $T.', source: json);
}

Map<String, Object?> _map(Object? value) {
  if (value is Map) return value.cast<String, Object?>();
  throw DecodeException('Expected a JSON object.', source: value);
}

bool _jsonEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every(
          (key) => b.containsKey(key) && _jsonEquals(a[key], b[key]),
        );
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
