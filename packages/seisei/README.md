# seisei

Provider-neutral typed generation contracts, structured output schemas, and
provider routing for Dart and Flutter apps.

This package defines the core Seisei API: requests, responses, streamed chunks, provider availability, capabilities, privacy policy, tool descriptors, and structured error types.

## Getting started

Add `seisei` and a provider. This one runs against
[Ollama](https://ollama.com) on your machine, so no API key is needed
(`ollama pull llama3.2` first):

```sh
dart pub add seisei:^0.3.0-dev.0 seisei_openai:^0.3.0-dev.0
```

<!-- readme-snippet: check -->
```dart
import 'package:seisei/seisei.dart';
import 'package:seisei_openai/seisei_openai.dart';

final class City {
  const City(this.name, this.country);

  factory City.fromJson(Map<String, Object?> json) =>
      City(json['name']! as String, json['country']! as String);

  static const schema = ObjectSchema(
    name: 'City',
    fields: {'name': ObjectField.string(), 'country': ObjectField.string()},
  );

  final String name;
  final String country;
}

Future<void> main() async {
  final client = SeiseiClient(
    provider: OpenAiCompatibleProvider(
      model: 'llama3.2',
      baseUrl: Uri.parse('http://localhost:11434/v1'),
      runsOnDevice: true,
    ),
  );

  final response = await client.generate(
    GenerationRequest<City>.structured(
      prompt: 'Name the largest city in Japan.',
      schema: City.schema,
      fromJson: City.fromJson,
    ),
  );
  print('${response.value.name}, ${response.value.country}');
}
```

The reply is checked against `City.schema` before `fromJson` runs, so a
malformed answer fails with a `DecodeException` instead of reaching your
code. Swap the provider for OpenAI, Apple Foundation Models or a
`SeiseiRouter` without touching the request. `seisei_generator` can write
the schema and `fromJson` for you.


## Requests

A `GenerationRequest` is provider-neutral: the same request runs on the
OpenAI-compatible and Apple providers, and a `SeiseiRouter` can move it between
them.

```dart
final client = SeiseiClient(provider: router);

final response = await client.generate(
  GenerationRequest<Draft>.structured(
    prompt: 'Draft a post about Tagflow.',
    instructions: 'Keep the title under six words.',
    schema: Draft.schema,
    fromJson: Draft.fromJson,
    options: const GenerationOptions(temperature: 0.2),
  ),
);
```

Use `GenerationRequest.conversation(messages: [...])` for several turns.
`requiredCapabilities` lists what a provider needs to serve the request; a
provider that cannot honour part of it fails with `unsupportedCapability`
instead of ignoring it.

## Runs and tools

A run is one model task with tools, from the first request to the final
answer. It is an object you can watch, steer and save: it emits a stream of
JSON-serializable events, waits for your decision before tools with effects
you ask about, and can be cancelled.

Tools are typed. Each declares an `Effect` (`read`, `write` or `external`),
and an `ApprovalPolicy` decides on effects. The default runs `read` tools and
asks before anything that writes or leaves the device.

```dart
final weather = Tool<String, String>(
  name: 'weather',
  description: 'Current weather in a city.',
  input: const ObjectSchema(name: 'City', requiredStringFields: {'city'}),
  decode: (json) => json['city']! as String,
  effect: Effect.read,
  handler: weatherFor,
);

final run = client.run(
  GenerationRequest<String>(
    prompt: 'What is the weather in Pune?',
    decode: (raw) => raw! as String,
  ),
  tools: [weather],
  maxSteps: 4,
);

await for (final event in run.events) {
  switch (event) {
    case TextDelta(:final text):
      stdout.write(text);
    case ApprovalNeeded(:final call):
      run.decide(call.id, const Decision.approve());
    default:
  }
}
final answer = await run.result;
```

Invalid arguments, a failing handler and a denied call all go back to the
model as error results, so it can recover. `run.log` is the whole run as a
`seisei.run_log` JSON envelope; `replayRun` in `seisei_test` replays a saved
log with no model and no network.

## Routing

`SeiseiRouter` is a `SeiseiProvider`, so it can be passed to `SeiseiClient`.
It tries providers in order, applies the request's `PrivacyPolicy`, and for
`stream` falls back only until the first chunk is emitted.

## Errors, timeouts and cancellation

Providers fail with a `SeiseiException` whose `code` says what went wrong:
`unauthorized`, `rateLimited` (a `RateLimitedException` with an optional
`retryAfter`), `timeout`, `refused`, `truncated`, `decodeFailed`,
`cancelled`, `providerUnavailable` and so on. The router falls back on most
codes but stops on `cancelled` and `refused`.

```dart
final token = CancellationToken();
final request = GenerationRequest<String>(
  prompt: 'Summarise this note.',
  decode: (raw) => raw! as String,
  timeout: const Duration(seconds: 20),
  cancellation: token,
);
// Later, for example when the user leaves the screen:
token.cancel();
```

Responses and final chunks carry a `finishReason` and, where the provider
reports it, token `usage`. Provider authors can use `GenerationAbort` to
honour `timeout` and `cancellation`, and `testProviderErrorConformance` from
`seisei_test` to check it.

## Streaming

Streamed chunks distinguish complete output from structured snapshots:

- `GenerationChunk.value` is the terminal decoded value.
- `GenerationChunk.partialValue` is an optional decoded partial snapshot.
- `GenerationChunk.structuredPatches` carries path-level structured updates.
- `GenerationChunk.delta` is for incremental text.

Use `diffStructuredValues(previous, next)` when a provider receives structured
snapshots and needs stable add, replace, and remove patches for changed paths.

## Structured output schemas

`ObjectSchema` validates JSON-compatible model output before application code
decodes it into typed Dart values. It provides object-schema validation with
strings, integers, numbers, booleans, arrays, optional fields, nested objects,
string enums, field-level unions with explicit null variants, discriminated
object unions, numeric ranges, string patterns, and array size constraints.

```dart
const schema = ObjectSchema(
  name: 'Draft',
  fields: {
    'author': ObjectField.object(
      schema: ObjectSchema(
        name: 'Author',
        fields: {
          'name': ObjectField.string(pattern: r'^[A-Z][a-z]+$'),
        },
      ),
    ),
    'contact': ObjectField.union(
      isRequired: false,
      variants: [
        ObjectField.string(),
        ObjectField.nullValue(),
        ObjectField.object(
          schema: ObjectSchema(
            name: 'Address',
            fields: {
              'city': ObjectField.string(),
            },
          ),
        ),
      ],
    ),
    'message': ObjectField.discriminatedUnion(
      discriminatorKey: 'kind',
      variants: {
        'note': ObjectSchema(
          name: 'NoteMessage',
          fields: {'text': ObjectField.string()},
        ),
      },
    ),
    'status': ObjectField.string(enumValues: ['draft', 'published']),
    'title': ObjectField.string(),
    'count': ObjectField.integer(minimum: 0, maximum: 10),
    'published': ObjectField.boolean(),
    'tags': ObjectField.string(
      isArray: true,
      isRequired: false,
      minItems: 1,
      maxItems: 3,
    ),
  },
);

final title = schema.decode(rawJson, (object) {
  return object['title']! as String;
});
```

To derive the schema and decoder from an annotated class instead, use
`@GenerateSchema()` with the `seisei_generator` package:

```dart
@GenerateSchema()
class Draft {
  const Draft({required this.title, this.tags});

  factory Draft.fromJson(Map<String, Object?> json) => _$DraftFromJson(json);

  static const ObjectSchema schema = _$DraftSchema;

  /// Headline shown above the article.
  final String title;

  @SchemaField(maxItems: 3)
  final List<String>? tags;
}

final draft = Draft.schema.decode(rawJson, Draft.fromJson);
```

`ObjectField.description` and `ObjectSchema.description` carry guidance for
the model. Validation ignores them.

## Provider routing

`SeiseiRouter` tries registered `SeiseiProvider` implementations in order. It
skips providers that are unavailable, lack a required capability, or are
rejected by the request's privacy policy, and falls back to the next provider
when one throws a `SeiseiException`.

A provider counts as on-device when its availability lists
`ModelCapability.onDeviceInference`; any other provider counts as cloud. The
router enforces the request's `PrivacyPolicy` before calling a provider:

| Policy | On-device provider | Cloud provider |
| --- | --- | --- |
| `onDeviceOnly` | used | never |
| `onDevicePreferred` (default) | used | only with `allowCloudFallback: true` |
| `cloudAllowed` | used | used |

Cloud fallback is off by default, so an on-device-preferred request never
leaves the device unless the app opts in. When it does, the router forwards
the request to the cloud provider as `cloudAllowed`.

The common route is Apple Foundation Models when available, otherwise an
OpenAI-compatible endpoint:

```dart
final router = SeiseiRouter(
  [
    // package:seisei_apple and package:seisei_apple_flutter
    AppleFoundationModelsProvider(
      backend: MethodChannelAppleFoundationModelsBackend(),
    ),
    // package:seisei_openai
    OpenAiCompatibleProvider(model: 'gpt-4.1-mini', apiKey: apiKey),
  ],
  allowCloudFallback: true,
  onDecision: (decision) => log('$decision'),
);
```

`onDecision` receives every decision `generate` makes, including providers
that were selected and then failed. `SeiseiRouter.explain` reports the same
availability, capability, and privacy checks without generating. Each
`RoutingDecision` carries the provider id, whether it was accepted, a reason,
and the `SeiseiErrorCode` of a rejection.

## Scope

This package does not include Apple Foundation Models bindings, cloud
providers, test fakes, or UI rendering. Those live in `seisei_apple`,
`seisei_test`, and `seisei_flutter`.

