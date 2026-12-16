## Unreleased

- **Breaking:** structured output uses kiso's `ObjectSchema`, sent in the
  prompt with `toJsonSchema()`. `JsonStructuredOutput.encodeSchema` is gone,
  and `parse` throws `SeiseiException` with `decodeFailed` instead of
  `DecodeException`.
- **Breaking:** the Dart SDK lower bound is now `3.11.0`, the floor of the
  shared `kiso` package.

## 0.3.0-dev.0

- Initial release: `GeminiNanoProvider`, the `GeminiNanoBackend` interface,
  and JSON-prompted structured output validated against `ObjectSchema` with
  one retry.
