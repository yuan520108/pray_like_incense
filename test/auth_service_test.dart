import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pray_like_incense/services/api_client.dart';
import 'package:pray_like_incense/services/auth_service.dart';

class _Adapter implements HttpClientAdapter {
  final FutureOr<ResponseBody> Function(RequestOptions) respond;

  _Adapter(this.respond);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => respond(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _response({
  int status = 200,
  Map<String, dynamic> item = const {},
  List<String>? cookies,
}) => ResponseBody.fromString(
  jsonEncode({
    'data': {'item': item},
  }),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
    if (cookies != null) 'set-cookie': cookies,
  },
);

const _cookies = [
  'identity_access=access-session; Path=/; Max-Age=900; HttpOnly; Secure',
  'identity_refresh=refresh-session; Path=/api/v1/auth; Max-Age=86400; HttpOnly; Secure',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Future<ApiClient> clientReturning({
    Map<String, dynamic> item = const {'status': 'authenticated'},
    List<String>? cookies = _cookies,
    int status = 200,
  }) async {
    final client = await ApiClient.create();
    client.dio.httpClientAdapter = _Adapter(
      (_) => _response(item: item, cookies: cookies, status: status),
    );
    return client;
  }

  test('Bearer login persists token and restricts it to API origin', () async {
    final client = await clientReturning(
      item: {'status': 'authenticated', 'accessToken': 'header-token'},
      cookies: null,
    );
    await AuthService(
      client,
    ).verifyOtp(email: 'user@example.com', code: '123456');
    expect(
      await const FlutterSecureStorage().read(key: 'api_access_token'),
      'header-token',
    );
    final restored = await ApiClient.create();
    final requests = <RequestOptions>[];
    restored.dio.httpClientAdapter = _Adapter((options) {
      requests.add(options);
      return _response();
    });
    await restored.dio.get('v1/auth/me');
    expect(requests.last.headers['Authorization'], 'Bearer header-token');
    expect(requests.last.headers['cookie'], isNull);
    await restored.dio.get('https://other.example/api');
    expect(requests.last.headers['Authorization'], isNull);
    await restored.clearSession();
    expect(
      await const FlutterSecureStorage().read(key: 'api_access_token'),
      isNull,
    );
    expect(await (await ApiClient.create()).hasAccessSession(), isFalse);
  });

  test(
    'Bearer response header is saved while cookies remain compatible',
    () async {
      final client = await ApiClient.create();
      client.dio.httpClientAdapter = _Adapter(
        (_) => ResponseBody.fromString(
          jsonEncode({
            'data': {
              'item': {'status': 'authenticated'},
            },
          }),
          200,
          headers: {
            'content-type': ['application/json'],
            'authorization': ['Bearer response-token'],
            'set-cookie': _cookies,
          },
        ),
      );
      await AuthService(
        client,
      ).verifyOtp(email: 'user@example.com', code: '123456');
      RequestOptions? request;
      client.dio.httpClientAdapter = _Adapter((options) {
        request = options;
        return _response();
      });
      await client.dio.get('v1/auth/me');
      expect(request!.headers['Authorization'], 'Bearer response-token');
      expect(
        request!.headers['cookie'],
        contains('identity_access=access-session'),
      );
    },
  );

  test('refresh replaces stale Bearer token before retrying', () async {
    final client = await clientReturning(
      item: {'status': 'authenticated', 'accessToken': 'old-token'},
    );
    await AuthService(
      client,
    ).verifyOtp(email: 'user@example.com', code: '123456');
    int refreshes = 0;
    client.dio.httpClientAdapter = _Adapter((options) {
      if (options.uri.path.endsWith('/auth/refresh')) {
        refreshes++;
        expect(options.headers['Authorization'], isNull);
        expect(
          options.headers['cookie'],
          contains('identity_refresh=refresh-session'),
        );
        return _response(item: {'access_token': 'new-token'});
      }
      if (options.extra['sessionRetried'] == true) {
        expect(options.headers['Authorization'], 'Bearer new-token');
        return _response(item: {'userId': 'user'});
      }
      expect(options.headers['Authorization'], 'Bearer old-token');
      return _response(status: 401);
    });
    await client.dio.get('v1/auth/me');
    expect(refreshes, 1);
    expect(
      await const FlutterSecureStorage().read(key: 'api_access_token'),
      'new-token',
    );
  });

  test(
    'OTP accepts and persists the contract cookies without a token',
    () async {
      final client = await clientReturning();
      final result = await AuthService(
        client,
      ).verifyOtp(email: 'user@example.com', code: '123456');
      expect(result['status'], 'authenticated');
      expect(await client.hasAccessSession(), isTrue);
      expect(
        await const FlutterSecureStorage().read(key: 'api_access_token'),
        isNull,
      );

      final restored = await ApiClient.create();
      final requests = <RequestOptions>[];
      restored.dio.httpClientAdapter = _Adapter((options) {
        requests.add(options);
        return _response();
      });
      await restored.dio.get('v1/auth/me');
      expect(
        requests.last.headers['cookie'],
        contains('identity_access=access-session'),
      );
      expect(
        requests.last.headers['cookie'],
        contains('identity_refresh=refresh-session'),
      );
      expect(requests.last.headers['Authorization'], isNull);
      await restored.dio.get('v1/nova/usage');
      expect(
        requests.last.headers['cookie'],
        isNot(contains('identity_refresh')),
      );
      await restored.dio.get('https://other.example/api');
      expect(requests.last.headers['cookie'], isNull);
      await restored.clearSession();
      expect(await (await ApiClient.create()).hasAccessSession(), isFalse);
    },
  );

  test('registration challenge is not an authenticated session', () async {
    final client = await clientReturning(
      item: {'status': 'registration', 'registrationToken': 'challenge'},
      cookies: null,
    );
    final result = await AuthService(
      client,
    ).verifyOtp(email: 'user@example.com', code: '123456');
    expect(result['registrationToken'], 'challenge');
    expect(await client.hasAccessSession(), isFalse);
  });

  test('authenticated response without session fails explicitly', () async {
    final client = await clientReturning(cookies: null);
    await expectLater(
      AuthService(client).verifyOtp(email: 'user@example.com', code: '123456'),
      throwsFormatException,
    );
  });

  test('registration uses app client and saves cookies', () async {
    final client = await clientReturning();
    Map<dynamic, dynamic>? requestData;
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requestData = options.data as Map;
          handler.next(options);
        },
      ),
    );
    await AuthService(client).register(
      displayName: 'User',
      handle: 'user',
      registrationToken: 'challenge',
      termsAgreed: true,
    );
    expect(requestData?['client'], 'app');
    expect(await client.hasAccessSession(), isTrue);
  });

  test(
    'failed logout clears cookies without refreshing or sending JSON',
    () async {
      final client = await clientReturning();
      await AuthService(
        client,
      ).verifyOtp(email: 'user@example.com', code: '123456');
      final requests = <RequestOptions>[];
      client.dio.httpClientAdapter = _Adapter((options) {
        requests.add(options);
        return _response(status: 401, cookies: null);
      });
      await expectLater(AuthService(client).logout(), throwsException);
      expect(requests, hasLength(1));
      expect(requests.single.data, isNull);
      expect(requests.single.contentType, isNull);
      expect(requests.single.headers['Origin'], 'https://testpray.54ucl.com');
      expect(await client.hasAccessSession(), isFalse);
    },
  );

  test(
    'four simultaneous 401s refresh once and retry with new cookies',
    () async {
      final client = await clientReturning();
      await AuthService(
        client,
      ).verifyOtp(email: 'user@example.com', code: '123456');
      int refreshes = 0;
      int initialRequests = 0;
      int retries = 0;
      final allStarted = Completer<void>();
      client.dio.httpClientAdapter = _Adapter((options) async {
        if (options.uri.path.endsWith('/auth/refresh')) {
          refreshes++;
          expect(options.data, isNull);
          expect(options.contentType, isNull);
          await allStarted.future;
          return _response(
            cookies: [
              'identity_access=new-session; Path=/; Max-Age=900; HttpOnly; Secure',
            ],
          );
        }
        if (options.extra['sessionRetried'] == true) {
          retries++;
          expect(
            options.headers['cookie'],
            contains('identity_access=new-session'),
          );
          return _response(item: {'userId': 'user'});
        }
        initialRequests++;
        if (initialRequests == 4) allStarted.complete();
        return _response(status: 401, cookies: null);
      });
      await Future.wait(List.generate(4, (_) => AuthService(client).getMe()));
      expect(refreshes, 1);
      expect(retries, 4);
    },
  );

  test('failed refresh clears session and reports unauthenticated', () async {
    final client = await clientReturning();
    await AuthService(
      client,
    ).verifyOtp(email: 'user@example.com', code: '123456');
    int requests = 0;
    client.dio.httpClientAdapter = _Adapter((_) {
      requests++;
      return _response(status: 401, cookies: null);
    });
    await expectLater(
      AuthService(client).getMe(),
      throwsA(isA<UnauthenticatedException>()),
    );
    expect(requests, 2);
    expect(await client.hasAccessSession(), isFalse);
  });

  test('OTP 401 does not trigger refresh', () async {
    final client = await clientReturning(status: 401, cookies: null);
    int requests = 0;
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests++;
          handler.next(options);
        },
      ),
    );
    await expectLater(
      AuthService(client).verifyOtp(email: 'user@example.com', code: '123456'),
      throwsException,
    );
    expect(requests, 1);
  });
}
