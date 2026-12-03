import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import 'package:pray_like_incense/pages/tribe_page.dart';
import 'package:pray_like_incense/home/home_page.dart';
import 'package:pray_like_incense/services/api_client.dart';
import 'package:pray_like_incense/services/auth_service.dart';
import 'package:pray_like_incense/services/media_service.dart';
import 'package:pray_like_incense/services/notifications_service.dart';
import 'package:pray_like_incense/services/posts_service.dart';
import 'package:pray_like_incense/services/witness_service.dart';
import 'package:pray_like_incense/services/ycoin_service.dart';
import 'package:pray_like_incense/services/profile_service.dart';

Dio _dioReturning(
  Map<String, dynamic> Function(RequestOptions request) responseFor,
  void Function(RequestOptions request)? onRequest,
) {
  final dio = Dio(BaseOptions(baseUrl: 'https://testpray.54ucl.com/api/'));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        onRequest?.call(options);
        handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: responseFor(options),
          ),
        );
      },
    ),
  );
  return dio;
}

Map<String, dynamic> _profileResponse({int? tribeCode}) => {
  'data': {
    'item': {
      'avatarUrl': null,
      'displayName': 'Prayer User',
      'handle': 'prayer_user',
      'profileComplete': true,
      'tribeCode': tribeCode,
      'userId': 'user-1',
    },
  },
};

Map<String, dynamic> _tribeJson() => {
  'badge': '🦁',
  'descriptionEn': 'A tribe description.',
  'imageKey': 'judah',
  'nameEn': 'Judah',
  'nameZh': 'Judah',
  'slug': 'judah',
  'tribeCode': 1,
};

void main() {
  testWidgets(
    'home loads the saved profile and refreshes after tribe details',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final directory = await tester.runAsync(
        () => Directory.systemTemp.createTemp('pray_profile_test_'),
      );
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (_) async => directory!.path,
      );
      addTearDown(() async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        );
        await directory!.delete(recursive: true);
      });
      final client = (await tester.runAsync(ApiClient.create))!;
      await tester.runAsync(
        () => client.cookieJar.loadForRequest(Uri.parse(ApiClient.baseUrl)),
      );
      var profileRequests = 0;
      client.dio.interceptors.insert(
        0,
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final body = switch (options.path) {
              'v1/profiles/me' => _profileResponse(
                tribeCode: ++profileRequests >= 3 ? 2 : 1,
              ),
              'v1/tribes/1' => {
                'data': {'item': _tribeJson()},
              },
              'v1/ycoin/balance' => {
                'data': {
                  'item': {'balance': '0.00', 'balanceCents': 0},
                },
              },
              'v1/notifications/unread-count' => {
                'data': {
                  'item': {'unreadCount': 0},
                },
              },
              _ => {
                'data': {'items': [], 'nextCursor': null},
              },
            };
            handler.resolve(
              Response(requestOptions: options, statusCode: 200, data: body),
            );
          },
        ),
      );
      final user = <String, dynamic>{
        'id': 'user-1',
        'displayName': 'User',
        'tribe': 12,
      };
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            user: user,
            apiClient: client,
            authService: AuthService(client),
            yCoinService: YCoinService(client.dio),
            witnessService: WitnessService(client.dio),
            mediaService: MediaService(client.dio),
            notificationsService: NotificationsService(client.dio),
            postsRepository: PostsService(client.dio),
            onLogout: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('JUDAH'), findsOneWidget);
      expect(find.text('NOT TRIBE'), findsNothing);
      expect(user['tribe'], 1);
      await tester.tap(find.text('JUDAH'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('REUBEN'), findsOneWidget);
      expect(user['tribeCode'], 2);
      expect(profileRequests, 3);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('confirmed tribe selection returns the saved code', (
    tester,
  ) async {
    int? savedCode;
    final service = ProfileService(
      _dioReturning(
        (options) => options.method == 'POST'
            ? _profileResponse(tribeCode: 1)
            : {
                'data': {
                  'items': [_tribeJson()],
                },
              },
        null,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                savedCode = await Navigator.of(context).push<int>(
                  MaterialPageRoute(
                    builder: (_) => TribePage(
                      selectedTribeCode: null,
                      profileService: service,
                    ),
                  ),
                );
              },
              child: const Text('Open tribe'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open tribe'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('12 Tribes Introduction').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('12 Tribes List'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Judah'));
    await tester.pump();
    await tester.tap(find.text('CONTINUE'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agree'));
    await tester.pumpAndSettle();
    expect(savedCode, 1);
    expect(find.text('Open tribe'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
    'already selected reloads the saved tribe instead of the requested one',
    () async {
      final requests = <String>[];
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options.path);
            if (options.method == 'POST') {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.badResponse,
                  response: Response(
                    requestOptions: options,
                    statusCode: 409,
                    data: {
                      'message':
                          '\u90e8\u843d\u5df2\u7d93\u9078\u5b9a,\u4e0d\u80fd\u518d\u66f4\u6539',
                    },
                  ),
                ),
              );
            } else {
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: _profileResponse(tribeCode: 1),
                ),
              );
            }
          },
        ),
      );
      expect((await ProfileService(dio).updateTribe(2)).tribeCode, 1);
      expect(requests, ['v1/profiles/me/tribe', 'v1/profiles/me']);
    },
  );

  test('profile distinguishes missing tribeCode from explicit null', () {
    final item = <String, dynamic>{'userId': 'user-1', 'displayName': 'User'};
    expect(() => ProfileInfo.fromJson(item), throwsFormatException);
    item['tribeCode'] = null;
    expect(ProfileInfo.fromJson(item).tribeCode, isNull);
    item['tribeCode'] = '1';
    expect(() => ProfileInfo.fromJson(item), throwsFormatException);
  });

  test(
    'avatar upload saves the uploaded media id through the JSON endpoint',
    () async {
      RequestOptions? request;
      final requests = <RequestOptions>[];
      final service = ProfileService(
        _dioReturning(
          (options) => options.path == 'v1/media/images'
              ? {
                  'data': {
                    'item': {
                      'mediaId': 'avatar-1',
                      'url': '/uploads/avatar.png',
                      'thumbnailUrl': null,
                      'byteSize': 3,
                      'width': 1,
                      'height': 1,
                    },
                  },
                }
              : {
                  'data': {
                    'item': {'avatarUrl': '/uploads/avatar.png'},
                  },
                },
          (options) {
            requests.add(options);
            request = options;
          },
        ),
      );
      final url = await service.uploadAvatar(
        XFile.fromData(Uint8List.fromList([1, 2, 3])),
      );
      expect(requests.length, 2);
      expect(requests.first.path, 'v1/media/images');
      expect(requests.first.data['purpose'], 'avatar');
      expect(request!.path, 'v1/profiles/me/avatar');
      expect(request!.method, 'PUT');
      expect(request!.contentType, 'application/json');
      expect(request!.data, {'mediaId': 'avatar-1'});
      expect(url, '/uploads/avatar.png');
    },
  );

  test('avatar upload rejects a missing saved URL', () async {
    final service = ProfileService(
      _dioReturning(
        (request) => request.path == 'v1/media/images'
            ? {
                'data': {
                  'item': {
                    'mediaId': 'avatar-1',
                    'url': '/uploads/avatar.png',
                    'thumbnailUrl': null,
                    'byteSize': 1,
                    'width': 1,
                    'height': 1,
                  },
                },
              }
            : {},
        null,
      ),
    );
    await expectLater(
      service.uploadAvatar(XFile.fromData(Uint8List.fromList([1]))),
      throwsFormatException,
    );
  });

  testWidgets('tribe introduction expands and selection fits a narrow phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = ProfileService(
      _dioReturning(
        (_) => {
          'data': {
            'items': [_tribeJson()],
          },
        },
        null,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: TribePage(selectedTribeCode: null, profileService: service),
      ),
    );
    await tester.tap(find.text('12 Tribes Introduction').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ExpansionTile));
    await tester.pumpAndSettle();
    expect(find.text('A tribe description.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('12 Tribes List'));
    await tester.pumpAndSettle();
    expect(find.text('Judah'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('profile reads documented current-profile route', () async {
    RequestOptions? request;
    final service = ProfileService(
      _dioReturning(
        (_) => _profileResponse(tribeCode: 1),
        (options) => request = options,
      ),
    );

    final profile = await service.getMyProfile();

    expect(request!.method, 'GET');
    expect(request!.path, 'v1/profiles/me');
    expect(profile.userId, 'user-1');
    expect(profile.tribeCode, 1);
  });

  test('tribe selection posts the documented tribe code', () async {
    RequestOptions? request;
    final service = ProfileService(
      _dioReturning(
        (_) => _profileResponse(tribeCode: 1),
        (options) => request = options,
      ),
    );

    final profile = await service.updateTribe(1);

    expect(request!.method, 'POST');
    expect(request!.path, 'v1/profiles/me/tribe');
    expect(request!.data, {'tribeCode': 1});
    expect(profile.tribeCode, 1);
  });

  test('tribe list parses the documented items response', () async {
    RequestOptions? request;
    final service = ProfileService(
      _dioReturning(
        (_) => {
          'data': {
            'items': [_tribeJson()],
          },
        },
        (options) => request = options,
      ),
    );

    final tribes = await service.getTribes();

    expect(request!.method, 'GET');
    expect(request!.path, 'v1/tribes');
    expect(tribes.single.nameEn, 'Judah');
    expect(tribes.single.descriptionEn, 'A tribe description.');
  });

  test('tribe detail reads the documented code route', () async {
    RequestOptions? request;
    final service = ProfileService(
      _dioReturning(
        (_) => {
          'data': {'item': _tribeJson()},
        },
        (options) => request = options,
      ),
    );

    final tribe = await service.getTribe(1);

    expect(request!.method, 'GET');
    expect(request!.path, 'v1/tribes/1');
    expect(tribe.nameEn, 'Judah');
  });
}
