/// Model output as tagflow documents.
///
/// Stream a run's Markdown answer into a `MarkdownStream` with
/// `run.markdownDocument()`, ask for structured content with
/// `TagflowOutput.request`, and preview it while it streams with
/// `run.outputDocument()`. Everything a model writes passes
/// through a tagflow `ContentPolicy`. Render the documents with
/// `tagflow_flutter`'s `TagflowView`.
library;

export 'src/markdown.dart';
export 'src/output.dart' show TagflowOutput;
export 'src/output_stream.dart';
