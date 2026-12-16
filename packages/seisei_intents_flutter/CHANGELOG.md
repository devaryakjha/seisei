## 0.3.0-dev.0

- Initial release. `SeiseiFlutterIntentsRuntime`, the iOS and macOS plugin
  and `SeiseiFlutterIntentsEngineHost` move here from `seisei_intents`, which
  is now pure Dart. Class names and the method channel name are unchanged.
  Native hosts import the Swift module `seisei_intents_flutter` instead of
  `seisei_intents`.
