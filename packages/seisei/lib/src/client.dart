import 'package:seisei/src/capability.dart';
import 'package:seisei/src/error.dart';
import 'package:seisei/src/message.dart';
import 'package:seisei/src/provider.dart';
import 'package:seisei/src/request.dart';
import 'package:seisei/src/response.dart';
import 'package:seisei/src/run.dart';
import 'package:seisei/src/schema.dart';
import 'package:seisei/src/tool.dart';

/// Provider-backed entrypoint for typed Seisei generation.
final class SeiseiClient {
  /// Creates a client that delegates to [provider].
  const SeiseiClient({required this.provider});

  /// Provider used for generation.
  ///
  /// This may be a concrete provider, a `SeiseiRouter`, or a test double.
  final SeiseiProvider provider;

  /// Generates a typed response through the configured provider.
  Future<GenerationResponse<T>> generate<T>(GenerationRequest<T> request) {
    return provider.generate(request);
  }

  /// Streams typed chunks through the configured provider.
  Stream<GenerationChunk<T>> stream<T>(GenerationRequest<T> request) {
    return provider.stream(request);
  }

  /// Generates a value that matches [schema], decoded with [fromJson].
  ///
  /// A shortcut for [generate] with [GenerationRequest.structured].
  Future<GenerationResponse<T>> generateStructured<T>({
    required String prompt,
    required ObjectSchema schema,
    required T Function(Map<String, Object?> json) fromJson,
    String? instructions,
    GenerationOptions options = const GenerationOptions(),
    PrivacyPolicy privacyPolicy = PrivacyPolicy.onDevicePreferred,
  }) {
    return generate(
      GenerationRequest<T>.structured(
        prompt: prompt,
        schema: schema,
        fromJson: fromJson,
        instructions: instructions,
        options: options,
        privacyPolicy: privacyPolicy,
      ),
    );
  }

  /// Starts a [Run]: generates, runs the [tools] the model calls, and sends
  /// their results back until the model answers without calling a tool.
  ///
  /// Calls to tools whose effect [approve] asks about wait for
  /// [Run.decide]. A run still calling tools after [maxSteps] generations
  /// fails with [SeiseiErrorCode.toolStepLimitExceeded].
  Run<T> run<T>(
    GenerationRequest<T> request, {
    List<Tool<Object?, Object?>> tools = const [],
    ApprovalPolicy approve = ApprovalPolicy.standard,
    int maxSteps = 8,
  }) {
    return Run<T>(
      provider: provider,
      request: request,
      tools: tools,
      approve: approve,
      maxSteps: maxSteps,
    );
  }
}
