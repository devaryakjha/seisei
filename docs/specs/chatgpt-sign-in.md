# Sign in with ChatGPT and the Responses API

Status: implemented in `packages/seisei_openai` (`OpenAiResponsesProvider`)
and `packages/seisei_chatgpt` (`ChatGptAccount`).

## Goal

Let a person power an app with their own ChatGPT plan instead of an API
key, through the flow OpenAI documents for open-source and locally run
apps. Canvas needs this because on-device models were not reliable enough.

## What providers allow (checked 2026-12-17)

- **OpenAI** allows it: Sign in with ChatGPT gives plan usage to
  open-source and locally run apps without approval, through the public
  Responses API only (`store: false`, `stream: true`). Hosted or paid apps
  need OpenAI's interest form first.
- **Anthropic** does not: Claude Free, Pro and Max sign-in tokens may only
  be used in Claude Code and claude.ai. Sign in with Claude (beta) is
  identity only. Apps take an Anthropic API key (`seisei_anthropic`); Max,
  Ultra and Team plans include monthly API credits a person can link to
  their Console organization.

## Shape

- `OpenAiResponsesProvider` is a general Responses API provider: an API key
  or a `headersProvider`, structured output through `text.format`, function
  tools as `function_call` / `function_call_output` items, `instructions`,
  `max_output_tokens`, `temperature`. It always streams over the wire;
  `generate` collects the stream. A response counts only after
  `response.completed` (or `response.incomplete`, which maps to
  `FinishReason.length` or `contentFilter`). `response.failed` and `error`
  events fail the request with an `OpenAiApiError` source.
- The plan limit (`subscription_sharing_usage_limit_exceeded`) is a
  `RateLimitedException` that the retry policy never retries.
- `ChatGptAccount` owns the OAuth flow and tokens and nothing else: the app
  supplies `openBrowser` and a `ChatGptStore`, so it carries no UI and no
  Flutter dependency.
  - First sign-in: `client_id=dynamic_agent_client`, `agent_name_hint`, a
    persisted `ext_agent_host_id` (`urn:uuid:`), PKCE S256, `state`,
    `nonce`, scopes `openid profile email offline_access resource.invoke
    chatgpt.tokens.use.direct`, `resource=https://api.openai.com/v1`, and a
    loopback redirect on 127.0.0.1 (port 1455, or any free one).
  - The callback's issued `client_id` is saved and reused; later sign-ins
    omit `agent_name_hint`.
  - The ID token's issuer, audience, nonce and expiry are checked. Its
    signature is not: it comes straight from the token endpoint over TLS
    (OpenID Connect Core 3.1.3.7).
  - A sign-in without `chatgpt.tokens.use.direct` fails with
    `planNotGranted`.
  - Refresh happens a minute before expiry, one at a time, and saves the
    rotated refresh token. A refused refresh signs the person out and emits
    `null` on `changes`.
  - `models()` lists `GET /v1/models` entries with `visibility == "list"`.
  - `signOut()` revokes the refresh token at the discovery document's
    revocation endpoint, best effort, then forgets it.
