import 'package:dio/dio.dart';

class NovaService {
  final Dio _dio;

  NovaService(this._dio);

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Object? data,
  }) async {
    try {
      final response = await _dio.request(
        'v1/nova/$path',
        data: data,
        options: Options(method: method),
      );
      if (response.statusCode == 204) return {};
      final body = _map(response.data);
      if (body['status'] != 'success') {
        throw NovaException(
          body['message']?.toString() ?? 'Nova request failed.',
        );
      }
      return body;
    } on DioException catch (error) {
      final body = error.response?.data;
      final code = body is Map
          ? (body['errorCode'] ??
                    body['code'] ??
                    (body['error'] is Map ? body['error']['code'] : null))
                ?.toString()
          : null;
      throw NovaException(
        body is Map && body['message'] is String
            ? body['message'] as String
            : 'Unable to reach Nova. Please try again.',
        code: code,
      );
    }
  }

  Future<NovaUsage> getUsage() async {
    final body = await _request('usage');
    final item = _item(body);
    return NovaUsage(
      used: _integer(item, 'used'),
      limit: _integer(item, 'limit'),
      windowHours: _integer(item, 'windowHours'),
      resetsAt: DateTime.tryParse(item['resetsAt']?.toString() ?? ''),
    );
  }

  Future<NovaSessionPage> getSessions({int page = 1}) async {
    final body = await _request(
      'sessions/query',
      method: 'POST',
      data: {
        'fields': [
          'sessionId',
          'title',
          'preview',
          'createdAt',
          'lastInteractionAt',
          'expired',
          'endedAt',
        ],
        'pagination': {'page': page, 'pageSize': 25},
      },
    );
    final data = _map(body['data']);
    return NovaSessionPage(
      items: (data['items'] as List)
          .map((item) => NovaSession.fromJson(_map(item)))
          .toList(),
      hasNext: _map(body['pagination'])['hasNext'] == true,
    );
  }

  Future<NovaConversation> getSession(String sessionId) async {
    final item = _item(
      await _request('sessions/${Uri.encodeComponent(sessionId)}'),
    );
    return NovaConversation(
      session: NovaSession.fromJson(_map(item['session'])),
      messages: (item['messages'] as List)
          .map((message) => NovaMessage.fromJson(_map(message)))
          .toList(),
    );
  }

  Future<NovaChatReceipt> sendMessage(
    String content, {
    String? sessionId,
  }) async {
    final text = content.trim();
    if (text.isEmpty || text.runes.length > 4000) {
      throw const NovaException(
        'Enter a message between 1 and 4000 characters.',
      );
    }
    final item = _item(
      await _request(
        'chat',
        method: 'POST',
        data: {'content': text, if (sessionId != null) 'sessionId': sessionId},
      ),
    );
    return NovaChatReceipt(
      sessionId: _string(item, 'sessionId'),
      messageId: _string(item, 'assistantMessageId'),
    );
  }

  Future<NovaMessage> getMessage(String sessionId, String messageId) async {
    final item = _item(
      await _request(
        'sessions/${Uri.encodeComponent(sessionId)}/messages/${Uri.encodeComponent(messageId)}',
      ),
    );
    return NovaMessage.fromJson(item);
  }

  Future<NovaSession> endSession(String sessionId) async {
    final item = _item(
      await _request(
        'sessions/${Uri.encodeComponent(sessionId)}/end',
        method: 'POST',
        data: <String, dynamic>{},
      ),
    );
    return NovaSession.fromJson(item);
  }

  Future<void> deleteSession(String sessionId) async {
    await _request(
      'sessions/${Uri.encodeComponent(sessionId)}',
      method: 'DELETE',
    );
  }
}

class NovaException implements Exception {
  final String message;
  final String? code;
  const NovaException(this.message, {this.code});
  @override
  String toString() => message;
}

class NovaUsage {
  final int used;
  final int limit;
  final int windowHours;
  final DateTime? resetsAt;
  const NovaUsage({
    required this.used,
    required this.limit,
    required this.windowHours,
    required this.resetsAt,
  });
  int get remaining => (limit - used).clamp(0, limit < 0 ? 0 : limit);
}

class NovaSession {
  final String id;
  final String title;
  final String preview;
  final bool expired;
  final DateTime? endedAt;
  final DateTime? lastInteractionAt;
  const NovaSession({
    required this.id,
    required this.title,
    required this.preview,
    required this.expired,
    required this.endedAt,
    required this.lastInteractionAt,
  });
  bool get locked => expired || endedAt != null;
  factory NovaSession.fromJson(Map<String, dynamic> item) => NovaSession(
    id: _string(item, 'sessionId'),
    title: item['title']?.toString() ?? 'Untitled chat',
    preview: item['preview']?.toString() ?? '',
    expired: item['expired'] == true,
    endedAt: DateTime.tryParse(item['endedAt']?.toString() ?? ''),
    lastInteractionAt: DateTime.tryParse(
      item['lastInteractionAt']?.toString() ?? '',
    ),
  );
}

class NovaMessage {
  final String id;
  final String role;
  final String content;
  final String status;
  final String? errorCode;
  final DateTime? createdAt;
  const NovaMessage({
    required this.id,
    required this.role,
    required this.content,
    this.status = 'done',
    this.errorCode,
    this.createdAt,
  });
  factory NovaMessage.fromJson(Map<String, dynamic> item) => NovaMessage(
    id: _string(item, 'messageId'),
    role: item['role']?.toString() ?? 'assistant',
    content: item['content']?.toString() ?? '',
    status: _string(item, 'status'),
    errorCode: item['errorCode']?.toString(),
    createdAt: DateTime.tryParse(item['createdAt']?.toString() ?? ''),
  );
  String get displayContent => status == 'failed'
      ? errorCode == 'CAPABILITY_DISABLED'
            ? 'Nova is not enabled on the server yet. Please try again later.'
            : 'Nova could not complete this reply. Please try again later.'
      : content;
}

class NovaChatReceipt {
  final String sessionId;
  final String messageId;
  const NovaChatReceipt({required this.sessionId, required this.messageId});
}

class NovaSessionPage {
  final List<NovaSession> items;
  final bool hasNext;
  const NovaSessionPage({required this.items, required this.hasNext});
}

class NovaConversation {
  final NovaSession session;
  final List<NovaMessage> messages;
  const NovaConversation({required this.session, required this.messages});
}

Map<String, dynamic> _map(Object? value) {
  if (value is! Map) throw const FormatException('Invalid Nova response.');
  return Map<String, dynamic>.from(value);
}

Map<String, dynamic> _item(Map<String, dynamic> body) =>
    _map(_map(body['data'])['item']);
String _string(Map<String, dynamic> item, String key) {
  if (item[key] is! String) throw FormatException('Invalid Nova $key.');
  return item[key] as String;
}

int _integer(Map<String, dynamic> item, String key) {
  if (item[key] is! int) throw FormatException('Invalid Nova $key.');
  return item[key] as int;
}
