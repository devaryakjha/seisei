import 'dart:async';

import 'package:seisei/seisei.dart';
import 'package:tagflow/tagflow.dart';

/// Builds a [MarkdownStream] from [chunks] of Markdown, closing it when
/// [chunks] is done.
///
/// [adapter] parses the text and applies its content policy, so links and
/// images in model output are checked before they render.
///
/// ```dart
/// final answer = streamMarkdown(provider.stream(request).text);
/// TagflowView(document: answer.document);
/// ```
MarkdownStream streamMarkdown(
  Stream<String> chunks, {
  MarkdownAdapter adapter = const MarkdownAdapter(),
}) {
  final stream = MarkdownStream(adapter: adapter);
  // The stream reports the source's end by closing; a source error leaves
  // the text so far in place.
  unawaited(stream.addStream(chunks).catchError((Object _) => stream.close()));
  return stream;
}

/// Renders the text a [Run] writes as Markdown.
extension RunMarkdown<T> on Run<T> {
  /// The text of every [TextDelta], in order. Text from a later step starts
  /// a new paragraph, so a model that writes before and after a tool call
  /// does not run two answers together.
  Stream<String> get markdown async* {
    int? step;
    await for (final event in events) {
      if (event case TextDelta(step: final at, :final text)) {
        if (step != null && at != step) yield '\n\n';
        step = at;
        yield text;
      }
    }
  }

  /// A [MarkdownStream] of this run's [markdown], closed when the run
  /// finishes or fails. Read the run's outcome from [Run.result].
  ///
  /// ```dart
  /// final answer = client.run(request).markdownDocument();
  /// answer.updates.listen((update) => setState(() {}));
  /// TagflowView(document: answer.document);
  /// ```
  MarkdownStream markdownDocument({
    MarkdownAdapter adapter = const MarkdownAdapter(),
  }) => streamMarkdown(markdown, adapter: adapter);
}
