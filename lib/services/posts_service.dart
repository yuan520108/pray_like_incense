import 'package:dio/dio.dart';

import '../models/prayer_post.dart';
export '../models/prayer_post.dart';

abstract interface class PostsRepository {
  Future<PrayerPost> getPost(String postId);
  Future<PostFeedPage> getFeed({
    String scope = 'all',
    String? category,
    String? cursor,
    int pageSize = 25,
  });

  Future<PrayerPost> createPost({
    required String content,
    String? title,
    required String category,
    required String privacy,
  });

  Future<PrayerPost> updatePost({
    required String postId,
    required String? title,
    required String content,
  });

  Future<AmenResult> toggleAmen({
    required String targetId,
    required String targetType,
  });

  Future<PostComment> createComment({
    required String postId,
    required String content,
  });

  Future<CommentFeedPage> getComments({
    required String postId,
    String? cursor,
    int pageSize = 25,
  });
}

class PostsService implements PostsRepository {
  final Dio _dio;

  @override
  Future<PrayerPost> getPost(String postId) async {
    try {
      final response = await _dio.get(
        'v1/posts/${Uri.encodeComponent(postId)}',
      );
      final body = _asMap(response.data, 'post response');
      final data = _asMap(body['data'], 'post response data');
      return PrayerPost.fromJson(_asMap(data['item'], 'post response item'));
    } on DioException catch (error) {
      throw _apiError('Failed to load post', error);
    }
  }

  PostsService(this._dio);

  @override
  Future<PostFeedPage> getFeed({
    String scope = 'all',
    String? category,
    String? cursor,
    int pageSize = 25,
  }) async {
    final request = <String, dynamic>{
      'scope': scope,
      'mode': 'latest',
      'pageSize': pageSize,
    };
    if (category != null && category.isNotEmpty) {
      request['category'] = category;
    }
    if (cursor != null && cursor.isNotEmpty) {
      request['cursor'] = cursor;
    }

    try {
      final response = await _dio.post('v1/posts/feed', data: request);
      return PostFeedPage.fromJson(_asMap(response.data, 'post feed response'));
    } on DioException catch (error) {
      throw _apiError('Failed to load posts', error);
    }
  }

  @override
  Future<PrayerPost> createPost({
    required String content,
    String? title,
    required String category,
    required String privacy,
  }) async {
    final request = <String, dynamic>{
      'content': content,
      'category': category,
      'privacy': privacy,
    };
    if (title != null && title.isNotEmpty) {
      request['title'] = title;
    }

    try {
      final response = await _dio.post('v1/posts', data: request);
      final body = _asMap(response.data, 'create post response');
      final data = _asMap(body['data'], 'create post response data');
      return PrayerPost.fromJson(
        _asMap(data['item'], 'create post response item'),
      );
    } on DioException catch (error) {
      throw _apiError('Failed to publish post', error);
    }
  }

  @override
  Future<PrayerPost> updatePost({
    required String postId,
    required String? title,
    required String content,
  }) async {
    try {
      final response = await _dio.put(
        'v1/posts/$postId',
        data: {'title': title, 'content': content},
      );
      final body = _asMap(response.data, 'edit post response');
      final data = _asMap(body['data'], 'edit post response data');
      return PrayerPost.fromJson(
        _asMap(data['item'], 'edit post response item'),
      );
    } on DioException catch (error) {
      throw _apiError('Failed to edit post', error);
    }
  }

  @override
  Future<AmenResult> toggleAmen({
    required String targetId,
    required String targetType,
  }) async {
    try {
      final response = await _dio.post(
        'v1/posts/amen',
        data: {'targetId': targetId, 'targetType': targetType},
      );
      final body = _asMap(response.data, 'Amen response');
      final data = _asMap(body['data'], 'Amen response data');
      return AmenResult.fromJson(_asMap(data['item'], 'Amen response item'));
    } on DioException catch (error) {
      throw _apiError('Failed to update Amen status', error);
    }
  }

  @override
  Future<PostComment> createComment({
    required String postId,
    required String content,
  }) async {
    try {
      final response = await _dio.post(
        'v1/posts/$postId/comments',
        data: {'content': content},
      );
      final body = _asMap(response.data, 'comment response');
      final data = _asMap(body['data'], 'comment response data');
      return PostComment.fromJson(
        _asMap(data['item'], 'comment response item'),
      );
    } on DioException catch (error) {
      throw _apiError('Failed to send comment', error);
    }
  }

  @override
  Future<CommentFeedPage> getComments({
    required String postId,
    String? cursor,
    int pageSize = 25,
  }) async {
    final request = <String, dynamic>{'pageSize': pageSize};
    if (cursor != null && cursor.isNotEmpty) {
      request['cursor'] = cursor;
    }

    try {
      final response = await _dio.post(
        'v1/posts/$postId/comments/query',
        data: request,
      );
      return CommentFeedPage.fromJson(
        _asMap(response.data, 'comment list response'),
      );
    } on DioException catch (error) {
      throw _apiError('Failed to load comments', error);
    }
  }

  Exception _apiError(String action, DioException error) {
    final response = error.response;
    final body = response?.data;
    if (body is Map && body['message'] is String) {
      return Exception('$action: ${body['message']}');
    }
    if (response?.statusCode != null) {
      return Exception('$action (HTTP ${response!.statusCode})');
    }
    return Exception('$action: ${error.message ?? error.type.name}');
  }
}

class PostFeedPage {
  final List<PrayerPost> items;
  final String? nextCursor;

  const PostFeedPage({required this.items, required this.nextCursor});

  factory PostFeedPage.fromJson(Map<String, dynamic> json) {
    final data = _asMap(json['data'], 'post feed response data');
    final rawItems = data['items'];
    if (rawItems is! List) {
      throw const FormatException(
        'Post feed response data.items must be a list.',
      );
    }

    final rawCursor = data['nextCursor'];
    if (rawCursor != null && rawCursor is! String) {
      throw const FormatException(
        'Post feed response data.nextCursor has an invalid format.',
      );
    }

    return PostFeedPage(
      items: rawItems
          .map((item) => PrayerPost.fromJson(_asMap(item, 'post feed item')))
          .toList(growable: false),
      nextCursor: rawCursor as String?,
    );
  }
}

class AmenResult {
  final int amenCount;
  final bool amened;

  const AmenResult({required this.amenCount, required this.amened});

  factory AmenResult.fromJson(Map<String, dynamic> json) {
    return AmenResult(
      amenCount: _requiredInt(json, 'amenCount'),
      amened: _requiredBool(json, 'amened'),
    );
  }
}

class PostComment {
  final String commentId;
  final String postId;
  final String userId;
  final String content;
  final DateTime createdAt;
  final Map<String, dynamic>? author;
  final int amenCount;
  final bool amened;

  const PostComment({
    required this.commentId,
    required this.postId,
    required this.userId,
    required this.content,
    required this.createdAt,
    required this.author,
    required this.amenCount,
    required this.amened,
  });

  factory PostComment.fromJson(Map<String, dynamic> json) {
    final rawAuthor = json['author'];
    if (rawAuthor != null && rawAuthor is! Map) {
      throw const FormatException('Comment author has an invalid format.');
    }

    return PostComment(
      commentId: _requiredString(json, 'commentId'),
      postId: _requiredString(json, 'postId'),
      userId: _requiredString(json, 'userId'),
      content: _requiredString(json, 'content'),
      createdAt: _requiredDateTime(json, 'createdAt'),
      author: rawAuthor == null ? null : Map<String, dynamic>.from(rawAuthor),
      amenCount: _requiredInt(json, 'amenCount'),
      amened: _requiredBool(json, 'amened'),
    );
  }
}

class CommentFeedPage {
  final List<PostComment> items;
  final String? nextCursor;

  const CommentFeedPage({required this.items, required this.nextCursor});

  factory CommentFeedPage.fromJson(Map<String, dynamic> json) {
    final data = _asMap(json['data'], 'comment list response data');
    final rawItems = data['items'];
    final rawCursor = data['nextCursor'];
    if (rawItems is! List) {
      throw const FormatException(
        'Comment list response data.items must be a list.',
      );
    }
    if (rawCursor != null && rawCursor is! String) {
      throw const FormatException(
        'Comment list response data.nextCursor has an invalid format.',
      );
    }

    return CommentFeedPage(
      items: rawItems
          .map(
            (item) => PostComment.fromJson(_asMap(item, 'comment list item')),
          )
          .toList(growable: false),
      nextCursor: rawCursor as String?,
    );
  }
}

Map<String, dynamic> _asMap(dynamic value, String field) {
  if (value is! Map) {
    throw FormatException('$field must be an object.');
  }
  return Map<String, dynamic>.from(value);
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String) {
    throw FormatException('Post field $key has an invalid format.');
  }
  return value;
}

DateTime _requiredDateTime(Map<String, dynamic> json, String key) {
  final value = _requiredString(json, key);
  final parsed = DateTime.tryParse(value);
  if (parsed == null) {
    throw FormatException('Field $key date has an invalid format.');
  }
  return parsed;
}

int _requiredInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! int) {
    throw FormatException('Post field $key has an invalid format.');
  }
  return value;
}

bool _requiredBool(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! bool) {
    throw FormatException('Post field $key has an invalid format.');
  }
  return value;
}
