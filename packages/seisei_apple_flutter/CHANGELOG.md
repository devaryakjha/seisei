## Unreleased

- An unknown native stream event type fails the stream with kiso's
  `DecodeException` (at `/type`).
- **Breaking:** the Dart SDK lower bound is now `3.11.0` and the Flutter
  lower bound `3.41.0`, the first Flutter release with Dart 3.11, the floor
  of the shared `kiso` package.

## 0.3.0-dev.0

- Initial release. The Flutter plugin, its Swift sources and
  `MethodChannelAppleFoundationModelsBackend` move here from `seisei_apple`,
  which is now pure Dart. The method and event channel names are unchanged.
  Native failures now arrive as `AppleFoundationModelsBackendException`
  instead of `PlatformException`, and an unknown stream event type fails the
  stream with a `DecodeException`.
