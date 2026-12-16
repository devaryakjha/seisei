## Unreleased

- A `null` on an optional field that is not nullable now reads as absent, in
  structured output and in tool arguments, because models often write
  `null` for a field they leave out. New `ObjectSchema.dropAbsentNulls`.
- **Breaking:** schemas come from the shared `kiso` package, re-exported by
  `package:seisei/seisei.dart`. `ObjectSchema` is now kiso's
  (`ObjectSchema(required: {...}, optional: {...})` of `Schema`s), and
  `ObjectField`, `ObjectFieldType`, `SeiseiSchema`, `SchemaValidationError`
  and `encodeJsonSchema` are gone: use `Schema.string`, `integer`, `number`,
  `boolean`, `nullValue`, `json`, `list`, `anyOf`, `tagged`, `nullable()`,
  `SchemaError` (with JSON Pointer paths such as `/author/name`) and
  `toJsonSchema()`. Objects now reject fields they do not list, and a
  present `null` only passes a field that accepts it.
- **Breaking:** `ObjectSchema.decode(value, fromJson)` is now the
  `decodeOutput` extension, next to `checkOutput`. Both throw a
  `SeiseiException` with `SeiseiErrorCode.decodeFailed`.
- **Breaking:** seisei's `DecodeException` is gone. Model output that cannot
  be decoded throws `SeiseiException(SeiseiErrorCode.decodeFailed, ...)`, and
  wire and log decoding (`RunEvent.fromJson`, `RunLog.fromJson`,
  `ToolCall.fromJson`, `ToolResult.fromJson`) throws kiso's
  `DecodeException`, with a `code` and a JSON Pointer `path`.
- **Breaking:** `StructuredPatch`, `StructuredPatchOperation` and
  `diffStructuredValues` are gone. `GenerationChunk.structuredPatches` is
  now `outputOps`, a list of kiso `ValueOp`s (RFC 6902 `add`, `replace`,
  `remove` with JSON Pointer paths); use `diffJson` and `applyValueOps`.
- **Breaking:** `OutputPatch.patches` is now `OutputPatch.ops`, written as
  RFC 6902 ops. `RunLog` is a kiso `JsonFormat` (`RunLog.jsonFormat`) at
  version 2; other versions fail with `unsupported_version`.
- `Tool.input` takes a kiso `ObjectSchema`, sent with `toJsonSchema()`.
- `ToolCall` and `ToolResult` compare JSON by value with kiso's `jsonEquals`.
- **Breaking:** the Dart SDK lower bound is now `3.11.0`, the floor of the
  shared `kiso` package.
- **Breaking:** `SeiseiClient.runTools`, `ToolHandler`, `ToolApproval`,
  `ToolRejectedException` and `SeiseiErrorCode.toolRejected` are gone. Use
  `SeiseiClient.run`, which returns a `Run`: an object that emits
  JSON-serializable `RunEvent`s, waits for `Run.decide` on tools that need
  approval, and supports `cancel()`, a step limit and `log`. A denied call
  now goes back to the model as an error result instead of throwing.
- Add typed `Tool<I, O>` with an `Effect` (`read`, `write`, `external`) and
  `ApprovalPolicy` over effects. The default runs read tools and asks before
  writes and external effects.
- Add `RunLog`, a `seisei.run_log` envelope, and JSON codecs for
  `ToolCall` and `ToolResult`.

## 0.3.0-dev.0

`0.2.0-dev.0` was never published, so this is the first release with the
changes listed under it too.

- **Breaking:** `GenerationRequest` holds a conversation. `messages` is a
  list of `GenerationMessage`s (`system`, `user`, `assistant`,
  `toolResult`); the `prompt:` constructor stays as a single-turn shortcut
  and `prompt` now returns the last user message. Use
  `GenerationRequest.conversation(...)` for several turns.
  ([#24](https://github.com/devaryakjha/seisei/issues/24))
- Add `GenerationRequest.instructions`, `GenerationOptions` (temperature,
  max output tokens, stop sequences, seed) and
  `GenerationRequest.requiredCapabilities`, which adds the capabilities the
  request implies. New `ModelCapability.multiTurn`, `stopSequences` and
  `seed`.
- Add `GenerationRequest.schema`, an optional `ObjectSchema` that every
  provider sends in its own format and validates the reply against, and
  `GenerationRequest.structured(...)` and `SeiseiClient.generateStructured`
  to build a schema-backed request with a `fromJson`.
  ([#23](https://github.com/devaryakjha/seisei/issues/23))
- Tool calling ([#25](https://github.com/devaryakjha/seisei/issues/25)):
  `GenerationResponse.toolCalls` and `GenerationChunk.toolCalls`,
  `GenerationResponse.toolCalls(...)` and `hasValue` for replies that only
  call tools, `ToolResult`, and `SeiseiClient.runTools`, which runs the
  loop with handlers, an approval callback and a step limit. A rejected
  call throws `ToolRejectedException` (`SeiseiErrorCode.toolRejected`), and
  the step limit throws `SeiseiErrorCode.toolStepLimitExceeded`.
- **Breaking:** `SeiseiRouter` implements `SeiseiProvider`, with an `id`,
  an `availability()` that merges its providers, and `stream`, which falls
  back only before the first chunk and applies the privacy policy.
  ([#26](https://github.com/devaryakjha/seisei/issues/26))
- `ToolCall`, `ToolDefinition` and `ToolResult` are `@immutable`, and
  `ToolCall` and `ToolResult` compare by value.
- Typed failures ([#27](https://github.com/devaryakjha/seisei/issues/27)): new error codes `unauthorized`,
  `rateLimited` (thrown as `RateLimitedException` with an optional
  `retryAfter`), `timeout`, `refused`, `truncated` and `cancelled`.
  `SeiseiRouter` does not fall back after `cancelled` or `refused`.
- Timeouts and cancellation ([#28](https://github.com/devaryakjha/seisei/issues/28)): `GenerationRequest.timeout`
  and `GenerationRequest.cancellation` take a `CancellationToken`.
  `GenerationAbort` is the helper providers use to honour both.
- `GenerationResponse.finishReason` and `GenerationChunk.finishReason`
  (`FinishReason`), and `usage` (`GenerationUsage`) where the provider
  reports it.
- `diffStructuredValues` compares maps by value regardless of key order,
  turns list appends and truncations into `add` and `remove` patches, and
  replaces a list whole only when items change in place and the length
  changes too. ([#30](https://github.com/devaryakjha/seisei/issues/30))

## 0.2.0-dev.0

- Merge `seisei_schema` and `seisei_router` into this package. `ObjectSchema`,
  `ObjectField`, `SeiseiRouter`, and the rest of their public API are exported
  from `package:seisei/seisei.dart` with unchanged names.
- Annotate `ModelCapability` and `StructuredPatch` with `@immutable`.
- Move to the shared Seisei package version.
- **Breaking:** `SeiseiRouter` enforces `PrivacyPolicy.onDevicePreferred`.
  Providers without `ModelCapability.onDeviceInference` are skipped for
  on-device-preferred requests unless the router is created with
  `allowCloudFallback: true`, which forwards the request as `cloudAllowed`.
- Add `SeiseiRouter.onDecision` and `RoutingDecision.code` so routing,
  including providers that fail while generating, is explainable.
- Add `GenerationRequest.copyWith` and an optional message on
  `PrivacyPolicyRejectedException`.
- Add `GenerateSchema`, `SchemaField`, and `SchemaVariant` annotations for
  `seisei_generator`.
- Add optional `description` to `ObjectField` and `ObjectSchema`.

## 0.1.0-dev.2

- Add provider-neutral `StructuredPatch` values and `diffStructuredValues` for
  path-level structured stream updates.

## 0.1.0-dev.1

- Add `GenerationChunk.partialValue` for typed partial stream snapshots.

## 0.1.0-dev.0

- Add initial provider-neutral generation contracts.
