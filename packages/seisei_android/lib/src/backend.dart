/// Backend abstraction for Gemini Nano on Android.
///
/// `seisei_android_flutter` implements it over platform channels with the
/// ML Kit GenAI Prompt API. Tests use a fake.
abstract interface class GeminiNanoBackend {
  /// Returns the model status for [config].
  Future<GeminiNanoStatus> status(GeminiNanoConfig config);

  /// Downloads the model for [config] and reports progress. The stream fails
  /// with a [GeminiNanoException] when the download fails.
  Stream<GeminiNanoDownloadEvent> download(GeminiNanoConfig config);

  /// Loads the model for [config] into memory ahead of the first request.
  Future<void> warmup(GeminiNanoConfig config);

  /// Generates the whole reply text for [request].
  Future<String> generate(GeminiNanoRequest request);

  /// Streams the reply text for [request] as deltas. Cancelling the
  /// subscription stops the native inference.
  Stream<String> stream(GeminiNanoRequest request);
}

/// Model status as ML Kit reports it, plus the states the bridge detects
/// before asking ML Kit.
enum GeminiNanoStatus {
  /// The model is on the device and ready.
  available,

  /// The device supports the model, but it is not downloaded yet.
  downloadable,

  /// The model is downloading.
  downloading,

  /// The device does not support Gemini Nano.
  unavailable,

  /// Not Android, or an Android version below API 26.
  unsupportedOs,

  /// AICore could not be reached or is still fetching its configuration.
  notReady,
}

/// Which Gemini Nano build ML Kit should use.
enum GeminiNanoPreference {
  /// The most capable model (`ModelPreference.FULL`).
  full,

  /// The faster, smaller model (`ModelPreference.FAST`).
  fast,
}

/// Which model release ML Kit should use.
enum GeminiNanoReleaseStage {
  /// The stable model (`ModelReleaseStage.STABLE`).
  stable,

  /// The preview model (`ModelReleaseStage.PREVIEW`), on devices enrolled
  /// in the AICore beta.
  preview,
}

/// Model selection and default sampling for a [GeminiNanoBackend].
final class GeminiNanoConfig {
  /// Creates a configuration.
  const GeminiNanoConfig({
    this.preference = GeminiNanoPreference.full,
    this.releaseStage = GeminiNanoReleaseStage.stable,
    this.topK,
  });

  /// Model build preference.
  final GeminiNanoPreference preference;

  /// Model release stage.
  final GeminiNanoReleaseStage releaseStage;

  /// Top-K sampling for every request, or null for the model default.
  final int? topK;
}

/// One request to the backend.
final class GeminiNanoRequest {
  /// Creates a backend request.
  const GeminiNanoRequest({
    required this.prompt,
    this.config = const GeminiNanoConfig(),
    this.temperature,
    this.seed,
    this.maxOutputTokens,
    this.abortTrigger,
  });

  /// Full prompt text, including any instructions and schema preamble.
  final String prompt;

  /// Model selection and default sampling.
  final GeminiNanoConfig config;

  /// Sampling temperature.
  final double? temperature;

  /// Seed for reproducible sampling.
  final int? seed;

  /// Most tokens the model may generate.
  final int? maxOutputTokens;

  /// Completes when the caller gives up on the request. Backends should
  /// stop native work when it completes.
  final Future<void>? abortTrigger;
}

/// Kind of a [GeminiNanoDownloadEvent].
enum GeminiNanoDownloadPhase {
  /// The download started.
  started,

  /// More bytes arrived.
  progress,

  /// The model is downloaded and ready.
  completed,
}

/// Progress of a model download.
final class GeminiNanoDownloadEvent {
  /// Creates a download event.
  const GeminiNanoDownloadEvent(this.phase, {this.bytesDownloaded = 0});

  /// What happened.
  final GeminiNanoDownloadPhase phase;

  /// Bytes downloaded so far, for [GeminiNanoDownloadPhase.progress].
  final int bytesDownloaded;
}

/// A failure reported by the native backend.
final class GeminiNanoException implements Exception {
  /// Creates a backend exception.
  const GeminiNanoException(this.code, [this.message]);

  /// The ML Kit `GenAiException.ErrorCode` name, such as `BUSY` or
  /// `BACKGROUND_USE_BLOCKED`, or a bridge code such as `CANCELLED`.
  final String code;

  /// Native message, if any.
  final String? message;

  @override
  String toString() => 'GeminiNanoException($code, $message)';
}
