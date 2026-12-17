/// Where a [ChatGptStore] keeps the sign-in between runs.
///
/// Apps back it with the platform's secure storage (Keychain, Android
/// Keystore): the values include a refresh token.
abstract interface class ChatGptStore {
  /// The value saved under [key], or `null`.
  Future<String?> read(String key);

  /// Saves [value] under [key].
  Future<void> write(String key, String value);

  /// Removes [key].
  Future<void> delete(String key);
}

/// A [ChatGptStore] that forgets everything when the process ends. For
/// tests and command-line tools.
final class MemoryChatGptStore implements ChatGptStore {
  /// Creates an empty store.
  MemoryChatGptStore();

  /// The saved values.
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}
