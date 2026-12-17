import 'dart:convert';

import 'package:meta/meta.dart';

/// Who is signed in, from the verified ID token.
@immutable
final class ChatGptProfile {
  /// Creates a profile.
  const ChatGptProfile({required this.subject, this.email, this.name});

  /// OpenAI's stable id for the person in this app.
  final String subject;

  /// Their email, if they shared it.
  final String? email;

  /// Their name, if they shared it.
  final String? name;

  @override
  bool operator ==(Object other) =>
      other is ChatGptProfile &&
      other.subject == subject &&
      other.email == email &&
      other.name == name;

  @override
  int get hashCode => Object.hash(subject, email, name);

  @override
  String toString() => 'ChatGptProfile(${email ?? subject})';
}

/// The tokens of one sign-in, saved in a store between runs.
@immutable
final class ChatGptCredentials {
  /// Creates credentials.
  const ChatGptCredentials({
    required this.clientId,
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.scopes,
    required this.profile,
  });

  /// Decodes [toJson]'s output.
  factory ChatGptCredentials.fromJson(Map<String, Object?> json) {
    return ChatGptCredentials(
      clientId: json['client_id']! as String,
      accessToken: json['access_token']! as String,
      refreshToken: json['refresh_token']! as String,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(
        json['expires_at']! as int,
        isUtc: true,
      ),
      scopes: {...(json['scopes']! as List<Object?>).cast<String>()},
      profile: ChatGptProfile(
        subject: json['sub']! as String,
        email: json['email'] as String?,
        name: json['name'] as String?,
      ),
    );
  }

  /// Decodes [encode]'s output, or returns `null` when [source] is not
  /// valid credentials.
  static ChatGptCredentials? tryDecode(String? source) {
    if (source == null) return null;
    try {
      return ChatGptCredentials.fromJson(
        (jsonDecode(source) as Map<Object?, Object?>).cast<String, Object?>(),
      );
    } on Object {
      return null;
    }
  }

  /// The client id OpenAI issued to this app for this person.
  final String clientId;

  /// The bearer token for the Responses API.
  final String accessToken;

  /// The token that gets a new [accessToken]. It changes on every refresh.
  final String refreshToken;

  /// When [accessToken] stops working.
  final DateTime expiresAt;

  /// The scopes the person granted.
  final Set<String> scopes;

  /// Who signed in.
  final ChatGptProfile profile;

  /// Whether the person let this app use their ChatGPT plan.
  bool get canUsePlan => scopes.contains('chatgpt.tokens.use.direct');

  /// A copy with new tokens.
  ChatGptCredentials refreshed({
    required String accessToken,
    required String refreshToken,
    required DateTime expiresAt,
    Set<String>? scopes,
  }) {
    return ChatGptCredentials(
      clientId: clientId,
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: expiresAt,
      scopes: scopes ?? this.scopes,
      profile: profile,
    );
  }

  /// The JSON form saved in a store.
  Map<String, Object?> toJson() => {
    'client_id': clientId,
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'expires_at': expiresAt.millisecondsSinceEpoch,
    'scopes': [...scopes],
    'sub': profile.subject,
    'email': ?profile.email,
    'name': ?profile.name,
  };

  /// [toJson] as a string.
  String encode() => jsonEncode(toJson());
}
