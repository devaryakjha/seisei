import 'dart:async';

import 'package:meta/meta.dart';
import 'package:seisei/src/cancellation.dart';
import 'package:seisei/src/error.dart';
import 'package:seisei/src/message.dart';
import 'package:seisei/src/provider.dart';
import 'package:seisei/src/request.dart';
import 'package:seisei/src/run_event.dart';
import 'package:seisei/src/tool.dart';

/// The app's answer to an [ApprovalNeeded] event.
@immutable
final class Decision {
  /// Lets the call run.
  const Decision.approve() : approved = true, reason = null;

  /// Refuses the call. The model is told it was denied, with [reason] when
  /// given, and may carry on without it.
  const Decision.deny({this.reason}) : approved = false;

  /// Whether the call may run.
  final bool approved;

  /// Why the call was denied, sent to the model.
  final String? reason;
}

/// Decides, from a tool's [Effect], whether a call runs straight away, waits
/// for the app's [Decision], or is denied without asking.
@immutable
final class ApprovalPolicy {
  /// Asks before tools whose effect is in [ask], denies tools whose effect
  /// is in [deny], and runs the rest.
  const ApprovalPolicy({this.ask = const {}, this.deny = const {}});

  /// Asks before tools with an effect in [effects] and runs the rest.
  const ApprovalPolicy.askFor(Set<Effect> effects) : this(ask: effects);

  /// Runs every tool without asking. Use it only for trusted tools.
  static const allowAll = ApprovalPolicy();

  /// Runs read tools and asks before anything that writes or leaves the
  /// device. The default for [Run].
  static const standard = ApprovalPolicy.askFor({
    Effect.write,
    Effect.external,
  });

  /// Effects that wait for the app's decision.
  final Set<Effect> ask;

  /// Effects that are denied without asking. Wins over [ask].
  final Set<Effect> deny;
}

/// One model task with tools, from the first request to the final answer.
///
/// A run starts as soon as it is created and reports everything it does as
/// [events]. Calls that need approval wait until the app calls [decide].
/// The creator owns the run: call [cancel] when its result is no longer
/// wanted.
///
/// ```dart
/// final run = client.run(request, tools: [addTile]);
/// await for (final event in run.events) {
///   switch (event) {
///     case TextDelta(:final text):
///       transcript.write(text);
///     case ApprovalNeeded(:final call):
///       run.decide(call.id, await confirm(call));
///     case RunFinished():
///       break;
///     default:
///   }
/// }
/// final value = await run.result;
/// ```
final class Run<T> {
  /// Starts a run of [request] with [tools] on [provider]. Most apps call
  /// `SeiseiClient.run` instead.
  ///
  /// Each tool call is checked against [approve] first. A run that is still
  /// calling tools after [maxSteps] generations fails with
  /// [SeiseiErrorCode.toolStepLimitExceeded].
  Run({
    required SeiseiProvider provider,
    required GenerationRequest<T> request,
    List<Tool<Object?, Object?>> tools = const [],
    ApprovalPolicy approve = ApprovalPolicy.standard,
    int maxSteps = 8,
  }) : _provider = provider,
       _policy = approve,
       _maxSteps = maxSteps,
       _tools = {for (final tool in tools) tool.name: tool} {
    if (maxSteps < 1) {
      throw ArgumentError.value(maxSteps, 'maxSteps', 'Must be at least 1.');
    }
    if (_tools.length != tools.length) {
      throw ArgumentError.value(
        [for (final tool in tools) tool.name],
        'tools',
        'Tool names must be unique.',
      );
    }
    if (request.cancellation case final outer?) {
      unawaited(outer.whenCancelled.then((_) => cancel()));
    }
    _request = request.copyWith(
      tools: [
        ...request.tools,
        for (final tool in tools) tool.definition,
      ],
      cancellation: _cancellation,
    );
    // The run reports failure through events and [result]; an app that only
    // listens to events must not see an unhandled error.
    _result.future.ignore();
    unawaited(_drive());
  }

  final SeiseiProvider _provider;
  final ApprovalPolicy _policy;
  final int _maxSteps;
  final Map<String, Tool<Object?, Object?>> _tools;
  late GenerationRequest<T> _request;

  final _cancellation = CancellationToken();
  final _result = Completer<T>();
  final _events = <RunEvent>[];
  final _pending = <String, Completer<Decision>>{};
  var _changed = Completer<void>();

  /// Every event so far, then each new one until the run ends.
  ///
  /// Each listener gets the whole run from its first event, so listening
  /// late loses nothing. The stream closes after [RunFinished] or
  /// [RunFailed].
  Stream<RunEvent> get events async* {
    var index = 0;
    while (true) {
      while (index < _events.length) {
        yield _events[index++];
      }
      if (isDone) return;
      await _changed.future;
    }
  }

  /// The decoded final answer. Fails with a [SeiseiException] when the run
  /// fails or is cancelled.
  Future<T> get result => _result.future;

  /// Whether the run has finished or failed.
  bool get isDone => _result.isCompleted;

  /// The run so far, ready to save as JSON or replay in a test.
  RunLog get log => RunLog(List.of(_events));

  /// Calls waiting for [decide], by call id.
  Set<String> get pendingApprovals => Set.unmodifiable(_pending.keys);

  /// Answers the [ApprovalNeeded] event for [callId].
  ///
  /// Throws a [StateError] when no call with that id is waiting.
  void decide(String callId, Decision decision) {
    final pending = _pending.remove(callId);
    if (pending == null) {
      throw StateError('No tool call "$callId" is waiting for approval.');
    }
    pending.complete(decision);
  }

  /// Stops the run. It fails with [SeiseiErrorCode.cancelled]. Does nothing
  /// once the run is done.
  void cancel() {
    if (isDone) return;
    _cancellation.cancel();
    for (final pending in _pending.values) {
      pending.complete(const Decision.deny(reason: 'cancelled'));
    }
    _pending.clear();
  }

  void _emit(RunEvent event) {
    if (isDone) return;
    _events.add(event);
    final changed = _changed;
    _changed = Completer<void>();
    changed.complete();
  }

  Future<void> _drive() async {
    try {
      for (var step = 1; ; step++) {
        final reply = await _generate(step);
        if (reply.toolCalls.isEmpty) {
          _finish(RunFinished(output: reply.output), reply.value as T);
          return;
        }
        if (step >= _maxSteps) {
          throw SeiseiException(
            SeiseiErrorCode.toolStepLimitExceeded,
            'The model was still calling tools after $_maxSteps steps.',
            source: reply.toolCalls,
          );
        }
        final results = <GenerationMessage>[];
        for (final call in reply.toolCalls) {
          final result = await _runTool(step, call);
          _throwIfCancelled();
          results.add(GenerationMessage.toolResult(result));
        }
        _request = _request.appending([
          GenerationMessage.assistant(
            text: reply.text.isEmpty ? null : reply.text,
            toolCalls: reply.toolCalls,
          ),
          ...results,
        ]);
      }
    } on SeiseiException catch (error) {
      _fail(error);
    } on Exception catch (error) {
      _fail(
        SeiseiException(
          SeiseiErrorCode.providerUnavailable,
          '$error',
          source: error,
        ),
      );
    }
  }

  Future<_StepReply> _generate(int step) async {
    _throwIfCancelled();
    Object? output;
    final request = _request.copyWith(
      decode: (raw) {
        output = raw;
        return _request.decode(raw);
      },
    );
    final text = StringBuffer();
    var toolCalls = const <ToolCall>[];
    Object? value;
    await for (final chunk in _provider.stream(request)) {
      if (chunk.delta case final delta? when delta.isNotEmpty) {
        text.write(delta);
        _emit(TextDelta(step: step, text: delta));
      }
      if (chunk.structuredPatches.isNotEmpty) {
        _emit(OutputPatch(step: step, patches: chunk.structuredPatches));
      }
      if (chunk.isDone) {
        toolCalls = chunk.toolCalls;
        value = chunk.value;
      }
    }
    _emit(StepFinished(step: step, toolCalls: toolCalls, output: output));
    return _StepReply(
      text: text.toString(),
      toolCalls: toolCalls,
      value: value,
      output: output,
    );
  }

  Future<ToolResult> _runTool(int step, ToolCall call) async {
    final tool = _tools[call.name];
    if (tool == null) {
      final result = ToolResult(
        callId: call.id,
        name: call.name,
        content: 'No tool named "${call.name}" is available.',
        isError: true,
      );
      _emit(ToolFinished(step: step, result: result));
      return result;
    }
    _emit(ToolRequested(step: step, call: call, effect: tool.effect));

    final decision = await _approve(step, call, tool.effect);
    if (decision != null) {
      _emit(
        ApprovalDecided(
          step: step,
          callId: call.id,
          approved: decision.approved,
          reason: decision.reason,
        ),
      );
    }
    final result = decision == null || decision.approved
        ? await tool.invoke(call)
        : ToolResult(
            callId: call.id,
            name: call.name,
            content: {
              'error': 'denied',
              'reason': ?decision.reason,
            },
            isError: true,
          );
    _emit(ToolFinished(step: step, result: result));
    return result;
  }

  /// Returns `null` when the call needs no decision.
  Future<Decision?> _approve(int step, ToolCall call, Effect effect) async {
    if (_policy.deny.contains(effect)) {
      return const Decision.deny(reason: 'not allowed by policy');
    }
    if (!_policy.ask.contains(effect)) return null;
    final decision = Completer<Decision>();
    _pending[call.id] = decision;
    _emit(ApprovalNeeded(step: step, call: call, effect: effect));
    return decision.future;
  }

  void _throwIfCancelled() {
    if (_cancellation.isCancelled) {
      throw const SeiseiException(
        SeiseiErrorCode.cancelled,
        'The run was cancelled.',
      );
    }
  }

  void _finish(RunFinished event, T value) {
    _emit(event);
    _result.complete(value);
    _changed.complete();
  }

  void _fail(SeiseiException error) {
    _emit(RunFailed(code: error.code, message: error.message));
    _result.completeError(error);
    _changed.complete();
  }
}

final class _StepReply {
  const _StepReply({
    required this.text,
    required this.toolCalls,
    required this.value,
    required this.output,
  });

  final String text;
  final List<ToolCall> toolCalls;
  final Object? value;
  final Object? output;
}
