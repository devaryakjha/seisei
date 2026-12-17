@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:seisei/seisei.dart';
import 'package:seisei_chatgpt/seisei_chatgpt.dart';
import 'package:test/test.dart';

/// OpenAI's auth server and API, enough for the sign-in flow.
final class _FakeOpenAi {
  _FakeOpenAi._(this._server) {
    _server.listen(_handle);
  }

  static Future<_FakeOpenAi> start() async =>
      _FakeOpenAi._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final tokenForms = <Map<String, String>>[];
  final revoked = <String>[];
  Uri? lastAuthorize;
  String grantedScope = ChatGptAccount.scopes.join(' ');
  int expiresIn = 3600;
  bool refuseRefresh = false;
  bool refuseCode = false;
  int refuseCodeTimes = 0;
  var _issued = 0;
  String? _nonce;

  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}');

  ChatGptEndpoints get endpoints => ChatGptEndpoints(
    issuer: base,
    authorize: base.replace(path: '/authorize'),
    token: base.replace(path: '/token'),
    discovery: base.replace(path: '/.well-known/openid-configuration'),
    api: base.replace(path: '/v1'),
  );

  Future<void> close() => _server.close(force: true);

  String _idToken(String clientId) {
    String part(Object json) =>
        base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
    return '${part({'alg': 'RS256'})}.${part({
      'iss': '$base',
      'aud': clientId,
      'sub': 'user-1',
      'email': 'arya@example.com',
      'nonce': _nonce,
      'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600,
    })}.sig';
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    switch (request.uri.path) {
      case '/authorize':
        lastAuthorize = request.uri;
        final query = request.uri.queryParameters;
        _nonce = query['nonce'];
        final redirect = Uri.parse(query['redirect_uri']!).replace(
          queryParameters: {
            'code': 'code-1',
            'state': ?query['state'],
            if (query['client_id'] == 'dynamic_agent_client')
              'client_id': 'oaiapp_1',
          },
        );
        await response.redirect(redirect);
        return;
      case '/token':
        final form = Uri.splitQueryString(
          await utf8.decoder.bind(request).join(),
        );
        tokenForms.add(form);
        final refuse = refuseCode || refuseCodeTimes > 0;
        if (refuseCodeTimes > 0) refuseCodeTimes--;
        if (form['grant_type'] == 'authorization_code' && refuse) {
          response
            ..statusCode = 400
            ..write(
              jsonEncode({
                'error': 'invalid_grant',
                'error_description': 'Code expired.',
              }),
            );
          break;
        }
        if (form['grant_type'] == 'refresh_token' && refuseRefresh) {
          response
            ..statusCode = 400
            ..write(jsonEncode({'error': 'refresh_token_expired'}));
          break;
        }
        _issued++;
        response.write(
          jsonEncode({
            'access_token': 'access-$_issued',
            'refresh_token': 'refresh-$_issued',
            'expires_in': expiresIn,
            'scope': grantedScope,
            if (form['grant_type'] == 'authorization_code')
              'id_token': _idToken(form['client_id']!),
          }),
        );
      case '/v1/models':
        response.write(
          jsonEncode({
            'models': [
              {'slug': 'gpt-a', 'display_name': 'GPT A', 'visibility': 'list'},
              {'slug': 'gpt-hidden', 'visibility': 'hide'},
            ],
          }),
        );
      case '/.well-known/openid-configuration':
        response.write(
          jsonEncode({'revocation_endpoint': '${base.replace(path: '/rv')}'}),
        );
      case '/rv':
        revoked.add(
          Uri.splitQueryString(
            await utf8.decoder.bind(request).join(),
          )['token']!,
        );
    }
    await response.close();
  }
}

void main() {
  late _FakeOpenAi openAi;
  late MemoryChatGptStore store;
  var now = DateTime.now();

  ChatGptAccount account() => ChatGptAccount(
    store: store,
    appName: 'Canvas',
    endpoints: openAi.endpoints,
    loopbackPort: 0,
    clock: () => now,
  );

  /// Stands in for the system browser: follows the redirect back to the
  /// app's loopback address.
  Future<void> browser(Uri url) async {
    await http.get(url);
  }

  setUp(() async {
    openAi = await _FakeOpenAi.start();
    store = MemoryChatGptStore();
    now = DateTime.now();
  });

  tearDown(() => openAi.close());

  test('should register, sign in and save the issued client', () async {
    final first = account();
    final profile = await first.signIn(openBrowser: browser);

    expect(profile.email, 'arya@example.com');
    final query = openAi.lastAuthorize!.queryParameters;
    expect(query['client_id'], 'dynamic_agent_client');
    expect(query['agent_name_hint'], 'Canvas');
    expect(query['ext_agent_host_id'], startsWith('urn:uuid:'));
    expect(query['code_challenge_method'], 'S256');
    expect(query['scope'], contains('chatgpt.tokens.use.direct'));
    expect(openAi.tokenForms.single['client_id'], 'oaiapp_1');
    expect(openAi.tokenForms.single['code_verifier'], isNotEmpty);

    final restored = account();
    expect(await restored.restore(), profile);
    expect(await restored.accessToken(), 'access-1');
  });

  test(
    'should reuse the issued client and host when signing in again',
    () async {
      final first = account();
      await first.signIn(openBrowser: browser);
      final hostId = openAi.lastAuthorize!.queryParameters['ext_agent_host_id'];

      await first.signIn(openBrowser: browser);

      final query = openAi.lastAuthorize!.queryParameters;
      expect(query['client_id'], 'oaiapp_1');
      expect(query.containsKey('agent_name_hint'), isFalse);
      expect(query['ext_agent_host_id'], hostId);
    },
  );

  test('should keep the issued client when the exchange fails', () async {
    openAi.refuseCode = true;
    final signedIn = account();

    await expectLater(
      signedIn.signIn(openBrowser: browser),
      throwsA(
        isA<ChatGptAuthException>()
            .having((e) => e.code, 'code', ChatGptAuthErrorCode.rejected)
            .having((e) => e.message, 'message', contains('Code expired.')),
      ),
    );
    openAi.refuseCode = false;
    await signedIn.signIn(openBrowser: browser);

    final query = openAi.lastAuthorize!.queryParameters;
    expect(query['client_id'], 'oaiapp_1');
    expect(query.containsKey('agent_name_hint'), isFalse);
    expect(openAi.tokenForms.last['client_id'], 'oaiapp_1');
  });

  test(
    'should authorize again when a new registration gets invalid_grant',
    () async {
      openAi.refuseCodeTimes = 1;
      final opened = <Uri>[];

      final profile = await account().signIn(
        openBrowser: (url) async {
          opened.add(url);
          await browser(url);
        },
      );

      expect(profile.email, 'arya@example.com');
      expect(opened.map((url) => url.queryParameters['client_id']), [
        'dynamic_agent_client',
        'oaiapp_1',
      ]);
    },
  );

  test('should refuse a sign-in that did not grant plan usage', () async {
    openAi.grantedScope = 'openid profile email offline_access';

    await expectLater(
      account().signIn(openBrowser: browser),
      throwsA(
        isA<ChatGptAuthException>().having(
          (e) => e.code,
          'code',
          ChatGptAuthErrorCode.planNotGranted,
        ),
      ),
    );
  });

  test('should refresh once for overlapping requests and rotate', () async {
    openAi.expiresIn = 30;
    final signedIn = account();
    await signedIn.signIn(openBrowser: browser);

    final tokens = await Future.wait([
      signedIn.accessToken(),
      signedIn.accessToken(),
    ]);

    expect(tokens, ['access-2', 'access-2']);
    final refreshes = openAi.tokenForms.where(
      (form) => form['grant_type'] == 'refresh_token',
    );
    expect(refreshes.single['refresh_token'], 'refresh-1');
    expect(refreshes.single.containsKey('scope'), isFalse);
    expect(
      await store.read('seisei_chatgpt.credentials'),
      contains('refresh-2'),
    );
  });

  test('should sign out when the refresh token has expired', () async {
    openAi
      ..expiresIn = 30
      ..refuseRefresh = true;
    final signedIn = account();
    await signedIn.signIn(openBrowser: browser);
    final changes = signedIn.changes.first;

    await expectLater(
      signedIn.accessToken(),
      throwsA(
        isA<ChatGptAuthException>().having(
          (e) => e.code,
          'code',
          ChatGptAuthErrorCode.signedOut,
        ),
      ),
    );
    expect(await changes, isNull);
    expect(signedIn.isSignedIn, isFalse);
  });

  test('should list only the models the plan shows', () async {
    final signedIn = account();
    await signedIn.signIn(openBrowser: browser);

    final models = await signedIn.models();

    expect(models.map((m) => m.slug), ['gpt-a']);
    expect(models.single.displayName, 'GPT A');
  });

  test('should revoke the refresh token on sign out', () async {
    final signedIn = account();
    await signedIn.signIn(openBrowser: browser);

    await signedIn.signOut();

    expect(openAi.revoked, ['refresh-1']);
    expect(await store.read('seisei_chatgpt.credentials'), isNull);
  });

  test('should give up when the browser never comes back', () async {
    final cancellation = CancellationToken();

    final signIn = account().signIn(
      openBrowser: (_) => cancellation.cancel(),
      cancellation: cancellation,
    );

    await expectLater(
      signIn,
      throwsA(
        isA<ChatGptAuthException>().having(
          (e) => e.code,
          'code',
          ChatGptAuthErrorCode.cancelled,
        ),
      ),
    );
  });
}
