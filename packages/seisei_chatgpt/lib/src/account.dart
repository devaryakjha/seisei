import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:seisei/seisei.dart';
import 'package:seisei_chatgpt/src/credentials.dart';
import 'package:seisei_chatgpt/src/store.dart';
import 'package:seisei_openai/seisei_openai.dart';

/// Why signing in with ChatGPT failed.
enum ChatGptAuthErrorCode {
  /// The person declined on OpenAI's page.
  denied,

  /// OpenAI refused the request; [ChatGptAuthException.message] has its
  /// reason.
  rejected,

  /// The person signed in but did not let the app use their ChatGPT plan.
  planNotGranted,

  /// The sign-in expired or was revoked: sign in again.
  signedOut,

  /// The browser never came back before the time limit, or the app
  /// cancelled.
  cancelled,

  /// OpenAI's answer was not what the protocol expects.
  invalidResponse,

  /// OpenAI could not be reached.
  network,
}

/// Signing in with ChatGPT failed.
final class ChatGptAuthException implements Exception {
  /// Creates an exception.
  const ChatGptAuthException(this.code, this.message, {this.source});

  /// What went wrong.
  final ChatGptAuthErrorCode code;

  /// A description for logs.
  final String message;

  /// The underlying error or response, if any.
  final Object? source;

  @override
  String toString() => 'ChatGptAuthException(${code.name}): $message';
}

/// A model the signed-in person's plan offers.
final class ChatGptModel {
  /// Creates a model entry.
  const ChatGptModel({required this.slug, required this.displayName});

  /// The id sent as `model`.
  final String slug;

  /// The name to show the person.
  final String displayName;

  @override
  String toString() => 'ChatGptModel($slug)';
}

/// OpenAI's sign-in and API addresses. Tests point them at a fake server.
final class ChatGptEndpoints {
  /// Creates endpoints; the defaults are OpenAI's.
  ChatGptEndpoints({
    Uri? issuer,
    Uri? authorize,
    Uri? token,
    Uri? discovery,
    Uri? api,
  }) : issuer = issuer ?? Uri.parse('https://auth.openai.com'),
       authorize =
           authorize ??
           Uri.parse('https://auth.openai.com/api/accounts/authorize'),
       token =
           token ??
           Uri.parse('https://auth.openai.com/api/accounts/oauth/token'),
       discovery =
           discovery ??
           Uri.parse(
             'https://auth.openai.com/.well-known/openid-configuration',
           ),
       api = api ?? Uri.parse('https://api.openai.com/v1');

  /// The `iss` the ID token must carry.
  final Uri issuer;

  /// The authorization endpoint.
  final Uri authorize;

  /// The token endpoint.
  final Uri token;

  /// The OpenID configuration, read for the revocation endpoint.
  final Uri discovery;

  /// The API the plan's tokens are for; also the OAuth `resource`.
  final Uri api;
}

/// A person's ChatGPT account, signed in through Sign in with ChatGPT so
/// that their plan, not an API key, pays for the app's requests.
///
/// This follows OpenAI's flow for open-source and locally run apps: the app
/// registers itself during the first sign-in (`dynamic_agent_client`), the
/// browser returns to a loopback address on this device, and the plan is
/// reached only through the public Responses API with `store: false`.
/// Each person can cap the app's share of their plan in ChatGPT's settings,
/// under Usage. Paid or hosted apps need OpenAI's approval first.
///
/// It needs `dart:io` (a loopback server), so it runs on Android, iOS and
/// desktop, not the web. The UI only supplies [ChatGptAccount.signIn]'s
/// `openBrowser`: use the system browser (an in-app browser tab such as
/// `SFSafariViewController` or Chrome Custom Tabs), never a web view.
final class ChatGptAccount {
  /// Creates an account kept in [store].
  ///
  /// [appName] is shown on OpenAI's consent page when the app registers.
  /// Call [restore] before anything else.
  ChatGptAccount({
    required this.store,
    required this.appName,
    ChatGptEndpoints? endpoints,
    this.loopbackPort = 1455,
    http.Client? httpClient,
    DateTime Function()? clock,
  }) : endpoints = endpoints ?? ChatGptEndpoints(),
       _http = httpClient ?? http.Client(),
       _ownsHttp = httpClient == null,
       _clock = clock ?? DateTime.now;

  /// Scopes requested: who the person is, a refresh token, and use of
  /// their plan through the Responses API.
  static const scopes = [
    'openid',
    'profile',
    'email',
    'offline_access',
    'resource.invoke',
    'chatgpt.tokens.use.direct',
  ];

  /// Where people manage what each app may use of their plan.
  static final Uri usageSettings = Uri.parse(
    'https://chatgpt.com/settings/usage',
  );

  static const _credentialsKey = 'seisei_chatgpt.credentials';
  static const _hostIdKey = 'seisei_chatgpt.host_id';
  static const _clientIdKey = 'seisei_chatgpt.client_id';
  static const _callbackPath = '/auth/callback';

  /// Where the sign-in is saved.
  final ChatGptStore store;

  /// The app's name for OpenAI's consent page.
  final String appName;

  /// OpenAI's addresses.
  final ChatGptEndpoints endpoints;

  /// The loopback port tried first. If it is busy, the system picks one;
  /// OpenAI accepts any port.
  final int loopbackPort;

  final http.Client _http;
  final bool _ownsHttp;
  final DateTime Function() _clock;
  final _changes = StreamController<ChatGptProfile?>.broadcast();

  ChatGptCredentials? _credentials;
  Future<ChatGptCredentials>? _refreshing;

  /// Who is signed in, or `null`.
  ChatGptProfile? get profile => _credentials?.profile;

  /// Whether someone is signed in.
  bool get isSignedIn => _credentials != null;

  /// Emits the profile whenever someone signs in or out, including when a
  /// refresh finds the sign-in revoked.
  Stream<ChatGptProfile?> get changes => _changes.stream;

  /// Loads a saved sign-in and returns who it is for, or `null`.
  Future<ChatGptProfile?> restore() async {
    _credentials = ChatGptCredentials.tryDecode(
      await store.read(_credentialsKey),
    );
    return profile;
  }

  /// Signs the person in.
  ///
  /// [openBrowser] shows the given URL in the system browser; [closeBrowser]
  /// closes it once the browser has come back, if the platform needs that.
  /// The sign-in fails with [ChatGptAuthErrorCode.cancelled] after
  /// [timeLimit] or when [cancellation] fires, for example when the person
  /// closes the browser.
  Future<ChatGptProfile> signIn({
    required FutureOr<void> Function(Uri url) openBrowser,
    FutureOr<void> Function()? closeBrowser,
    Duration timeLimit = const Duration(minutes: 5),
    CancellationToken? cancellation,
  }) async {
    final registering = await _issuedClientId() == null;
    try {
      return await _signInOnce(
        openBrowser: openBrowser,
        closeBrowser: closeBrowser,
        timeLimit: timeLimit,
        cancellation: cancellation,
      );
    } on ChatGptAuthException catch (error) {
      // OpenAI's guide: when the exchange after a new registration returns
      // invalid_grant, discard the code and authorize again with the issued
      // client id. The person is already signed in, so this is quick.
      final retry =
          registering &&
          error.code == ChatGptAuthErrorCode.rejected &&
          '${error.source}'.contains('invalid_grant') &&
          await _issuedClientId() != null;
      if (!retry) rethrow;
      return _signInOnce(
        openBrowser: openBrowser,
        closeBrowser: closeBrowser,
        timeLimit: timeLimit,
        cancellation: cancellation,
      );
    }
  }

  /// The client id OpenAI issued at registration, if any. It is saved as
  /// soon as the callback brings it, so a sign-in that fails later never
  /// registers the same host twice.
  Future<String?> _issuedClientId() async =>
      _credentials?.clientId ?? await store.read(_clientIdKey);

  Future<ChatGptProfile> _signInOnce({
    required FutureOr<void> Function(Uri url) openBrowser,
    required FutureOr<void> Function()? closeBrowser,
    required Duration timeLimit,
    required CancellationToken? cancellation,
  }) async {
    final hostId = await _hostId();
    final issued = await _issuedClientId();
    final verifier = _randomUrlSafe(48);
    final state = _randomUrlSafe(24);
    final nonce = _randomUrlSafe(24);
    final server = await _bindLoopback();
    final redirectUri = Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: server.port,
      path: _callbackPath,
    );
    try {
      final url = endpoints.authorize.replace(
        queryParameters: {
          'client_id': issued ?? 'dynamic_agent_client',
          if (issued == null) 'agent_name_hint': appName,
          'ext_agent_host_id': hostId,
          'response_type': 'code',
          'redirect_uri': '$redirectUri',
          'scope': scopes.join(' '),
          'resource': '${endpoints.api}',
          'state': state,
          'nonce': nonce,
          'code_challenge_method': 'S256',
          'code_challenge': base64Url
              .encode(sha256.convert(ascii.encode(verifier)).bytes)
              .replaceAll('=', ''),
        },
      );
      final callback = _awaitCallback(server, state);
      await openBrowser(url);
      final params = await _withLimits(callback, timeLimit, cancellation);
      if (closeBrowser != null) await closeBrowser();

      final clientId = params['client_id'] ?? issued;
      if (clientId == null) {
        throw ChatGptAuthException(
          ChatGptAuthErrorCode.invalidResponse,
          'OpenAI did not issue a client id, so registration is incomplete.',
          source: params,
        );
      }
      if (clientId != issued) await store.write(_clientIdKey, clientId);
      final tokens = await _tokenRequest({
        'grant_type': 'authorization_code',
        'client_id': clientId,
        'code': params['code']!,
        'code_verifier': verifier,
        'redirect_uri': '$redirectUri',
        'resource': '${endpoints.api}',
      });
      final idToken = tokens['id_token'];
      if (idToken is! String) {
        throw const ChatGptAuthException(
          ChatGptAuthErrorCode.invalidResponse,
          'The token response has no ID token.',
        );
      }
      final credentials = ChatGptCredentials(
        clientId: clientId,
        accessToken: _string(tokens, 'access_token'),
        refreshToken: _string(tokens, 'refresh_token'),
        expiresAt: _expiry(tokens),
        scopes: _scopes(tokens) ?? {...scopes},
        profile: _verifyIdToken(idToken, clientId: clientId, nonce: nonce),
      );
      await _save(credentials);
      if (!credentials.canUsePlan) {
        throw const ChatGptAuthException(
          ChatGptAuthErrorCode.planNotGranted,
          'Signed in, but the app may not use this ChatGPT plan. Sign in '
          'again and allow plan usage.',
        );
      }
      return credentials.profile;
    } finally {
      await server.close(force: true);
    }
  }

  /// A valid access token, refreshed first when it expires within a
  /// minute. Refreshes never overlap.
  Future<String> accessToken() async {
    final credentials = _credentials;
    if (credentials == null) {
      throw const ChatGptAuthException(
        ChatGptAuthErrorCode.signedOut,
        'No one is signed in with ChatGPT.',
      );
    }
    if (credentials.expiresAt.isAfter(
      _clock().add(const Duration(minutes: 1)),
    )) {
      return credentials.accessToken;
    }
    final refreshing = _refreshing ??= _refresh(credentials).whenComplete(
      () => _refreshing = null,
    );
    return (await refreshing).accessToken;
  }

  /// The models the person's plan offers, in OpenAI's order.
  Future<List<ChatGptModel>> models() async {
    final response = await _guard(
      () async => _http.get(
        endpoints.api.replace(path: '${endpoints.api.path}/models'),
        headers: {'authorization': 'Bearer ${await accessToken()}'},
      ),
    );
    if (response.statusCode == 401) await _forget();
    if (response.statusCode != 200) {
      throw ChatGptAuthException(
        response.statusCode == 401
            ? ChatGptAuthErrorCode.signedOut
            : ChatGptAuthErrorCode.invalidResponse,
        'Listing models returned HTTP ${response.statusCode}.',
        source: response.body,
      );
    }
    final body = jsonDecode(response.body);
    if (body is! Map) return const [];
    if (body['models'] case final List<Object?> models) {
      return [
        for (final model in models.whereType<Map<Object?, Object?>>())
          if (model['visibility'] == 'list' && model['slug'] is String)
            ChatGptModel(
              slug: model['slug']! as String,
              displayName:
                  model['display_name'] as String? ?? model['slug']! as String,
            ),
      ];
    }
    return [
      for (final model
          in (body['data'] as List<Object?>? ?? const [])
              .whereType<Map<Object?, Object?>>())
        if (model['id'] case final String id)
          ChatGptModel(slug: id, displayName: id),
    ];
  }

  /// A Seisei provider for [model] that bills the person's plan.
  ///
  /// It reads a fresh token before each request. When the plan's share for
  /// this app runs out, requests fail with a `RateLimitedException` whose
  /// source has [OpenAiResponsesProvider.planUsageLimitCode].
  OpenAiResponsesProvider provider({
    required String model,
    String id = 'chatgpt',
    http.Client? httpClient,
  }) {
    return OpenAiResponsesProvider(
      model: model,
      id: id,
      baseUrl: endpoints.api,
      httpClient: httpClient,
      headersProvider: () async => {
        'authorization': 'Bearer ${await accessToken()}',
      },
    );
  }

  /// Signs out: revokes the refresh token with OpenAI, then forgets it.
  ///
  /// Revocation is best effort; the local sign-in is removed either way.
  Future<void> signOut() async {
    final credentials = _credentials;
    if (credentials != null) {
      try {
        final discovery = await _http.get(endpoints.discovery);
        final config = jsonDecode(discovery.body);
        final revoke = config is Map ? config['revocation_endpoint'] : null;
        if (revoke is String) {
          await _http.post(
            Uri.parse(revoke),
            body: {
              'token': credentials.refreshToken,
              'token_type_hint': 'refresh_token',
              'client_id': credentials.clientId,
            },
          );
        }
      } on Object {
        // Best effort: an offline sign-out still forgets the tokens.
      }
    }
    await _forget();
  }

  /// Closes the HTTP client if this account created it.
  Future<void> close() async {
    if (_ownsHttp) _http.close();
    await _changes.close();
  }

  Future<ChatGptCredentials> _refresh(ChatGptCredentials credentials) async {
    final Map<String, Object?> tokens;
    try {
      tokens = await _tokenRequest({
        'grant_type': 'refresh_token',
        'client_id': credentials.clientId,
        'refresh_token': credentials.refreshToken,
        'resource': '${endpoints.api}',
      });
    } on ChatGptAuthException catch (error) {
      if (error.code == ChatGptAuthErrorCode.rejected) {
        await _forget();
        throw ChatGptAuthException(
          ChatGptAuthErrorCode.signedOut,
          'The ChatGPT sign-in has expired. Sign in again.',
          source: error,
        );
      }
      rethrow;
    }
    final next = credentials.refreshed(
      accessToken: _string(tokens, 'access_token'),
      refreshToken:
          tokens['refresh_token'] as String? ?? credentials.refreshToken,
      expiresAt: _expiry(tokens),
      scopes: _scopes(tokens),
    );
    await _save(next, notify: false);
    return next;
  }

  Future<Map<String, Object?>> _tokenRequest(Map<String, String> form) async {
    final response = await _guard(
      () => _http.post(endpoints.token, body: form),
    );
    Object? body;
    try {
      body = jsonDecode(response.body);
    } on FormatException {
      body = null;
    }
    if (response.statusCode != 200 || body is! Map) {
      throw ChatGptAuthException(
        response.statusCode >= 400 && response.statusCode < 500
            ? ChatGptAuthErrorCode.rejected
            : ChatGptAuthErrorCode.invalidResponse,
        'OpenAI refused the token request (HTTP ${response.statusCode})'
        '${_reason(body)}.',
        source: response.body,
      );
    }
    return body.cast<String, Object?>();
  }

  Future<http.Response> _guard(Future<http.Response> Function() send) async {
    try {
      return await send();
    } on ChatGptAuthException {
      rethrow;
    } on Object catch (error) {
      throw ChatGptAuthException(
        ChatGptAuthErrorCode.network,
        'Could not reach OpenAI.',
        source: error,
      );
    }
  }

  /// Checks the ID token's issuer, audience, nonce and expiry.
  ///
  /// The token came straight from the token endpoint over TLS, so, as
  /// OpenID Connect Core 3.1.3.7 allows, TLS stands in for checking its
  /// signature.
  ChatGptProfile _verifyIdToken(
    String idToken, {
    required String clientId,
    required String nonce,
  }) {
    final Map<String, Object?> claims;
    try {
      final parts = idToken.split('.');
      claims = (jsonDecode(
        utf8.decode(base64Url.decode(_pad(parts[1]))),
      ) as Map<Object?, Object?>).cast<String, Object?>();
    } on Object catch (error) {
      throw ChatGptAuthException(
        ChatGptAuthErrorCode.invalidResponse,
        'The ID token is not a JWT.',
        source: error,
      );
    }
    final audience = claims['aud'];
    final audiences = audience is List ? audience : [audience];
    final expiry = claims['exp'];
    final problem = switch (claims) {
      _ when '${claims['iss']}' != _trimSlash('${endpoints.issuer}') =>
        'issuer',
      _ when !audiences.contains(clientId) => 'audience',
      _ when claims['nonce'] != nonce => 'nonce',
      _
          when expiry is! num ||
              DateTime.fromMillisecondsSinceEpoch(
                expiry.toInt() * 1000,
              ).isBefore(_clock()) =>
        'expiry',
      _ when claims['sub'] is! String => 'subject',
      _ => null,
    };
    if (problem != null) {
      throw ChatGptAuthException(
        ChatGptAuthErrorCode.invalidResponse,
        'The ID token has the wrong $problem.',
      );
    }
    return ChatGptProfile(
      subject: claims['sub']! as String,
      email: claims['email'] as String?,
      name: claims['name'] as String?,
    );
  }

  Future<Map<String, String>> _awaitCallback(
    HttpServer server,
    String state,
  ) async {
    await for (final request in server) {
      if (request.uri.path != _callbackPath) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        continue;
      }
      final params = request.uri.queryParameters;
      final error = params['error'];
      final ok = error == null && params['state'] == state;
      request.response
        ..statusCode = ok ? HttpStatus.ok : HttpStatus.badRequest
        ..headers.contentType = ContentType.html
        ..write(_page(ok ? 'Signed in. You can return to $appName.' : null));
      await request.response.close();
      if (error != null) {
        throw ChatGptAuthException(
          error == 'access_denied'
              ? ChatGptAuthErrorCode.denied
              : ChatGptAuthErrorCode.rejected,
          'OpenAI returned $error'
          '${_reason({'error_description': ?params['error_description']})}.',
          source: params,
        );
      }
      if (params['state'] != state || params['code'] == null) {
        throw const ChatGptAuthException(
          ChatGptAuthErrorCode.invalidResponse,
          'The sign-in callback had the wrong state or no code.',
        );
      }
      return params;
    }
    throw const ChatGptAuthException(
      ChatGptAuthErrorCode.cancelled,
      'The sign-in was cancelled.',
    );
  }

  Future<T> _withLimits<T>(
    Future<T> future,
    Duration limit,
    CancellationToken? cancellation,
  ) {
    final cancelled = ChatGptAuthException(
      ChatGptAuthErrorCode.cancelled,
      'The sign-in was cancelled or took longer than $limit.',
    );
    return Future.any([
      future,
      Future<T>.delayed(limit, () => throw cancelled),
      if (cancellation != null)
        cancellation.whenCancelled.then<T>((_) => throw cancelled),
    ]);
  }

  Future<HttpServer> _bindLoopback() async {
    try {
      return await HttpServer.bind(InternetAddress.loopbackIPv4, loopbackPort);
    } on SocketException {
      return HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    }
  }

  Future<String> _hostId() async {
    final saved = await store.read(_hostIdKey);
    if (saved != null) return saved;
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final id =
        'urn:uuid:${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
    await store.write(_hostIdKey, id);
    return id;
  }

  Future<void> _save(
    ChatGptCredentials credentials, {
    bool notify = true,
  }) async {
    _credentials = credentials;
    await store.write(_credentialsKey, credentials.encode());
    if (notify) _changes.add(credentials.profile);
  }

  Future<void> _forget() async {
    _credentials = null;
    await store.delete(_credentialsKey);
    _changes.add(null);
  }

  DateTime _expiry(Map<String, Object?> tokens) {
    final seconds = (tokens['expires_in'] as num?)?.toInt() ?? 3600;
    return _clock().toUtc().add(Duration(seconds: seconds));
  }

  static Set<String>? _scopes(Map<String, Object?> tokens) {
    final scope = tokens['scope'];
    return scope is String ? scope.split(' ').toSet() : null;
  }

  /// `: <description>` from an OAuth error body, or nothing.
  static String _reason(Object? body) {
    if (body is! Map) return '';
    final parts = [
      for (final key in ['error', 'error_description'])
        if (body[key] case final Object value) '$value',
      if (body['error'] case {'message': final Object message}) '$message',
    ].where((part) => !part.startsWith('{'));
    return parts.isEmpty ? '' : ': ${parts.join(' - ')}';
  }

  static String _string(Map<String, Object?> tokens, String key) {
    final value = tokens[key];
    if (value is String && value.isNotEmpty) return value;
    throw ChatGptAuthException(
      ChatGptAuthErrorCode.invalidResponse,
      'The token response has no $key.',
    );
  }

  static final _random = Random.secure();

  static String _randomUrlSafe(int bytes) => base64Url
      .encode(List<int>.generate(bytes, (_) => _random.nextInt(256)))
      .replaceAll('=', '');

  static String _pad(String value) =>
      value.padRight(value.length + (4 - value.length % 4) % 4, '=');

  static String _trimSlash(String value) =>
      value.endsWith('/') ? value.substring(0, value.length - 1) : value;

  static String _page(String? message) =>
      '<!doctype html><meta charset="utf-8"> '
      '<meta name="viewport" content="width=device-width"> '
      '<title>Sign in with ChatGPT</title> '
      '<p style="font:17px system-ui;margin:3em;text-align:center"> '
      '${message ?? 'Sign-in failed. Return to the app and try again.'}</p>';
}
