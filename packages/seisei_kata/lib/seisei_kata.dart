/// kata agent sessions as Seisei tools.
///
/// Give a model what an app grants it with `AgentSession.tools()`: one
/// tool reads the session, the other applies an intent through a grant.
/// The session decides what the model may see and change; Seisei's
/// approval policy decides whether a change runs.
library;

export 'src/session_tools.dart';
