import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:pray_like_incense/services/friends_service.dart';

Dio _dioReturning(
  Map<String, dynamic> Function(RequestOptions request) responseFor,
  void Function(RequestOptions request)? onRequest,
) {
  final dio = Dio(BaseOptions(baseUrl: 'https://yuan.54ucl.com/api/'));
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

void main() {
  test('friend search sends documented query and parses relation', () async {
    RequestOptions? request;
    final service = FriendsService(
      _dioReturning(
        (_) => {
          'status': 'success',
          'data': {
            'items': [
              {
                'userId': 'user-2',
                'displayName': 'Friend',
                'handle': 'friend',
                'avatarUrl': null,
                'tribeCode': 1,
                'relation': 'none',
              },
            ],
          },
        },
        (options) => request = options,
      ),
    );

    final results = await service.searchUsers(query: 'friend');

    expect(request!.method, 'POST');
    expect(request!.path, 'v1/friends/search');
    expect(request!.data, {'query': 'friend', 'size': 20});
    expect(results.single.userId, 'user-2');
    expect(results.single.relation, 'none');
  });

  test('friend list uses documented query endpoint', () async {
    RequestOptions? request;
    final service = FriendsService(
      _dioReturning(
        (_) => {
          'status': 'success',
          'data': {
            'items': [
              {
                'userId': 'user-2',
                'displayName': 'Friend',
                'handle': 'friend',
                'avatarUrl': null,
                'tribeCode': 1,
                'friendSince': '2026-10-22T10:00:00+00:00',
                'friendshipId': 'friendship-1',
              },
            ],
          },
        },
        (options) => request = options,
      ),
    );

    final friends = await service.getFriends();

    expect(request!.method, 'POST');
    expect(request!.path, 'v1/friends/query');
    expect(request!.data['fields'], contains('friendSince'));
    expect(friends.single.friendSince, '2026-10-22T10:00:00+00:00');
  });

  test('pending invitations use documented query endpoint', () async {
    RequestOptions? request;
    final service = FriendsService(
      _dioReturning(
        (_) => {
          'status': 'success',
          'data': {
            'items': [
              {
                'invitationId': 'invitation-1',
                'userId': 'user-2',
                'displayName': 'Friend',
                'handle': 'friend',
                'avatarUrl': null,
                'incoming': true,
                'message': 'Please add me',
              },
            ],
          },
        },
        (options) => request = options,
      ),
    );

    final invitations = await service.getInvitations();

    expect(request!.method, 'POST');
    expect(request!.path, 'v1/friends/invitations/query');
    expect(invitations.single.incoming, isTrue);
  });

  test('friend invitation response sends accept boolean', () async {
    RequestOptions? request;
    final service = FriendsService(
      _dioReturning(
        (_) => {
          'status': 'success',
          'data': {
            'item': {
              'invitationId': 'invitation-1',
              'status': 'accepted',
              'requesterUserId': 'user-1',
              'targetUserId': 'user-2',
            },
          },
        },
        (options) => request = options,
      ),
    );

    await service.respondToInvitation(
      invitationId: 'invitation-1',
      accept: true,
    );

    expect(request!.method, 'POST');
    expect(request!.path, 'v1/friends/invitations/invitation-1/respond');
    expect(request!.data, {'accept': true});
  });

  test('cancel invitation uses documented delete endpoint', () async {
    RequestOptions? request;
    final service = FriendsService(
      _dioReturning(
        (_) => {'status': 'success'},
        (options) => request = options,
      ),
    );

    await service.cancelInvitation('invitation-1');

    expect(request!.method, 'DELETE');
    expect(request!.path, 'v1/friends/invitations/invitation-1');
  });

  test('remove friend uses documented delete endpoint', () async {
    RequestOptions? request;
    final service = FriendsService(
      _dioReturning(
        (_) => {'status': 'success'},
        (options) => request = options,
      ),
    );

    await service.removeFriend('user-2');

    expect(request!.method, 'DELETE');
    expect(request!.path, 'v1/friends/user-2');
  });

  test('friend invitations send target id and parse accepted state', () async {
    RequestOptions? request;
    final service = FriendsService(
      _dioReturning(
        (_) => {
          'status': 'success',
          'data': {
            'item': {'alreadyFriends': false, 'autoAccepted': false},
          },
        },
        (options) => request = options,
      ),
    );

    final result = await service.sendInvitation(targetUserId: 'user-2');

    expect(request!.method, 'POST');
    expect(request!.path, 'v1/friends/invitations');
    expect(request!.data, {'targetUserId': 'user-2'});
    expect(result.alreadyFriends, isFalse);
    expect(result.autoAccepted, isFalse);
  });
}
