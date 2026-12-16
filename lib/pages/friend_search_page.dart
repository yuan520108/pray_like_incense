import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../services/api_client.dart';
import '../services/friends_service.dart';

class FriendSearchPage extends StatefulWidget {
  final FriendsService friendsService;
  final bool friendsOnly;
  final VoidCallback? onAddFriend;

  const FriendSearchPage({
    super.key,
    required this.friendsService,
    this.friendsOnly = true,
    this.onAddFriend,
  });

  @override
  State<FriendSearchPage> createState() => _FriendSearchPageState();
}

class _FriendSearchPageState extends State<FriendSearchPage> {
  final TextEditingController _queryController = TextEditingController();
  final List<FriendSearchResult> _friends = [];
  final List<FriendSearchResult> _results = [];
  final List<FriendInvitation> _invitations = [];
  final Set<String> _removingFriends = {};
  final Set<String> _respondingInvitations = {};
  final Set<String> _sendingInvitations = {};
  bool _isLoadingLists = false;
  bool _isSearching = false;
  bool _hasSearched = false;
  String? _listError;
  String? _searchError;

  @override
  void initState() {
    super.initState();
    _loadLists();
  }

  Future<void> _loadLists() async {
    if (_isLoadingLists) return;
    setState(() {
      _isLoadingLists = true;
      _listError = null;
    });
    try {
      final friends = await widget.friendsService.getFriends();
      final invitations = widget.friendsOnly
          ? const <FriendInvitation>[]
          : await widget.friendsService.getInvitations();
      if (!mounted) return;
      setState(() {
        _friends
          ..clear()
          ..addAll(friends);
        _invitations
          ..clear()
          ..addAll(invitations);
        _isLoadingLists = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoadingLists = false;
        _listError = error.toString();
      });
    }
  }

  Future<void> _removeFriend(FriendSearchResult friend) async {
    if (_removingFriends.contains(friend.userId)) return;
    setState(() => _removingFriends.add(friend.userId));
    try {
      await widget.friendsService.removeFriend(friend.userId);
      if (!mounted) return;
      setState(() {
        _friends.removeWhere((item) => item.userId == friend.userId);
        _removingFriends.remove(friend.userId);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _removingFriends.remove(friend.userId));
      _showError(error);
    }
  }

  Future<void> _search() async {
    final query = _queryController.text.trim();
    if (query.isEmpty) {
      setState(() {
        _results.clear();
        _hasSearched = false;
        _searchError = null;
      });
      return;
    }
    if (_isSearching) return;
    setState(() {
      _isSearching = true;
      _hasSearched = true;
      _searchError = null;
    });
    try {
      final results = await widget.friendsService.searchUsers(query: query);
      if (!mounted) return;
      setState(() {
        _results
          ..clear()
          ..addAll(results);
        _isSearching = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        _searchError = error.toString();
      });
    }
  }

  Future<void> _sendInvitation(FriendSearchResult user) async {
    if (_sendingInvitations.contains(user.userId)) return;
    setState(() => _sendingInvitations.add(user.userId));
    try {
      final result = await widget.friendsService.sendInvitation(
        targetUserId: user.userId,
      );
      if (!mounted) return;
      setState(() {
        final index = _results.indexWhere((item) => item.userId == user.userId);
        if (index >= 0) {
          _results[index] = user.copyWith(
            relation: result.alreadyFriends || result.autoAccepted
                ? 'friend'
                : 'pending_outgoing',
          );
        }
        _sendingInvitations.remove(user.userId);
      });
      await _loadLists();
    } catch (error) {
      if (!mounted) return;
      setState(() => _sendingInvitations.remove(user.userId));
      _showError(error);
    }
  }

  Future<void> _respondInvitation(
    FriendInvitation invitation,
    bool accept,
  ) async {
    if (_respondingInvitations.contains(invitation.invitationId)) return;
    setState(() => _respondingInvitations.add(invitation.invitationId));
    try {
      await widget.friendsService.respondToInvitation(
        invitationId: invitation.invitationId,
        accept: accept,
      );
      if (!mounted) return;
      setState(() {
        _invitations.removeWhere(
          (item) => item.invitationId == invitation.invitationId,
        );
        _respondingInvitations.remove(invitation.invitationId);
      });
      await _loadLists();
    } catch (error) {
      if (!mounted) return;
      setState(() => _respondingInvitations.remove(invitation.invitationId));
      _showError(error);
    }
  }

  Future<void> _cancelInvitation(FriendInvitation invitation) async {
    if (_respondingInvitations.contains(invitation.invitationId)) return;
    setState(() => _respondingInvitations.add(invitation.invitationId));
    try {
      await widget.friendsService.cancelInvitation(invitation.invitationId);
      if (!mounted) return;
      setState(() {
        _invitations.removeWhere(
          (item) => item.invitationId == invitation.invitationId,
        );
        _respondingInvitations.remove(invitation.invitationId);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _respondingInvitations.remove(invitation.invitationId));
      _showError(error);
    }
  }

  void _showError(Object error) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.toString())));
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.friendsOnly) {
      return Container(
        color: appBackground,
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
        child: _buildFriendList(),
      );
    }

    return Container(
      color: appBackground,
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _queryController,
                  onSubmitted: (_) => _search(),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search by User ID (e.g., yaa, john123)',
                    filled: true,
                    fillColor: appCard,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(36),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Material(
                color: appCard,
                shape: const CircleBorder(),
                child: IconButton(
                  onPressed: _isSearching ? null : _search,
                  icon: _isSearching
                      ? const SizedBox.square(
                          dimension: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.search),
                  color: appIconBrown,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Friend Invitation',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(child: _buildSearchAndInvitations()),
        ],
      ),
    );
  }

  Widget _buildSearchAndInvitations() {
    return ListView(
      children: [
        if (_hasSearched) _buildSearchResults(),
        if (_isLoadingLists)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator(color: appGold)),
          )
        else
          for (final invitation in _invitations)
            _buildInvitationCard(invitation),
      ],
    );
  }

  Widget _buildSearchResults() {
    if (_searchError != null) {
      return Text(_searchError!, style: const TextStyle(color: Colors.white70));
    }
    if (_results.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(bottom: 12),
        child: Text('No users found', style: TextStyle(color: Colors.white70)),
      );
    }
    return Column(
      children: [for (final user in _results) _buildSearchResultCard(user)],
    );
  }

  Widget _buildSearchResultCard(FriendSearchResult user) {
    final isSending = _sendingInvitations.contains(user.userId);
    Widget action;
    if (user.relation == 'friend') {
      action = const Text('Friends', style: TextStyle(color: appIconBrown));
    } else if (user.relation == 'pending_outgoing') {
      action = const Text(
        'Request sent',
        style: TextStyle(color: appIconBrown),
      );
    } else if (user.relation == 'pending_incoming') {
      action = const Text(
        'Request received',
        style: TextStyle(color: appIconBrown),
      );
    } else {
      action = ElevatedButton(
        onPressed: isSending ? null : () => _sendInvitation(user),
        style: ElevatedButton.styleFrom(
          backgroundColor: appGold,
          foregroundColor: appIconBrown,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        child: isSending
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Add friend'),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: appCardDecoration(),
      child: Row(
        children: [
          _buildAvatar(user.displayName, user.avatarUrl, radius: 25),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.displayName,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                if (user.handle != null)
                  Text(
                    '@${user.handle}',
                    style: const TextStyle(color: Colors.black54),
                  ),
              ],
            ),
          ),
          action,
        ],
      ),
    );
  }

  Widget _buildInvitationCard(FriendInvitation invitation) {
    final isResponding = _respondingInvitations.contains(
      invitation.invitationId,
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: appCardDecoration(),
      child: Row(
        children: [
          _buildAvatar(
            invitation.displayName,
            invitation.avatarUrl,
            radius: 25,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  invitation.displayName,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                if (invitation.handle != null)
                  Text(
                    '@${invitation.handle}',
                    style: const TextStyle(color: Colors.black54),
                  ),
                Text(
                  invitation.incoming
                      ? 'Wants to be your friend'
                      : 'Waiting for a reply',
                  style: const TextStyle(color: Colors.black54, fontSize: 12),
                ),
              ],
            ),
          ),
          if (isResponding)
            const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else if (invitation.incoming)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton(
                  onPressed: () => _respondInvitation(invitation, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: appGold,
                    foregroundColor: appIconBrown,
                    elevation: 0,
                    minimumSize: const Size(72, 38),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  child: const Text('accept'),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () => _respondInvitation(invitation, false),
                  style: TextButton.styleFrom(
                    foregroundColor: appIconBrown,
                    minimumSize: const Size(72, 38),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  child: const Text('cancel'),
                ),
              ],
            )
          else
            FilledButton.tonal(
              onPressed: () => _cancelInvitation(invitation),
              style: FilledButton.styleFrom(
                foregroundColor: appIconBrown,
                backgroundColor: appCream,
                minimumSize: const Size(126, 38),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              child: const Text('Cancel Invitation'),
            ),
        ],
      ),
    );
  }

  Widget _buildAvatar(
    String name,
    String? avatarUrl, {
    required double radius,
  }) {
    final initial = name.trim().isEmpty
        ? '?'
        : name.trim().characters.first.toUpperCase();
    return CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xFFEAEAEA),
      backgroundImage: avatarUrl == null
          ? null
          : NetworkImage(_resolveMediaUrl(avatarUrl)),
      child: avatarUrl == null
          ? Text(
              initial,
              style: TextStyle(
                color: appIconBrown,
                fontWeight: FontWeight.bold,
              ),
            )
          : null,
    );
  }

  Widget _buildFriendList() {
    if (_isLoadingLists) {
      return const Center(child: CircularProgressIndicator(color: appGold));
    }
    if (_listError != null) {
      return Center(
        child: Text(_listError!, style: const TextStyle(color: Colors.white70)),
      );
    }
    if (_friends.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'No Friends',
              style: TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'No friends yet, start adding friends to build your prayer network!',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFFA8BFE7)),
            ),
            if (widget.onAddFriend != null) ...[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: widget.onAddFriend,
                style: FilledButton.styleFrom(
                  backgroundColor: appGold,
                  foregroundColor: appIconBrown,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                  ),
                ),
                child: const Text('Add Friend'),
              ),
            ],
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadLists,
      child: ListView.separated(
        itemCount: _friends.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final friend = _friends[index];
          return Container(
            decoration: appCardDecoration(),
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                _buildAvatar(friend.displayName, friend.avatarUrl, radius: 25),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        friend.displayName,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      if (friend.handle != null)
                        Text(
                          '@${friend.handle}',
                          style: const TextStyle(color: Colors.black54),
                        ),
                      if (friend.friendSince != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Friends since ${_formatDate(friend.friendSince!)}',
                            style: const TextStyle(
                              color: Colors.black54,
                              fontSize: 12,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _removingFriends.contains(friend.userId)
                      ? null
                      : () => _removeFriend(friend),
                  style: TextButton.styleFrom(
                    foregroundColor: appIconBrown,
                    backgroundColor: const Color(0xFFE3E3E3),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                  child: const Text('Remove friend'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _formatDate(String value) {
    final date = DateTime.tryParse(value);
    if (date == null) return value;
    final local = date.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
  }

  String _resolveMediaUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri != null && uri.hasScheme) return value;
    return Uri.parse(ApiClient.baseUrl).resolve(value).toString();
  }
}
