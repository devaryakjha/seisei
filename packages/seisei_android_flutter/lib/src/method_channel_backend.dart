import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:seisei_android/seisei_android.dart';

/// [GeminiNanoBackend] that talks to the Android plugin over platform
/// channels.
///
/// Generation streams share one event channel and carry a request id, so
/// several can run at once and cancelling one stops only its native job.
/// On any platform other than Android, [status] reports
/// [GeminiNanoStatus.unsupportedOs].
final class MethodChannelGeminiNanoBackend implements GeminiNanoBackend {
  /// Creates a platform-channel backend.
  MethodChannelGeminiNanoBackend({
    MethodChannel? channel,
    EventChannel? streamChannel,
    EventChannel? downloadChannel,
  }) : _channel = channel ?? defaultChannel,
       _streamChannel = streamChannel ?? defaultStreamChannel,
       _downloadChannel = downloadChannel ?? defaultDownloadChannel;

  /// Method channel of the Android plugin.
  static const defaultChannel = MethodChannel('dev.jha.seisei/seisei_android');

  /// Event channel the plugin sends generation stream events on.
  static const defaultStreamChannel = EventChannel(
    'dev.jha.seisei/seisei_android/stream',
  );

  /// Event channel the plugin sends download progress on.
  static const defaultDownloadChannel = EventChannel(
    'dev.jha.seisei/seisei_android/download',
  );

  final MethodChannel _channel;
  final EventChannel _streamChannel;
  final EventChannel _downloadChannel;
  int _nextRequestId = 0;

  /// Open streams by request id.
  final _streams = <int, StreamController<String>>{};

  /// The shared stream subscription, open while any stream is.
  // ignore: cancel_subscriptions, cancelled in _stopEventsIfIdle.
  StreamSubscription<Object?>? _events;

  @override
  Future<GeminiNanoStatus> status(GeminiNanoConfig config) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return GeminiNanoStatus.unsupportedOs;
    }
    final String? name;
    try {
      name = await _channel.invokeMethod<String>('status', _config(config));
    } on MissingPluginException {
      return GeminiNanoStatus.unsupportedOs;
    } on PlatformException catch (error) {
      throw _exception(error);
    }
    return GeminiNanoStatus.values.asNameMap()[name] ??
        GeminiNanoStatus.notReady;
  }

  @override
  Stream<GeminiNanoDownloadEvent> download(GeminiNanoConfig config) {
    return _downloadChannel
        .receiveBroadcastStream(_config(config))
        .transform(
          StreamTransformer<Object?, Object?>.fromHandlers(
            handleError: (error, stackTrace, sink) => sink.addError(
              error is PlatformException ? _exception(error) : error,
              stackTrace,
            ),
          ),
        )
        .map((event) {
          final map = event! as Map<Object?, Object?>;
          return GeminiNanoDownloadEvent(
            GeminiNanoDownloadPhase.values.byName(map['type']! as String),
            bytesDownloaded: (map['bytes'] as num?)?.toInt() ?? 0,
          );
        });
  }

  @override
  Future<void> warmup(GeminiNanoConfig config) =>
      _invoke<void>('warmup', _config(config));

  @override
  Future<String> generate(GeminiNanoRequest request) async {
    final requestId = _nextRequestId++;
    var finished = false;
    unawaited(
      request.abortTrigger?.then((_) async {
        if (!finished) await _cancelNative(requestId);
      }),
    );
    try {
      final text = await _invoke<String>(
        'generate',
        _arguments(request, requestId),
      );
      return text ?? '';
    } finally {
      finished = true;
    }
  }

  @override
  Stream<String> stream(GeminiNanoRequest request) {
    final requestId = _nextRequestId++;
    late final StreamController<String> controller;
    controller = StreamController<String>(
      onListen: () {
        _streams[requestId] = controller;
        // Listen before starting so no early event is missed.
        _events ??= _streamChannel.receiveBroadcastStream().listen(
          _onEvent,
          onError: _onChannelError,
        );
        unawaited(_start(request, requestId));
      },
      onCancel: () async {
        if (_streams.remove(requestId) != null) {
          _stopEventsIfIdle();
          await _cancelNative(requestId);
        }
      },
    );
    return controller.stream;
  }

  Future<void> _start(GeminiNanoRequest request, int requestId) async {
    try {
      await _invoke<void>('startStream', _arguments(request, requestId));
    } on Object catch (error, stackTrace) {
      _finish(requestId, error: error, stackTrace: stackTrace);
    }
  }

  Future<T?> _invoke<T>(String method, Map<String, Object?> arguments) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (error) {
      throw _exception(error);
    }
  }

  Map<String, Object?> _config(GeminiNanoConfig config) {
    return {
      'preference': config.preference.name,
      'releaseStage': config.releaseStage.name,
    };
  }

  Map<String, Object?> _arguments(GeminiNanoRequest request, int requestId) {
    return {
      ..._config(request.config),
      'requestId': requestId,
      'prompt': request.prompt,
      'topK': ?request.config.topK,
      'temperature': ?request.temperature,
      'seed': ?request.seed,
      'maxOutputTokens': ?request.maxOutputTokens,
    };
  }

  Future<void> _cancelNative(int requestId) async {
    try {
      await _channel.invokeMethod<void>('cancel', {'requestId': requestId});
    } on Object {
      // Cancelling is best effort.
    }
  }

  void _onEvent(Object? event) {
    if (event is! Map) return;
    final requestId = (event['requestId'] as num?)?.toInt();
    final controller = _streams[requestId];
    if (requestId == null || controller == null) return;
    switch (event['type']) {
      case 'chunk':
        controller.add('${event['text'] ?? ''}');
      case 'done':
        _finish(requestId);
      case 'error':
        _finish(
          requestId,
          error: GeminiNanoException(
            '${event['code'] ?? 'UNKNOWN'}',
            event['message'] as String?,
          ),
        );
    }
  }

  /// The event channel itself failed, so every open stream ends with it.
  void _onChannelError(Object error, StackTrace stackTrace) {
    for (final requestId in _streams.keys.toList()) {
      _finish(requestId, error: error, stackTrace: stackTrace);
    }
  }

  void _finish(int requestId, {Object? error, StackTrace? stackTrace}) {
    final controller = _streams.remove(requestId);
    if (controller == null) return;
    if (error != null) controller.addError(error, stackTrace);
    unawaited(controller.close());
    _stopEventsIfIdle();
  }

  void _stopEventsIfIdle() {
    if (_streams.isNotEmpty) return;
    final events = _events;
    _events = null;
    unawaited(events?.cancel());
  }

  GeminiNanoException _exception(PlatformException error) =>
      GeminiNanoException(error.code, error.message);
}
