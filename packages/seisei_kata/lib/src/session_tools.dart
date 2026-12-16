import 'package:kata/agent.dart';
import 'package:seisei/seisei.dart';

/// Seisei tools for a kata [AgentSession].
extension AgentSessionTools on AgentSession {
  /// Tools that let a model read this session and act through its grants.
  ///
  /// - `<prefix>_describe` ([Effect.read]) returns each grant's kind,
  ///   revision, allowed intent types, writable IDs and visible state.
  /// - `<prefix>_apply` ([applyEffect], [Effect.write] by default) applies
  ///   one intent through a named grant at the revision the model last saw.
  ///   It is left out when no grant allows an intent.
  ///
  /// The session id never reaches the model: the tools add it to each
  /// request. Every outcome is a result, not an error: `{"code": ...}`,
  /// plus the grant's fresh description when the intent was accepted, or
  /// the whole session when the model's revision was stale.
  ///
  /// The apply tool's input lists the grant names and intent types that
  /// were open when [tools] was called.
  List<Tool<Map<String, Object?>, Map<String, Object?>>> tools({
    String prefix = 'kata',
    Effect applyEffect = Effect.write,
  }) {
    final grants = _grants();
    final intents = <String>{
      for (final grant in grants.values)
        ...?(grant['intents'] as List<Object?>?)?.cast<String>(),
    };
    return [
      Tool(
        name: '${prefix}_describe',
        description:
            'Lists what you may see and change in the app: each grant '
            'with its kind, revision, allowed intent types, writable IDs '
            'and visible state.',
        input: const ObjectSchema(),
        decode: (json) => json,
        effect: Effect.read,
        handler: (_) => _read(),
      ),
      if (intents.isNotEmpty)
        Tool(
          name: '${prefix}_apply',
          description:
              'Applies one intent through a grant. Pass the revision from '
              'the latest description of that grant. Returns a code: '
              'changed or unchanged with the fresh grant, stale with the '
              'whole session to retry from, or a rejection such as denied.',
          input: ObjectSchema(
            required: {
              'grant': Schema.string(oneOf: [...grants.keys]),
              'revision': const Schema.integer(minimum: 0),
              'intent': Schema.object(
                required: {
                  'type': Schema.string(oneOf: [...intents]),
                },
                allowUnknown: true,
                description:
                    "The intent: its type plus that type's fields, "
                    'such as {"type": "selection.toggle", "id": "a"}.',
              ),
            },
          ),
          decode: (json) => json,
          effect: applyEffect,
          handler: _apply,
        ),
    ];
  }

  Map<String, Map<String, Object?>> _grants() {
    final body = describe()['body']! as Map<String, Object?>;
    return (body['grants']! as Map<String, Object?>).cast();
  }

  Map<String, Object?> _read() {
    try {
      return {'code': 'ok', 'grants': _grants()};
      // AgentSession has no public closed check: describe() throws a
      // StateError whose message is the result code.
      // ignore: avoid_catching_errors
    } on StateError catch (error) {
      return {'code': error.message};
    }
  }

  Map<String, Object?> _apply(Map<String, Object?> input) {
    final result = apply({
      'format': AgentSession.requestFormat,
      'version': AgentSession.version,
      'revision': input['revision'],
      'body': {
        'session': id,
        'grant': input['grant'],
        'intent': input['intent'],
      },
    });
    return {
      'code': result.code.code,
      'message': ?result.message,
      'grant': ?result.value,
      if (result.code == ResultCode.stale) 'grants': _grants(),
    };
  }
}
