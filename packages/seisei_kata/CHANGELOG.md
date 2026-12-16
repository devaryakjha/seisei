## 0.3.0-dev.0

- First release. `AgentSession.tools()` turns a kata agent session into
  Seisei tools: `kata_describe` reads the grants (`Effect.read`) and
  `kata_apply` applies an intent through a grant at a revision
  (`Effect.write` by default, so the standard approval policy asks).
