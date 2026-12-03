import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pray_like_incense/services/activities_service.dart';

Map<String, dynamic> _activity({
  int tribe = 1,
  String? published = '2026-12-01T10:00:00+00:00',
}) => {
  'tribeActivityId': 'activity-1',
  'tribeCode': tribe,
  'title': 'Prayer meeting',
  'location': 'Church',
  'eventDate': '2026-12-25',
  'eventClock': '19:30',
  'description': 'Join us',
  'status': 'published',
  'publishedAt': published,
  'creator': null,
  'coverImageUrl': null,
  'imageUrls': <String>[],
};

void main() {
  test(
    'activity query skips other tribes and drafts and keeps backend page',
    () async {
      final requests = <RequestOptions>[];
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests.add(request);
            final page = request.data['pagination']['page'];
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                data: {
                  'status': 'success',
                  'data': {
                    'items': page == 1
                        ? [_activity(tribe: 2), _activity(published: null)]
                        : [_activity()],
                  },
                  'pagination': {'hasNext': page == 1},
                },
              ),
            );
          },
        ),
      );
      final result = await ActivitiesService(dio).getPage(tribeCode: 1);
      expect(requests.length, 2);
      expect(result.page, 2);
      expect(result.items.single.title, 'Prayer meeting');
      expect(result.hasNext, isFalse);
      expect(requests.first.data['fields'], isNot(contains('creator')));
    },
  );
  test(
    'create uses new contract media IDs without legacy tribe or participant fields',
    () async {
      RequestOptions? sent;
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            sent = request;
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 201,
                data: {
                  'status': 'success',
                  'data': {'item': _activity()},
                },
              ),
            );
          },
        ),
      );
      await ActivitiesService(dio).create(
        title: ' Prayer meeting ',
        location: 'Church',
        eventDate: '2026-12-25',
        eventClock: '19:30',
        coverMediaId: 'cover-1',
        mediaIds: ['image-1'],
      );
      expect(sent!.path, 'v1/activities');
      expect(sent!.data, {
        'title': 'Prayer meeting',
        'location': 'Church',
        'eventDate': '2026-12-25',
        'eventClock': '19:30',
        'coverMediaId': 'cover-1',
        'mediaIds': ['cover-1', 'image-1'],
      });
      await ActivitiesService(dio).create(
        title: 'Prayer meeting',
        location: 'Church',
        eventDate: '2026-12-25',
        eventClock: '19:30',
        coverMediaId: 'cover-1',
      );
      expect(sent!.data['mediaIds'], ['cover-1']);
      await ActivitiesService(dio).create(
        title: 'Prayer meeting',
        location: 'Church',
        eventDate: '2026-12-25',
        eventClock: '19:30',
        coverMediaId: 'cover-1',
        mediaIds: ['cover-1', 'image-1'],
      );
      expect(sent!.data['mediaIds'], ['cover-1', 'image-1']);
    },
  );
}
