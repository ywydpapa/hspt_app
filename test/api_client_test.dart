import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hspt_app/services/api_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('login captures session cookie from 303 redirect and calls /api/me', () async {
    String? meCookieHeader;
    String? postCookieHeader;
    bool? postFollowRedirects;

    final mockClient = MockClient((request) async {
      if (request.method == 'GET' && request.url.path == '/login') {
        return http.Response(
          '<form><input type="hidden" name="csrf_token" value="csrf-123"></form>',
          200,
          headers: {
            'set-cookie':
                'session=pre_auth_cookie; path=/; Expires=Wed, 30 Dec 2026 18:53:19 GMT; httponly; samesite=lax',
          },
        );
      }

      if (request.method == 'POST' && request.url.path == '/login') {
        postCookieHeader = request.headers['Cookie'];
        postFollowRedirects = request.followRedirects;
        return http.Response(
          '',
          303,
          headers: {
            'location': '/',
            'set-cookie': 'session=auth_cookie_ok; path=/; Max-Age=1209600; httponly; samesite=lax',
          },
        );
      }

      if (request.method == 'GET' && request.url.path == '/api/me') {
        meCookieHeader = request.headers['Cookie'];
        if (meCookieHeader == 'session=auth_cookie_ok') {
          return http.Response(
            jsonEncode({'username': 'djkim', 'full_name': '김동진'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Unauthorized', 401);
      }

      return http.Response('Not found', 404);
    });

    final apiClient = HsptApiClient(
      baseUrl: 'http://hspt.biz-core.co.kr',
      httpClient: mockClient,
    );

    final user = await apiClient.login(
      usernameOrEmail: 'djkim',
      password: 'secret',
    );

    expect(postFollowRedirects, isFalse);
    expect(postCookieHeader, 'session=pre_auth_cookie');
    expect(meCookieHeader, 'session=auth_cookie_ok');
    expect(user['username'], 'djkim');
  });

  test('login throws credential error on 401', () async {
    final mockClient = MockClient((request) async {
      if (request.method == 'GET' && request.url.path == '/login') {
        return http.Response(
          '<form><input type="hidden" name="csrf_token" value="csrf-123"></form>',
          200,
          headers: {'set-cookie': 'session=pre_auth_cookie; path=/'},
        );
      }

      if (request.method == 'POST' && request.url.path == '/login') {
        return http.Response('Unauthorized', 401);
      }

      return http.Response('Not found', 404);
    });

    final apiClient = HsptApiClient(
      baseUrl: 'http://hspt.biz-core.co.kr',
      httpClient: mockClient,
    );

    await expectLater(
      apiClient.login(usernameOrEmail: 'djkim', password: 'wrong'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 401)
            .having((e) => e.message, 'message', '아이디 또는 비밀번호를 확인해 주세요.'),
      ),
    );
  });

  test('login throws credential error when redirected back to /login', () async {
    final mockClient = MockClient((request) async {
      if (request.method == 'GET' && request.url.path == '/login') {
        return http.Response(
          '<form><input type="hidden" name="csrf_token" value="csrf-123"></form>',
          200,
          headers: {'set-cookie': 'session=pre_auth_cookie; path=/'},
        );
      }

      if (request.method == 'POST' && request.url.path == '/login') {
        return http.Response('', 303, headers: {'location': '/login'});
      }

      return http.Response('Not found', 404);
    });

    final apiClient = HsptApiClient(
      baseUrl: 'http://hspt.biz-core.co.kr',
      httpClient: mockClient,
    );

    await expectLater(
      apiClient.login(usernameOrEmail: 'djkim', password: 'wrong'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 401)
            .having((e) => e.message, 'message', '아이디 또는 비밀번호를 확인해 주세요.'),
      ),
    );
  });
}
