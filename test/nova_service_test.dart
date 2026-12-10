import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pray_like_incense/services/nova_service.dart';

void main() {
  test('message createdAt is optional and only parses real timestamps', () {
    final json = <String, dynamic>{
      'messageId': 'm',
      'role': 'assistant',
      'content': 'Hello',
      'status': 'done',
    };
    expect(NovaMessage.fromJson(json).createdAt, isNull);
    expect(
      NovaMessage.fromJson({...json, 'createdAt': 'invalid'}).createdAt,
      isNull,
    );
    expect(
      NovaMessage.fromJson({
        ...json,
        'createdAt': '2026-12-10T10:30:00Z',
      }).createdAt,
      DateTime.utc(2026, 12, 10, 10, 30),
    );
  });
  late Dio dio;
  late NovaService service;
  late List<RequestOptions> requests;
  setUp(() {
    requests = [];
    dio = Dio(BaseOptions(baseUrl: 'https://testpray.54ucl.com/api/'));
    service = NovaService(dio);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request);
          Object? data;
          if (request.path.endsWith('/chat')) {
            data = {
              'sessionId': 'session-1',
              'assistantMessageId': 'message-1',
              'status': 'pending',
            };
          } else if (request.path.contains('/messages/')) {
            data = {
              'messageId': 'message-1',
              'content': null,
              'status': 'failed',
              'errorCode': 'CAPABILITY_DISABLED',
            };
          } else if (request.path.endsWith('/usage')) {
            data = {
              'used': 2,
              'limit': 10,
              'windowHours': 24,
              'resetsAt': null,
            };
          } else {
            data = {
              'sessionId': 'session-1',
              'expired': true,
              'endedAt': '2026-11-30T10:00:00+00:00',
            };
          }
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: request.method == 'DELETE' ? 204 : 200,
              data: {
                'status': 'success',
                'data': {'item': data},
              },
            ),
          );
        },
      ),
    );
  });
  test(
    'chat uses v1 content and sessionId, then reads asynchronous result',
    () async {
      final receipt = await service.sendMessage(
        ' Prayer ',
        sessionId: 'session-1',
      );
      final message = await service.getMessage(
        receipt.sessionId,
        receipt.messageId,
      );
      expect(requests.first.path, 'v1/nova/chat');
      expect(requests.first.data, {
        'content': 'Prayer',
        'sessionId': 'session-1',
      });
      expect(
        requests.last.path,
        'v1/nova/sessions/session-1/messages/message-1',
      );
      expect(message.status, 'failed');
      expect(message.displayContent, contains('not enabled'));
    },
  );
  test('new chat omits sessionId and rejects invalid content', () async {
    await service.sendMessage('Hello');
    expect(requests.single.data, {'content': 'Hello'});
    await expectLater(service.sendMessage(' '), throwsA(isA<NovaException>()));
    await expectLater(
      service.sendMessage('a' * 4001),
      throwsA(isA<NovaException>()),
    );
    expect(requests.length, 1);
  });
  test('usage comes from data.item without resetting local quota', () async {
    final usage = await service.getUsage();
    expect(usage.used, 2);
    expect(usage.remaining, 8);
    expect(usage.windowHours, 24);
    expect(usage.resetsAt, isNull);
  });
  test('end uses valid JSON and delete accepts empty 204 response', () async {
    final session = await service.endSession('session-1');
    await service.deleteSession('session-1');
    expect(session.locked, isTrue);
    expect(requests.first.data, isEmpty);
    expect(requests.last.method, 'DELETE');
    expect(requests.last.data, isNull);
  });

  test(
    'history requests all display fields and parses pagination and details',
    () async {
      final historyRequests = <RequestOptions>[];
      final historyDio = Dio(
        BaseOptions(baseUrl: 'https://testpray.54ucl.com/api/'),
      );
      final session = {
        'sessionId': 'session-2',
        'title': 'Family prayer',
        'preview': 'Please pray',
        'expired': false,
        'endedAt': null,
        'lastInteractionAt': '2026-11-30T10:00:00+00:00',
      };
      historyDio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            historyRequests.add(request);
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                data: {
                  'status': 'success',
                  'data': request.path.endsWith('/query')
                      ? {
                          'items': [session],
                        }
                      : {
                          'item': {
                            'session': session,
                            'messages': [
                              {
                                'messageId': 'message-2',
                                'role': 'user',
                                'content': 'Please pray',
                                'status': 'done',
                                'errorCode': null,
                              },
                            ],
                          },
                        },
                  'pagination': {'hasNext': true},
                },
              ),
            );
          },
        ),
      );
      final historyService = NovaService(historyDio);
      final page = await historyService.getSessions(page: 2);
      final detail = await historyService.getSession('session-2');
      expect(historyRequests.first.path, 'v1/nova/sessions/query');
      expect(historyRequests.first.data['pagination'], {
        'page': 2,
        'pageSize': 25,
      });
      expect(
        historyRequests.first.data['fields'],
        containsAll(['sessionId', 'title', 'expired', 'endedAt']),
      );
      expect(page.hasNext, isTrue);
      expect(page.items.single.title, 'Family prayer');
      expect(detail.session.locked, isFalse);
      expect(detail.messages.single.role, 'user');
      expect(detail.messages.single.content, 'Please pray');
    },
  );

  test('quota rejection preserves backend code and message', () async {
    final errorDio = Dio(
      BaseOptions(baseUrl: 'https://testpray.54ucl.com/api/'),
    );
    errorDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          handler.reject(
            DioException(
              requestOptions: request,
              response: Response(
                requestOptions: request,
                statusCode: 422,
                data: {
                  'code': 'AI_QUOTA_EXCEEDED',
                  'message': 'Usage limit reached',
                },
              ),
            ),
          );
        },
      ),
    );
    await expectLater(
      NovaService(errorDio).sendMessage('Hello'),
      throwsA(
        isA<NovaException>()
            .having((error) => error.code, 'code', 'AI_QUOTA_EXCEEDED')
            .having((error) => error.message, 'message', 'Usage limit reached'),
      ),
    );
  });
}
