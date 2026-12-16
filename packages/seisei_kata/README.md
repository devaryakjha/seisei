# seisei_kata

kata agent sessions as [Seisei](https://github.com/devaryakjha/seisei)
tools. The app decides what a model may see and change by granting it
scoped access to kata controllers; the model reads and acts through two
tools.

```dart
final session = AgentSession(
  grants: {'board': board.grant(visible: ids, writable: ids)},
  lifetime: const Duration(minutes: 15),
);

final run = client.run(
  GenerationRequest(prompt: 'Move the weather tile right', decode: (r) => '$r'),
  tools: session.tools(),
);
```

- `kata_describe` (`Effect.read`) lists each grant: its kind, revision,
  allowed intent types, writable IDs and visible state.
- `kata_apply` (`Effect.write` unless you pass `applyEffect`) applies one
  intent through a grant at the revision the model last saw. It is left out
  when no grant allows an intent.

The session id stays in your code; the tools add it to each request. Every
outcome comes back to the model as a result code: `changed` or `unchanged`
with the fresh grant, `stale` with the whole session to retry from, or a
rejection such as `denied`, `expired` or `revoked`. Revoke the session to
cut the model off; the controllers and other grants stay as they are.

Pass a `prefix` to `tools()` when a run uses more than one session.
