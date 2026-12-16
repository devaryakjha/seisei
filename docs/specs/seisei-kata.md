# seisei_kata: kata agent sessions as tools

Status: implemented in `packages/seisei_kata` (issue #58).

## Goal

Let a model act on an app's interaction state (a board, a selection, a
picker) only where the app allows it, with the same guarantees kata gives
any agent: scoped grants, revision checks, revocation.

## Shape

`AgentSession.tools({prefix = 'kata', applyEffect = Effect.write})` returns:

| Tool | Effect | Input | Result |
| --- | --- | --- | --- |
| `<prefix>_describe` | read | none | `{code: ok, grants}`, or `{code: expired \| revoked}` |
| `<prefix>_apply` | `applyEffect` | `{grant, revision, intent}` | `{code, message?, grant?, grants?}` |

- The apply tool's schema lists the grant names and the union of intent
  types open when `tools()` is called. Intent fields are left open
  (`allowUnknown`); kata's strict intent decoder checks them and its error
  message goes back to the model with `invalid`.
- The tools add the session id and the `kata.agent` envelope. The model
  never sees or sends the session id.
- Every kata outcome is a tool result, not a tool error, so the model can
  recover: `changed`/`unchanged` carry the grant's fresh description,
  `stale` carries every open grant so the model can retry at the new
  revision.
- Grants decide what may change; Seisei's approval policy decides whether a
  change runs. With the default `ApprovalPolicy.standard` the apply tool
  asks first. Pass `applyEffect: Effect.read` only for grants whose changes
  are harmless to repeat, such as highlighting.
- Tool names use `_` because OpenAI and Anthropic reject dots in names.

## Follow-ups

- kata could publish a kiso schema per intent type (a `Schema.tagged` on
  `type`); the apply tool would then send exact intent shapes instead of an
  open object.
