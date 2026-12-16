## 0.3.0-dev.0

- Initial release. The Flutter plugin, its Swift sources and
  `MethodChannelAppleFoundationModelsBackend` move here from `seisei_apple`,
  which is now pure Dart. The method and event channel names are unchanged.
  Native failures now arrive as `AppleFoundationModelsBackendException`
  instead of `PlatformException`, and an unknown stream event type fails the
  stream with a `DecodeException`.
