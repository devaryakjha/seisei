import 'package:flutter/foundation.dart';
import 'package:seisei/seisei.dart';
import 'package:seisei_chat/src/task_card.dart';
import 'package:seisei_intents/seisei_intents.dart';
import 'package:seisei_tagflow/seisei_tagflow.dart';
import 'package:tagflow/tagflow.dart';

/// One entry in the chat transcript.
sealed class ChatMessage {
  const ChatMessage();
}

/// A prompt the user sent.
final class UserMessage extends ChatMessage {
  /// Creates a user message.
  const UserMessage(this.text);

  /// Prompt text.
  final String text;
}

/// A streamed Markdown answer.
final class AnswerMessage extends ChatMessage {
  /// Creates an answer backed by [markdown].
  AnswerMessage(this.markdown);

  /// Markdown stream the answer is rendered from, fed by a run.
  final MarkdownStream markdown;

  /// Error that ended the stream early, if any.
  String? error;
}

/// A structured task card rendered as a tagflow document.
final class CardMessage extends ChatMessage {
  /// Creates a card message.
  CardMessage({required this.card, required this.document});

  /// Decoded structured output.
  final TaskCard card;

  /// Tagflow document built from the card.
  final TagflowDocument document;

  /// Whether the add task action ran for this card.
  bool added = false;
}

/// A request that failed before producing an answer.
final class ErrorMessage extends ChatMessage {
  /// Creates an error message.
  const ErrorMessage(this.text);

  /// Error description.
  final String text;
}

/// Sends prompts through a [SeiseiClient] and keeps the transcript.
final class ChatController extends ChangeNotifier {
  /// Creates a controller for [provider].
  ///
  /// [privacyPolicy] must allow the provider: cloud providers such as
  /// `OpenAiCompatibleProvider` need [PrivacyPolicy.cloudAllowed].
  ChatController({
    required SeiseiProvider provider,
    this.privacyPolicy = PrivacyPolicy.onDevicePreferred,
  }) : _client = SeiseiClient(provider: provider);

  final SeiseiClient _client;

  /// Privacy policy sent with every request.
  final PrivacyPolicy privacyPolicy;

  final List<ChatMessage> _messages = [];
  final List<TaskCard> _tasks = [];
  var _busy = false;
  var _disposed = false;
  var _nextId = 0;

  /// Transcript, oldest first.
  List<ChatMessage> get messages => List.unmodifiable(_messages);

  /// Tasks added through [addTaskAction].
  List<TaskCard> get tasks => List.unmodifiable(_tasks);

  /// Whether a request is in flight.
  bool get busy => _busy;

  /// Streams a Markdown answer to [prompt].
  Future<void> ask(String prompt) async {
    if (_busy || prompt.trim().isEmpty) return;
    final run = _client.run(
      GenerationRequest<String>(
        prompt: prompt,
        capabilities: {ModelCapability.streaming},
        privacyPolicy: privacyPolicy,
        decode: (rawValue) => rawValue is String ? rawValue : '',
      ),
    );
    // The run's text streams into a tagflow document; each update patches
    // it, so finished blocks keep their widgets while the tail grows.
    final answer = AnswerMessage(run.markdownDocument());
    answer.markdown.updates.listen((_) => _notify());
    _start(prompt, answer);
    try {
      await run.result;
    } on Object catch (error) {
      answer.error = _describe(error);
    }
    _finish();
  }

  /// Asks for a structured [TaskCard] about [prompt] and renders it as a
  /// tagflow document.
  Future<void> askForCard(String prompt) async {
    if (_busy || prompt.trim().isEmpty) return;
    _start(prompt, null);

    final request = GenerationRequest<TaskCard>(
      prompt:
          'Turn this into a task card: a short title, a one-sentence '
          'summary, up to five steps, and an estimate in minutes. '
          'Request: $prompt',
      privacyPolicy: privacyPolicy,
      schema: TaskCard.schema,
      decode: (rawValue) =>
          TaskCard.schema.decodeOutput(rawValue, TaskCard.fromJson),
    );
    try {
      final response = await _client.generate(request);
      final card = response.value;
      final document = card.toDocument('card-${_nextId++}');
      _messages.add(CardMessage(card: card, document: document));
    } on Object catch (error) {
      _messages.add(ErrorMessage(_describe(error)));
    }
    _finish();
  }

  /// Handles [addTaskAction] invocations from the UI or the platform.
  Future<AppActionResult> handleAddTask(AppActionInvocation invocation) async {
    // Arguments come from the platform or a model's tool call: check them
    // strictly before decoding.
    TaskCard.schema.check(invocation.arguments);
    final card = TaskCard.fromJson(invocation.arguments);
    _tasks.add(card);
    _notify();
    return AppActionResult(value: {'taskCount': _tasks.length});
  }

  /// Runs [addTaskAction] for [message] through [bridge].
  Future<void> addTask(CardMessage message, AppActionBridge bridge) async {
    if (message.added) return;
    await bridge.invoke(
      AppActionInvocation(
        id: addTaskAction.id,
        arguments: message.card.toJson(),
      ),
    );
    message.added = true;
    _notify();
  }

  void _start(String prompt, ChatMessage? reply) {
    _busy = true;
    _messages.add(UserMessage(prompt));
    if (reply != null) _messages.add(reply);
    notifyListeners();
  }

  void _finish() {
    _busy = false;
    _notify();
  }

  // Requests can finish after the screen that owns this controller is gone.
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  String _describe(Object error) {
    return switch (error) {
      SeiseiException(:final message) => message,
      _ => error.toString(),
    };
  }

  @override
  void dispose() {
    _disposed = true;
    for (final message in _messages) {
      if (message is AnswerMessage) message.markdown.dispose();
    }
    super.dispose();
  }
}
