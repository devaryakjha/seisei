## Unreleased

- **Breaking:** structured output schemas are kiso `ObjectSchema`s. Invalid
  replies, tool input and decoder failures throw `SeiseiException` with
  `decodeFailed`, and streamed chunks carry `outputOps` instead of
  `structuredPatches`.
- **Breaking:** the Dart SDK lower bound is now `3.11.0`, the floor of the
  shared `kiso` package.

## 0.3.0-dev.0

- Add `AnthropicProvider`, a Seisei provider for the Anthropic Messages API:
  text, structured output through `output_config.format`, SSE streaming
  with partial values, and tool calls mapped to `ToolDefinition`,
  `ToolCall` and `ToolResult`.
- Map API failures to `SeiseiErrorCode`: `unauthorized`, `rateLimited` (with
  `retry-after`), `timeout`, `cancelled`, `refused` (`stop_reason:
  refusal`) and `truncated` (`max_tokens` before the reply was complete).
- Add `AnthropicRetryPolicy` for rate limits and overloaded or transient
  server errors.
