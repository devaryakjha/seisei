import 'dart:async';

import 'package:meta/meta.dart';
import 'package:seisei/seisei.dart';
import 'package:seisei_tagflow/src/output.dart';
import 'package:tagflow/tagflow.dart';

/// One update published by [TagflowOutputStream.updates].
@immutable
final class TagflowOutputUpdate {
  /// Creates an update.
  const TagflowOutputUpdate({
    required this.document,
    required this.patch,
    required this.isClosed,
  });

  /// The document after this update.
  final TagflowDocument document;

  /// The patch that turned the previous document into [document]. Blocks it
  /// does not touch are the same instances as before.
  final DocumentPatch patch;

  /// Whether this is the final update, published by
  /// [TagflowOutputStream.close].
  final bool isClosed;
}

/// Builds a [TagflowDocument] from structured output that streams in as
/// value patches, such as a run's [OutputPatch] events for a
/// [TagflowOutput.request].
///
/// [add] applies ops to the JSON so far, which starts as an empty object.
/// The longest run of leading blocks that each match the block schema is
/// decoded with ids from their position, so a block keeps its id while its
/// text grows, and the result passes through [policy]. [updates] publishes
/// one [TagflowOutputUpdate] per change, with top-level [BlockOp]s diffed by
/// id, the same shape as tagflow's `MarkdownStream`.
final class TagflowOutputStream {
  /// Creates an empty stream that applies [policy].
  TagflowOutputStream({this.policy = const ContentPolicy()});

  /// The policy applied to every document this stream publishes.
  final ContentPolicy policy;

  final StreamController<TagflowOutputUpdate> _updates =
      StreamController.broadcast(sync: true);

  Object? _json = const <String, Object?>{};
  TagflowDocument _document = TagflowDocument.empty();
  bool _closed = false;

  /// The current document.
  TagflowDocument get document => _document;

  /// The structured output so far, as JSON.
  Object? get json => _json;

  /// Whether [close] was called.
  bool get isClosed => _closed;

  /// One event per change of [document]. Done after the final update from
  /// [close].
  Stream<TagflowOutputUpdate> get updates => _updates.stream;

  /// Applies [ops] to the output so far and updates [document].
  ///
  /// Throws a [SeiseiException] with [SeiseiErrorCode.decodeFailed] when the
  /// ops do not apply, and a [StateError] after [close].
  void add(List<ValueOp> ops) {
    if (_closed) throw StateError('Cannot add ops to a closed stream.');
    final result = applyValueOps(_json, ops);
    if (!result.isAccepted) {
      throw SeiseiException(
        SeiseiErrorCode.decodeFailed,
        'Output patch did not apply: ${result.message}',
        source: ops,
      );
    }
    _json = result.value;
    _publish();
  }

  /// Starts again from an empty object, as at the start of a new step.
  void reset() {
    _json = const <String, Object?>{};
  }

  /// Publishes the final update and ends [updates]. Calling it again has no
  /// effect.
  void close() {
    if (_closed) return;
    _closed = true;
    _publish(force: true);
    unawaited(_updates.close());
  }

  void _publish({bool force = false}) {
    final next = policy.apply(TagflowDocument(blocks: _completeBlocks()));
    final patch = DocumentPatch(
      baseRevision: _document.revision,
      ops: _diff(_document.blocks, next.blocks),
    );
    if (patch.ops.isEmpty && !force) return;
    final applied = _document.apply(patch);
    // The diff only names ids it just read from the current document.
    if (!applied.isAccepted) throw StateError('Rejected patch: $applied');
    _document = applied.value!;
    _updates.add(
      TagflowOutputUpdate(document: _document, patch: patch, isClosed: _closed),
    );
  }

  List<Block> _completeBlocks() {
    final cleaned = TagflowOutput.schema.dropAbsentNulls(_json);
    final blocks = switch (cleaned) {
      {'blocks': final List<Object?> blocks} => blocks,
      _ => const <Object?>[],
    };
    final complete = blocks.takeWhile(acceptsModelBlock).toList();
    try {
      return decodeModelBlocks(complete);
    } on SeiseiException {
      // A block can match the schema and still be rejected by tagflow, such
      // as a blank id; show nothing new until the model fixes it.
      return _document.blocks;
    }
  }
}

/// Feeds a [TagflowOutputStream] from a [Run]'s structured output.
extension RunTagflowOutput<T> on Run<T> {
  /// A [TagflowOutputStream] fed by this run's [OutputPatch] events and
  /// closed when the run finishes or fails. Each step starts from an empty
  /// object. Read the decoded answer from [Run.result].
  TagflowOutputStream outputDocument({
    ContentPolicy policy = const ContentPolicy(),
  }) {
    final stream = TagflowOutputStream(policy: policy);
    Future<void> feed() async {
      int? step;
      try {
        await for (final event in events) {
          if (stream.isClosed) return;
          if (event case OutputPatch(step: final at, :final ops)) {
            if (step != null && at != step) stream.reset();
            step = at;
            stream.add(ops);
          }
        }
      } on SeiseiException {
        // A broken patch ends the preview; the run reports its own outcome.
      }
      stream.close();
    }

    unawaited(feed());
    return stream;
  }
}

/// The ops that turn the top-level [previous] blocks into [next]: removes,
/// in-place replaces and inserts after the preceding block, since streamed
/// output never reorders blocks.
List<BlockOp> _diff(List<Block> previous, List<Block> next) {
  final before = {for (final block in previous) block.id: block};
  final nextIds = {for (final block in next) block.id};
  final ops = <BlockOp>[
    for (final block in previous)
      if (!nextIds.contains(block.id)) BlockOp.remove(block.id),
  ];
  String? preceding;
  for (final block in next) {
    final old = before[block.id];
    if (old == null) {
      final at = preceding == null ? Place.start() : Place.after(preceding);
      ops.add(BlockOp.insert([block], at: at));
    } else if (old != block) {
      ops.add(BlockOp.replace(block.id, block));
    }
    preceding = block.id;
  }
  return ops;
}
