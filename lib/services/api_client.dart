import 'dart:developer' as developer;

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class ApiClient {
  static const String baseUrl = 'https://testpray.54ucl.com/api/';
  static const String origin = 'https://testpray.54ucl.com';

  late final Dio dio;
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  late final PersistCookieJar cookieJar;
  Future<void>? _refreshFuture;
  int _sessionVersion = 0;

  ApiClient._();

  static Future<ApiClient> create() async {
    final client = ApiClient._();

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
          'Origin': origin,
        },
      ),
    );

    client.dio.interceptors.add(CookieManager(client.cookieJar));
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.uri.path.contains('/auth/otp/')) {
            developer.log(
              'OTP request: ${options.method} ${options.uri.path}',
              name: 'auth.otp',
            );
          }
          options.extra['sessionVersion'] = client._sessionVersion;
          // Authentication is cookie-only per the API contract.
          // 为所有POST/PUT/DELETE请求添加常见的CSRF相关头
          if (options.method == 'POST' ||
              options.method == 'PUT' ||
              options.method == 'PATCH' ||
              options.method == 'DELETE') {
            options.headers['X-Requested-With'] = 'XMLHttpRequest';
            options.headers['Referer'] = '$origin/';
            options.headers['Origin'] = origin;
          }
          return handler.next(options);
        },
        onResponse: (response, handler) {
          if (response.requestOptions.uri.path.contains('/auth/otp/')) {
            final body = response.data;
            String? backendStatus;
            String? backendMessage;
            if (body is Map) {
              backendStatus = body['status'] is String
                  ? body['status'] as String
                  : null;
              backendMessage = body['message'] is String
                  ? body['message'] as String
                  : null;
            }
            developer.log(
              'OTP response: HTTP ${response.statusCode}, status=$backendStatus, message=$backendMessage',
              name: 'auth.otp',
              level: backendStatus == 'error' ? 900 : 800,
            );
          }
          return handler.next(response);
        },
        onError: (error, handler) async {
          if (error.requestOptions.uri.path.contains('/auth/otp/')) {
            final body = error.response?.data;
            String? backendCode;
            String? backendMessage;
            if (body is Map) {
              backendCode = body['code'] is String
                  ? body['code'] as String
                  : null;
              backendMessage = body['message'] is String
                  ? body['message'] as String
                  : null;
            }
            developer.log(
              'OTP error: ${error.type.name}, HTTP ${error.response?.statusCode}, code=$backendCode, message=$backendMessage',
              name: 'auth.otp',
              level: 1000,
            );
          }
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
    await dio.post('v1/auth/refresh', data: null);
    _sessionVersion++;
  }

  Future<bool> hasAccessSession() async =>
      (await cookieJar.loadForRequest(Uri.parse(baseUrl))).any(
        (cookie) => cookie.name == 'identity_access' && cookie.value.isNotEmpty,
      );

  Future<void> saveAuthentication(Response<dynamic> response) async {
    if (!await hasAccessSession()) {
      throw const FormatException(
        'The API returned no sign-in cookie.',
      );
    }
  }

  Future<void> clearSession() async {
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
