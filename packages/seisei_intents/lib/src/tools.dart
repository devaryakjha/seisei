import 'package:seisei/seisei.dart';
import 'package:seisei_intents/src/action.dart';
import 'package:seisei_intents/src/bridge.dart';

/// Connects an [AppActionBridge] to Seisei runs.
extension AppActionBridgeTools on AppActionBridge {
  /// Tools for the actions a model may call: those exposed as
  /// [AppActionExposure.toolOnly] or [AppActionExposure.toolAndPlatform].
  ///
  /// Each tool carries its action's [AppActionDefinition.effect], invokes
  /// the action and returns its [AppActionResult.value].
  Future<List<Tool<Map<String, Object?>, Object?>>> tools() async {
    return [
      for (final action in await actions())
        if (action.exposure != AppActionExposure.platformOnly)
          Tool.json(
            name: action.id,
            description: action.description,
            parameters: action.parameters,
            effect: action.effect,
            handler: (arguments) async {
              final result = await invoke(
                AppActionInvocation(id: action.id, arguments: arguments),
              );
              return result.value;
            },
          ),
    ];
  }
}
