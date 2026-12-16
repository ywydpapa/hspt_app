import 'dart:convert';
import 'package:http/http.dart' as http;

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class HsptApiClient {
  HsptApiClient({String? baseUrl, http.Client? httpClient})
      : _baseUrl = _normalizeUrl(baseUrl ?? defaultBaseUrl()),
        _httpClient = httpClient ?? http.Client();

  String _baseUrl;
  final http.Client _httpClient;
  final Map<String, String> _cookies = {};

  String get baseUrl => _baseUrl;

  void setBaseUrl(String url) {
    _baseUrl = _normalizeUrl(url);
  }

  static String defaultBaseUrl() {
    return 'http://hspt.biz-core.co.kr';
  }

  static String _normalizeUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.endsWith('/')) {
      return trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Map<String, String> _buildHeaders({Map<String, String>? extra}) {
    final headers = <String, String>{};
    if (_cookies.isNotEmpty) {
      headers['Cookie'] = _cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
    }
    if (extra != null) {
      headers.addAll(extra);
    }
    return headers;
  }

  void _captureCookies(http.BaseResponse response) {
    final setCookie = response.headers['set-cookie'];
    if (setCookie == null || setCookie.isEmpty) return;

    final segments = setCookie.split(RegExp(r',(?=\s*[^;=,\s]+=)'));
    for (final segment in segments) {
      final pair = segment.split(';').first.trim();
      final eqIndex = pair.indexOf('=');
      if (eqIndex > 0) {
        final name = pair.substring(0, eqIndex).trim();
        final value = pair.substring(eqIndex + 1).trim();
        if (name.isNotEmpty) {
          _cookies[name] = value;
        }
      }
    }
  }

  Future<http.Response> _send(
    String method,
    Uri uri, {
    Map<String, String>? headers,
    Map<String, String>? bodyFields,
  }) async {
    final request = http.Request(method, uri)..followRedirects = false;
    request.headers.addAll(_buildHeaders(extra: headers));
    if (bodyFields != null) {
      request.bodyFields = bodyFields;
    }

    final streamed = await _httpClient.send(request).timeout(const Duration(seconds: 10));
    final response = await http.Response.fromStream(streamed);
    _captureCookies(response);
    return response;
  }

  String? _extractCsrfToken(String html) {
    final match =
        RegExp(r'<input[^>]*name="csrf_token"[^>]*value="([^"]+)"').firstMatch(html) ??
            RegExp(r'<input[^>]*value="([^"]+)"[^>]*name="csrf_token"').firstMatch(html);
    return match?.group(1);
  }

  Future<http.Response> _getWithCookies(Uri uri, {int maxRedirects = 5}) async {
    var currentUri = uri;
    for (var i = 0; i <= maxRedirects; i++) {
      final res = await _send('GET', currentUri);
      final location = res.headers['location'];
      if (res.statusCode >= 300 && res.statusCode < 400 && location != null && i < maxRedirects) {
        currentUri = currentUri.resolve(location);
        continue;
      }
      return res;
    }
    throw ApiException('리다이렉트 횟수가 너무 많습니다.');
  }

  Future<Map<String, dynamic>> login({
    required String usernameOrEmail,
    required String password,
  }) async {
    _cookies.clear();

    final loginPageUri = Uri.parse('$_baseUrl/login');
    final pageRes = await _getWithCookies(loginPageUri);
    if (pageRes.statusCode >= 400) {
      throw ApiException(
        '로그인 페이지를 불러오지 못했습니다. (HTTP ${pageRes.statusCode})',
        statusCode: pageRes.statusCode,
      );
    }

    final csrfToken = _extractCsrfToken(pageRes.body);
    if (csrfToken == null || csrfToken.isEmpty) {
      throw ApiException('로그인 페이지에서 CSRF 토큰을 찾을 수 없습니다.');
    }

    final postRes = await _send(
      'POST',
      loginPageUri,
      bodyFields: {
        'username_or_email': usernameOrEmail,
        'password': password,
        'csrf_token': csrfToken,
      },
    );

    if (postRes.statusCode == 401) {
      throw ApiException('아이디 또는 비밀번호를 확인해 주세요.', statusCode: 401);
    }
    if (postRes.statusCode >= 400) {
      throw ApiException('로그인에 실패했습니다. (HTTP ${postRes.statusCode})', statusCode: postRes.statusCode);
    }

    if (postRes.statusCode >= 300 && postRes.statusCode < 400) {
      final location = postRes.headers['location'];
      if (location != null && loginPageUri.resolve(location).path == '/login') {
        throw ApiException('아이디 또는 비밀번호를 확인해 주세요.', statusCode: 401);
      }
    } else if (_extractCsrfToken(postRes.body) != null) {
      throw ApiException('아이디 또는 비밀번호를 확인해 주세요.', statusCode: 401);
    }

    return fetchMe();
  }

  Future<Map<String, dynamic>> fetchMe() async {
    return _getJsonObject('/api/me');
  }

  Future<List<Map<String, dynamic>>> fetchProjects() async {
    return _getItems('/api/projects');
  }

  Future<Map<String, dynamic>> fetchProject(int projectId) async {
    final data = await _getJsonObject('/api/projects/$projectId');
    final item = data['item'];
    if (item is Map<String, dynamic>) {
      return item;
    }
    return data;
  }

  Future<List<Map<String, dynamic>>> fetchSwitchboards({int? projectId}) async {
    final path = projectId == null ? '/api/switchboards' : '/api/switchboards?project_id=$projectId';
    return _getItems(path);
  }

  Future<List<Map<String, dynamic>>> fetchTelemetry() async {
    return _getItems('/api/telemetry');
  }

  Future<List<Map<String, dynamic>>> fetchMaintenance() async {
    return _getItems('/api/maintenance');
  }

  void logout() {
    _cookies.clear();
  }

  Future<Map<String, dynamic>> _getJsonObject(String path) async {
    final res = await _send('GET', Uri.parse('$_baseUrl$path'));

    if (res.statusCode == 401 || (res.statusCode >= 300 && res.statusCode < 400)) {
      throw ApiException('로그인이 필요하거나 세션이 만료되었습니다.', statusCode: 401);
    }
    if (res.statusCode >= 400) {
      throw ApiException('서버 요청 오류 (HTTP ${res.statusCode})', statusCode: res.statusCode);
    }

    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    throw ApiException('예상하지 못한 응답 형식입니다.');
  }

  Future<List<Map<String, dynamic>>> _getItems(String path) async {
    final data = await _getJsonObject(path);
    final rawItems = data['items'];
    if (rawItems is List) {
      return rawItems.whereType<Map<String, dynamic>>().toList();
    }
    return [];
  }
}
