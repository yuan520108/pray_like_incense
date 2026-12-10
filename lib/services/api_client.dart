import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class ApiClient {
  static const String baseUrl = 'https://testpray.54ucl.com/api/';

  late final Dio dio;
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  static const String _tokenKey = 'api_access_token';
  String? _accessToken;
  late final PersistCookieJar cookieJar;
  Future<void>? _refreshFuture;
  int _sessionVersion = 0;

  ApiClient._();

  static Future<ApiClient> create() async {
    final client = ApiClient._();

    client._accessToken = await client._storage.read(key: _tokenKey);
    client.cookieJar = PersistCookieJar(
      storage: _SecureCookieStorage(client._storage),
    );

    client.dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
        headers: {
          'Accept': 'application/json',
          'Origin': 'https://testpray.54ucl.com',
        },
      ),
    );

    client.dio.interceptors.add(CookieManager(client.cookieJar));
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.extra['sessionVersion'] = client._sessionVersion;
          if (options.uri.origin == Uri.parse(baseUrl).origin) {
            for (final key in options.headers.keys.toList()) {
              if (key.toLowerCase() == 'authorization') {
                options.headers.remove(key);
              }
            }
            if (client._accessToken != null &&
                options.uri.path != '/api/v1/auth/refresh') {
              options.headers['Authorization'] =
                  'Bearer ${client._accessToken}';
            }
          }
          // 为所有POST/PUT/DELETE请求添加常见的CSRF相关头
          if (options.method == 'POST' ||
              options.method == 'PUT' ||
              options.method == 'PATCH' ||
              options.method == 'DELETE') {
            options.headers['X-Requested-With'] = 'XMLHttpRequest';
            options.headers['Referer'] = 'https://testpray.54ucl.com/';
            options.headers['Origin'] = 'https://testpray.54ucl.com';
          }
          return handler.next(options);
        },
        onError: (error, handler) async {
          final request = error.requestOptions;
          final path = request.uri.path;
          final isAuthRequest =
              path.startsWith('/api/v1/auth/') && path != '/api/v1/auth/me';
          if (error.response?.statusCode != 401 ||
              request.uri.origin != Uri.parse(baseUrl).origin ||
              isAuthRequest ||
              request.extra['sessionRetried'] == true) {
            return handler.next(error);
          }
          try {
            if (request.extra['sessionVersion'] == client._sessionVersion) {
              await client._refreshSession();
            }
            request.extra['sessionRetried'] = true;
            request.headers.remove('cookie');
            request.headers.remove('Cookie');
            final response = await client.dio.fetch<dynamic>(request);
            return handler.resolve(response);
          } on DioException catch (failure) {
            if (failure.response?.statusCode == 401) {
              await client.clearSession();
            }
            return handler.next(failure);
          } catch (failure) {
            return handler.reject(
              DioException(requestOptions: request, error: failure),
            );
          }
        },
      ),
    );

    return client;
  }

  Future<void> _refreshSession() async {
    _refreshFuture ??= _performRefresh();
    try {
      await _refreshFuture;
    } finally {
      _refreshFuture = null;
    }
  }

  Future<void> _performRefresh() async {
    final response = await dio.post('v1/auth/refresh');
    await saveAuthentication(response);
    _sessionVersion++;
  }

  Future<bool> hasAccessSession() async =>
      _accessToken != null ||
      (await cookieJar.loadForRequest(Uri.parse(baseUrl))).any(
        (cookie) => cookie.name == 'identity_access' && cookie.value.isNotEmpty,
      );

  Future<void> saveAuthentication(Response<dynamic> response) async {
    final body = response.data;
    final data = body is Map ? body['data'] : null;
    final item = data is Map ? data['item'] : null;
    String? token;
    for (final source in [item, data, body]) {
      if (source is! Map) continue;
      for (final field in ['accessToken', 'access_token', 'token']) {
        final value = source[field];
        if (value is String && value.trim().isNotEmpty) {
          token = value.trim();
          break;
        }
      }
      if (token != null) break;
    }
    final authorization = response.headers.value('authorization');
    token ??= authorization == null
        ? null
        : RegExp(
            r'^Bearer\s+(\S+)$',
            caseSensitive: false,
          ).firstMatch(authorization.trim())?.group(1);
    if (token != null) {
      if (token.contains(RegExp(r'\s'))) {
        throw const FormatException(
          'The API returned an invalid access token.',
        );
      }
      await _storage.write(key: _tokenKey, value: token);
      _accessToken = token;
    } else {
      _accessToken = null;
      await _storage.delete(key: _tokenKey);
    }
    if (!await hasAccessSession()) {
      throw const FormatException(
        'The API returned neither an access token nor a sign-in cookie.',
      );
    }
  }

  Future<void> clearSession() async {
    _accessToken = null;
    await _storage.delete(key: _tokenKey);
    await cookieJar.deleteAll();
  }
}

class _SecureCookieStorage implements Storage {
  final FlutterSecureStorage storage;

  _SecureCookieStorage(this.storage);

  String _key(String key) => 'api_cookie_$key';

  @override
  Future<void> init(bool persistSession, bool ignoreExpires) async {}

  @override
  Future<String?> read(String key) => storage.read(key: _key(key));

  @override
  Future<void> write(String key, String value) =>
      storage.write(key: _key(key), value: value);

  @override
  Future<void> delete(String key) => storage.delete(key: _key(key));

  @override
  Future<void> deleteAll(List<String> keys) async {
    for (final key in keys) {
      await delete(key);
    }
  }
}
