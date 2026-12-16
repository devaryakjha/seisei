import 'dart:async';

import 'package:seisei/seisei.dart';

/// A provider that answers each generation with the matching step of a
/// saved [RunLog], so a recorded run replays with no model and no network.
///
/// Generation `n` streams the text deltas and output patches of step `n`
/// in their recorded order, then the step's tool calls or its output.
final class ReplayProvider implements SeiseiProvider {
  /// Creates a provider that replays [log].
  ReplayProvider(this.log, {this.id = 'replay'});

  /// The run being replayed.
  final RunLog log;

  @override
  final String id;

  var _step = 0;

  @override
  Future<ProviderAvailability> availability() async {
    return ProviderAvailability.available(
      capabilities: {
        ModelCapability.structuredGeneration,
        ModelCapability.streaming,
        ModelCapability.toolCalling,
        ModelCapability.multiTurn,
      },
    );
  }

  @override
  Future<GenerationResponse<T>> generate<T>(
    GenerationRequest<T> request,
  ) async {
    final chunks = await stream(request).toList();
    final last = chunks.last;
    if (last.toolCalls.isNotEmpty) {
      return GenerationResponse<T>.toolCalls(
        toolCalls: last.toolCalls,
        providerId: id,
      );
    }
    return GenerationResponse<T>(value: last.value as T, providerId: id);
  }

  @override
  Stream<GenerationChunk<T>> stream<T>(GenerationRequest<T> request) async* {
    final step = ++_step;
    StepFinished? finished;
    for (final event in log.events) {
      switch (event) {
        case TextDelta(step: final s, :final text) when s == step:
          yield GenerationChunk<T>(providerId: id, delta: text);
        case OutputPatch(step: final s, :final patches) when s == step:
          yield GenerationChunk<T>(providerId: id, structuredPatches: patches);
        case StepFinished(step: final s) when s == step:
          finished = event;
        default:
      }
    }
    if (finished == null) {
      throw StateError('The log has no step $step to replay.');
    }
    yield GenerationChunk<T>(
      providerId: id,
      toolCalls: finished.toolCalls,
      value: finished.toolCalls.isEmpty
          ? request.decode(finished.output)
          : null,
      isDone: true,
    );
  }
}

/// Replays [log]: [start] begins a run on a client backed by a
/// [ReplayProvider], and every approval is answered as the log answered it.
///
/// Returns the run once it is done, so a test can compare its log with the
/// recorded one:
///
/// ```dart
/// final run = await replayRun(saved, (client) => client.run(
///   request,
///   tools: [addTile],
/// ));
/// expect(run.log.events, saved.events);
/// ```
///
/// Throws a [StateError] when the new run asks for an approval the log
/// never decided.
Future<Run<T>> replayRun<T>(
  RunLog log,
  Run<T> Function(SeiseiClient client) start,
) async {
  final decisions = {
    for (final event in log.events)
      if (event case ApprovalDecided(
        :final callId,
        :final approved,
        :final reason,
      ))
        callId: approved
            ? const Decision.approve()
            : Decision.deny(reason: reason),
  };
  final run = start(SeiseiClient(provider: ReplayProvider(log)));
  await for (final event in run.events) {
    if (event case ApprovalNeeded(:final call)) {
      final decision = decisions[call.id];
      if (decision == null) {
        run.cancel();
        throw StateError('The log has no decision for call "${call.id}".');
      }
      run.decide(call.id, decision);
    }
  }
  return run;
}
