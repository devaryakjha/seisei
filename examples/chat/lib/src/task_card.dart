import 'package:seisei/seisei.dart';
import 'package:seisei_intents/seisei_intents.dart';
import 'package:tagflow/tagflow.dart';

/// A task the model suggests, returned as structured output.
final class TaskCard {
  /// Creates a task card.
  const TaskCard({
    required this.title,
    required this.summary,
    required this.steps,
    required this.minutes,
  });

  /// Decodes a task card after [schema] validation has passed.
  factory TaskCard.fromJson(Map<String, Object?> json) {
    return TaskCard(
      title: json['title']! as String,
      summary: json['summary']! as String,
      steps: (json['steps']! as List<Object?>).cast<String>(),
      minutes: json['minutes']! as int,
    );
  }

  /// Schema the provider's output must match.
  static const schema = ObjectSchema(
    name: 'TaskCard',
    required: {
      'title': StringSchema(),
      'summary': StringSchema(),
      'steps': ListSchema(StringSchema(), minItems: 1, maxItems: 5),
      'minutes': IntegerSchema(minimum: 1, maximum: 600),
    },
  );

  /// Short task title.
  final String title;

  /// One-sentence summary.
  final String summary;

  /// Ordered steps.
  final List<String> steps;

  /// Estimated effort in minutes.
  final int minutes;

  /// Converts the card to JSON-compatible data.
  Map<String, Object?> toJson() {
    return {
      'title': title,
      'summary': summary,
      'steps': steps,
      'minutes': minutes,
    };
  }

  /// The card as a tagflow document whose block ids start with [id].
  ///
  /// The text is plain spans with no links, so there is nothing for a
  /// content policy to remove.
  TagflowDocument toDocument(String id) {
    return TagflowDocument(
      blocks: [
        HeadingBlock(id: '$id-title', level: 3, spans: [Span(title)]),
        ParagraphBlock(id: '$id-summary', spans: [Span(summary)]),
        ListBlock(
          id: '$id-steps',
          ordered: true,
          items: [
            for (final (index, step) in steps.indexed)
              ListItem(
                id: '$id-step-$index',
                children: [
                  ParagraphBlock(
                    id: '$id-step-$index-text',
                    spans: [Span(step)],
                  ),
                ],
              ),
          ],
        ),
        ParagraphBlock(
          id: '$id-estimate',
          spans: [Span('About $minutes minutes')],
        ),
      ],
    );
  }
}

/// App action that adds a [TaskCard] to the app's task list.
///
/// The chat UI invokes it through an `AppActionBridge`. On Apple platforms
/// the same definition can be turned into an App Intent with the
/// `generate_apple_intents` tool from `seisei_intents`, so Siri and Shortcuts
/// reach the same handler.
const addTaskAction = AppActionDefinition(
  id: 'add_task',
  title: 'Add Task',
  description: 'Add a task to the Seisei chat task list.',
  parameters: {
    'type': 'object',
    'properties': {
      'title': {'type': 'string', 'title': 'Title'},
      'summary': {'type': 'string', 'title': 'Summary'},
      'steps': {
        'type': 'array',
        'items': {'type': 'string'},
        'title': 'Steps',
      },
      'minutes': {'type': 'integer', 'title': 'Minutes'},
    },
    'required': ['title', 'summary', 'steps', 'minutes'],
  },
);
