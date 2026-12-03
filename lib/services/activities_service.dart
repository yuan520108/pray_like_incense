import 'package:dio/dio.dart';
import 'posts_service.dart' show PrayerPostAuthor;

class ActivitiesService {
  final Dio _dio;
  ActivitiesService(this._dio);

  Future<Map<String, dynamic>> _request(String path, {Object? data}) async {
    try {
      final response = data == null
          ? await _dio.get('v1/activities/$path')
          : await _dio.post(
              path.isEmpty ? 'v1/activities' : 'v1/activities/$path',
              data: data,
            );
      final body = _map(response.data);
      if (body['status'] != 'success') {
        throw Exception(body['message'] ?? 'Activity request failed');
      }
      return body;
    } on DioException catch (error) {
      final body = error.response?.data;
      throw Exception(
        body is Map
            ? body['message'] ?? 'Activity request failed'
            : 'Unable to connect. Please try again.',
      );
    }
  }

  Future<ActivityPage> getPage({required int tribeCode, int page = 1}) async {
    var current = page;
    while (true) {
      final body = await _request(
        'query',
        data: {
          'fields': [
            'tribeActivityId',
            'tribeCode',
            'title',
            'location',
            'eventDate',
            'eventClock',
            'createdAt',
            'publishedAt',
            'status',
          ],
          'pagination': {'page': current, 'pageSize': 20},
        },
      );
      final items = (_map(body['data'])['items'] as List)
          .map((item) => TribeActivity.fromJson(_map(item)))
          .where(
            (item) => item.tribeCode == tribeCode && item.publishedAt != null,
          )
          .toList();
      final hasNext = _map(body['pagination'])['hasNext'] == true;
      if (items.isNotEmpty || !hasNext) {
        return ActivityPage(items: items, page: current, hasNext: hasNext);
      }
      current++;
    }
  }

  Future<TribeActivity> getActivity(String id) async => TribeActivity.fromJson(
    _map(_map((await _request(Uri.encodeComponent(id)))['data'])['item']),
  );

  Future<TribeActivity> create({
    required String title,
    required String location,
    required String eventDate,
    required String eventClock,
    String? description,
    String? coverMediaId,
    List<String> mediaIds = const [],
  }) async {
    final allMediaIds = <String>{
      if (coverMediaId != null) coverMediaId,
      ...mediaIds,
    }.toList();
    final body = await _request(
      '',
      data: {
        'title': title.trim(),
        'location': location.trim(),
        'eventDate': eventDate,
        'eventClock': eventClock,
        if (description != null && description.trim().isNotEmpty)
          'description': description.trim(),
        'coverMediaId': ?coverMediaId,
        if (allMediaIds.isNotEmpty) 'mediaIds': allMediaIds,
      },
    );
    return TribeActivity.fromJson(_map(_map(body['data'])['item']));
  }
}

class ActivityPage {
  final List<TribeActivity> items;
  final int page;
  final bool hasNext;
  const ActivityPage({
    required this.items,
    required this.page,
    required this.hasNext,
  });
}

class TribeActivity {
  final String id;
  final int tribeCode;
  final String title;
  final String location;
  final String eventDate;
  final String eventClock;
  final String? description;
  final String status;
  final DateTime? publishedAt;
  final PrayerPostAuthor? creator;
  final String? coverImageUrl;
  final List<String> imageUrls;
  const TribeActivity({
    required this.id,
    required this.tribeCode,
    required this.title,
    required this.location,
    required this.eventDate,
    required this.eventClock,
    required this.description,
    required this.status,
    required this.publishedAt,
    required this.creator,
    required this.coverImageUrl,
    required this.imageUrls,
  });
  factory TribeActivity.fromJson(Map<String, dynamic> json) => TribeActivity(
    id: json['tribeActivityId'] as String,
    tribeCode: json['tribeCode'] as int,
    title: json['title'] as String,
    location: json['location'] as String,
    eventDate: json['eventDate'] as String,
    eventClock: json['eventClock'] as String,
    description: json['description'] as String?,
    status: json['status'] as String,
    publishedAt: DateTime.tryParse(json['publishedAt']?.toString() ?? ''),
    creator: json['creator'] == null
        ? null
        : PrayerPostAuthor.fromJson(_map(json['creator'])),
    coverImageUrl: json['coverImageUrl'] as String?,
    imageUrls: (json['imageUrls'] as List).cast<String>(),
  );
}

Map<String, dynamic> _map(Object? value) {
  if (value is! Map) throw const FormatException('Invalid activity response.');
  return Map<String, dynamic>.from(value);
}
