# seisei_intents_flutter

Flutter runtime bridge and iOS/macOS plugin for
[`seisei_intents`](../seisei_intents/README.md) app actions. It connects
generated Swift App Intents to Dart handlers in a running Flutter engine.

`seisei_intents` holds the pure-Dart contracts, tool mapping and the
`generate_apple_intents` code generator; this package holds everything that
needs Flutter.

```sh
flutter pub add seisei_intents:^0.3.0-dev.0 \
  seisei_intents_flutter:^0.3.0-dev.0
```

## Runtime bridge

`SeiseiFlutterIntentsRuntime` supplies the Flutter method-channel surface used
when a running Flutter engine should handle native App Intents calls.
Generated Swift App Intent source still lives in host-owned native targets.

```dart
import 'package:seisei_intents/seisei_intents.dart';
import 'package:seisei_intents_flutter/seisei_intents_flutter.dart';

final runtime = SeiseiFlutterIntentsRuntime(
  actions: const [
    AppActionDefinition(
      id: 'open_note',
      title: 'Open Note',
      description: 'Open a note in the host app.',
    ),
  ],
  handlers: {
    'open_note': (invocation) async {
      return AppActionResult(value: {'opened': invocation.arguments['note']});
    },
  },
  entityQueryHandlers: {
    'note': (query) async {
      return const [
        AppEntityResolution(id: 'note-1', title: 'Roadmap'),
      ];
    },
  },
);

await runtime.attach();
```

The default runtime capabilities are `toolCalling` and
`systemIntentDiscovery`. Add `AppActionCapability.backgroundExecution` only
when the host has explicitly provided the app or extension lifecycle needed for
background App Intents execution.

Native Apple code should invoke the channel
`dev.jha.seisei/seisei_flutter_intents` (the name is unchanged from the old
package so native callers keep working) with:

- `capabilities`
- `listActions`
- `invokeAction`
- `resolveEntityQuery`

On iOS and macOS, native hosts that include Flutter can use
`SeiseiFlutterIntentsEngineHost` to start and retain a headless Flutter engine
before forwarding App Intents calls. On iOS, the helper uses the public
`FlutterEngine` headless execution APIs; on macOS, it uses the matching
FlutterMacOS APIs.

```swift
import FlutterPluginRegistrant
import SeiseiAppleIntents
import seisei_intents_flutter

let host = SeiseiFlutterIntentsEngineHost(
  pluginRegistrant: { registry in
    RegisterGeneratedPlugins(registry: registry)
  }
)

SeiseiFlutterIntentsDependencies.configure { method, arguments in
  try await host.invokeMethod(method, arguments: arguments)
}
```

Use a custom `entrypoint` only when the Dart function is annotated with
`@pragma('vm:entry-point')`. iOS hosts can also pass `libraryURI`,
`initialRoute`, and `dartEntrypointArguments` when their app architecture needs
them. Host apps and extensions are still responsible for including the Flutter
assets, generated plugin registrant, entitlements, and background execution
policy required by their target.

This package does not dynamically register App Intents and does not guarantee
that a Flutter engine is available from every App Intents execution context.
Host apps still own their Swift `AppIntent` source and foreground/background
execution policy.

For a local smoke of the iOS helper in Swift application-extension mode against
Flutter's extension-safe engine artifact, run:

```sh
PATH=/Users/arya/fvm/cache.git/bin:$PATH tool/ios_app_intents_extension_smoke.zsh
```

That smoke typechecks an `AppIntentsExtension` source shape, then builds a
temporary iOS host app with an embedded App Intents extension that compiles the
real helper source, links Flutter's extension-safe iOS engine, validates the
embedded extension binary, and verifies `Metadata.appintents`. It does not
launch Apple's App Intents extension process or prove runtime Flutter engine
startup.
