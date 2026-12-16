import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../core/app_theme.dart';
import '../models/prayer_post.dart';
import '../pages/friend_search_page.dart';
import '../pages/notification_page.dart';
import '../pages/nova_page.dart';
import '../pages/profile_page.dart';
import '../pages/tribe_page.dart';
import '../pages/ycoin_transactions_page.dart';
import '../services/api_client.dart';
import '../services/activities_service.dart';
import '../services/auth_service.dart';
import '../services/friends_service.dart';
import '../services/media_service.dart';
import '../services/notifications_service.dart';
import '../services/nova_service.dart';
import '../services/posts_service.dart' as posts;
import '../services/profile_service.dart';
import '../services/witness_service.dart';
import '../services/ycoin_service.dart';
import '../widgets/app_bottom_navigation_bar.dart';
import '../widgets/activities_panel.dart';
import '../widgets/comments_sheet.dart';
import '../widgets/post_card.dart';
import '../widgets/post_edit_form.dart';
import '../widgets/witness_composer_sheet.dart';
import '../widgets/ycoin_display.dart';

enum _FeedTab { posts, witnesses, activities }

class HomePage extends StatefulWidget {
  final Map<String, dynamic> user;
  final ApiClient apiClient;
  final AuthService authService;
  final YCoinService yCoinService;
  final WitnessService witnessService;
  final MediaService mediaService;
  final NotificationsService notificationsService;
  final posts.PostsRepository postsRepository;
  final Future<void> Function() onLogout;

  const HomePage({
    super.key,
    required this.user,
    required this.apiClient,
    required this.authService,
    required this.yCoinService,
    required this.witnessService,
    required this.mediaService,
    required this.notificationsService,
    required this.postsRepository,
    required this.onLogout,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _categories = [
    'Personal & Family',
    'Church & Ministry',
    'Kingdom Prayer',
    'Tribe Prayer',
  ];
  static const _tribeNames = {
    1: 'Judah',
    2: 'Reuben',
    3: 'Gad',
    4: 'Asher',
    5: 'Naphtali',
    6: 'Manasseh',
    7: 'Simeon',
    8: 'Levi',
    9: 'Issachar',
    10: 'Zebulun',
    11: 'Joseph',
    12: 'Benjamin',
  };

  final List<PrayerPost> _posts = [];
  final List<WitnessEntry> _witnesses = [];
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _contentController = TextEditingController();
  final stt.SpeechToText _postSpeech = stt.SpeechToText();
  late final FriendsService _friendsService = FriendsService(
    widget.apiClient.dio,
  );
  late final ProfileService _profileService = ProfileService(
    widget.apiClient.dio,
  );
  late final ActivitiesService _activitiesService = ActivitiesService(
    widget.apiClient.dio,
  );

  _FeedTab _feedTab = _FeedTab.posts;
  String? _selectedCategory = _categories.first;
  String? _selectedPrivacy = 'public';
  String _postCategory = _categories.first;
  String _postPrivacy = 'public';
  String? _createMode;
  String? _nextCursor;
  String? _errorMessage;
  String? _yCoinBalance;
  List<String?> _pageStartCursors = [null];
  int _currentPageIndex = 0;
  int _selectedIndex = 0;
  bool _friendViewIsFriendsOnly = true;
  int _unreadCount = 0;
  int _feedRequestToken = 0;
  String _voiceTranscript = '';
  String _speechLocale = 'zh_TW';
  bool _isStartingPostSpeech = false;
  String? _notificationError;
  bool _isLoading = false;
  bool _isSubmittingPost = false;
  bool _isListeningToPost = false;
  double _postSoundLevel = 0;
  bool _hasImportedTranscript = false;
  bool _titleError = false;
  bool _contentError = false;
  bool _hasMore = true;
  ProfileInfo? _currentProfile;
  bool _isLoadingProfile = true;
  String? _profileError;
  int _profileRequestToken = 0;

  String get _userId =>
      (widget.user['id'] ??
              widget.user['userId'] ??
              widget.user['user_id'] ??
              '')
          .toString();

  String get _displayName {
    final email = widget.user['email']?.toString();
    return (widget.user['displayName'] ??
            widget.user['name'] ??
            widget.user['username'] ??
            email?.split('@').first ??
            'Guest')
        .toString();
  }

  int? get _tribeCode {
    final profile = _currentProfile;
    if (profile != null) return profile.tribeCode;
    final raw = widget.user.containsKey('tribeCode')
        ? widget.user['tribeCode']
        : widget.user['tribe'];
    return raw is int ? raw : int.tryParse(raw?.toString() ?? '');
  }

  String get _tribeName {
    final code = _tribeCode;
    if (code != null) return _tribeNames[code] ?? 'Unknown tribe';
    if (_isLoadingProfile) return 'Loading tribe...';
    if (_profileError != null) return 'Tribe unavailable';
    return 'NOT TRIBE';
  }

  String? get _tribeIconPath {
    final name = _tribeNames[_tribeCode];
    return name == null
        ? null
        : 'assets/images/tribes/${name.toLowerCase()}.png';
  }

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _loadFeed();
    _loadYCoinBalance();
    _loadUnreadCount();
  }

  Future<bool> _loadProfile() async {
    if (!mounted) return false;
    final requestToken = ++_profileRequestToken;
    setState(() {
      _isLoadingProfile = true;
      _profileError = null;
    });
    try {
      final profile = await _profileService.getMyProfile();
      if (!mounted || requestToken != _profileRequestToken) return false;
      final resetFeed =
          !_tribeNames.containsKey(profile.tribeCode) &&
          (_selectedCategory == 'Tribe Prayer' ||
              _feedTab == _FeedTab.activities);
      setState(() {
        _currentProfile = profile;
        widget.user['displayName'] = profile.displayName;
        widget.user['avatarUrl'] = profile.avatarUrl;
        widget.user['avatar_url'] = profile.avatarUrl;
        widget.user['avatar'] = profile.avatarUrl;
        widget.user['handle'] = profile.handle;
        widget.user['tribeCode'] = profile.tribeCode;
        widget.user['tribe'] = profile.tribeCode;
        _isLoadingProfile = false;
        _profileError = null;
        if (resetFeed) {
          _selectedCategory = _categories.first;
          _feedTab = _FeedTab.posts;
        }
      });
      if (resetFeed) await _loadFeed(refresh: true);
      return true;
    } catch (error) {
      if (!mounted || requestToken != _profileRequestToken) return false;
      setState(() {
        _isLoadingProfile = false;
        _profileError = error.toString();
      });
      _showError(error);
      return false;
    }
  }

  Future<void> _refreshHome() async {
    await _loadProfile();
    if (mounted) await _loadFeed(refresh: true);
  }

  Future<void> _loadFeed({
    bool refresh = false,
    String? pageCursor,
    bool usePageCursor = false,
    bool replacePage = false,
  }) async {
    if (_feedTab == _FeedTab.activities) return;
    if (_isLoading && !refresh) return;
    if (refresh) {
      _feedRequestToken++;
      _isLoading = false;
      _pageStartCursors = [null];
      _currentPageIndex = 0;
      _nextCursor = null;
      _hasMore = true;
      if (_feedTab == _FeedTab.posts) {
        _posts.clear();
      } else {
        _witnesses.clear();
      }
    }

    final tab = _feedTab;
    final category = _selectedCategory;
    final cursor = usePageCursor ? pageCursor : _nextCursor;
    final requestToken = ++_feedRequestToken;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      if (tab == _FeedTab.posts) {
        final page = await widget.postsRepository.getFeed(
          scope: _selectedIndex == 1 ? 'all' : 'my',
          category: category,
          cursor: cursor,
          pageSize: 25,
        );
        if (!mounted || requestToken != _feedRequestToken) return;
        setState(() {
          if (replacePage) _posts.clear();
          _posts.addAll(page.items.map(_toDisplayPost));
          _nextCursor = page.nextCursor;
          _hasMore = page.nextCursor != null && page.nextCursor!.isNotEmpty;
          _isLoading = false;
        });
      } else {
        final page = await widget.witnessService.getFeed(
          originalPostUserId: _selectedIndex == 1 ? null : _userId,
          category: category,
          cursor: cursor,
          pageSize: 25,
        );
        if (!mounted || requestToken != _feedRequestToken) return;
        setState(() {
          if (replacePage) _witnesses.clear();
          _witnesses.addAll(page.items);
          _nextCursor = page.nextCursor;
          _hasMore = page.nextCursor != null && page.nextCursor!.isNotEmpty;
          _isLoading = false;
        });
      }
    } catch (error) {
      if (!mounted || requestToken != _feedRequestToken) return;
      setState(() {
        _isLoading = false;
        _errorMessage = error.toString();
      });
    }
  }

  PrayerPost _toDisplayPost(PrayerPost post) {
    return PrayerPost(
      postId: post.postId,
      userId: post.userId,
      authorName: post.authorName,
      avatarUrl: post.avatarUrl == null
          ? null
          : _resolveMediaUrl(post.avatarUrl!),
      title: post.title,
      content: post.content,
      category: post.category,
      privacy: post.privacy,
      createdAt: post.createdAt,
      amenCount: post.amenCount,
      commentCount: post.commentCount,
      witnessCount: 0,
      amened: post.amened,
      witnessed: post.witnessed,
    );
  }

  Future<void> _changePage(int direction) async {
    if (_isLoading) return;
    final nextIndex = _currentPageIndex + direction;
    if (nextIndex < 0) return;
    if (direction > 0) {
      if (!_hasMore || _nextCursor == null) return;
      if (_pageStartCursors.length == nextIndex) {
        _pageStartCursors.add(_nextCursor);
      }
      if (nextIndex >= _pageStartCursors.length) return;
    } else if (nextIndex >= _pageStartCursors.length) {
      return;
    }

    final cursor = _pageStartCursors[nextIndex];
    setState(() {
      _currentPageIndex = nextIndex;
      _nextCursor = null;
      _hasMore = true;
      _errorMessage = null;
      if (_feedTab == _FeedTab.posts) {
        _posts.clear();
      } else {
        _witnesses.clear();
      }
    });
    await _loadFeed(pageCursor: cursor, usePageCursor: true, replacePage: true);
  }

  void _changeFeedTab(_FeedTab tab) {
    if (_feedTab == tab) return;
    _feedRequestToken++;
    setState(() {
      _feedTab = tab;
      if (tab == _FeedTab.witnesses) {
        _selectedPrivacy = null;
        _selectedCategory = null;
      } else if (tab == _FeedTab.posts) {
        _selectedPrivacy = 'public';
        _selectedCategory = null;
      }
      _isLoading = false;
      _hasMore = true;
      _nextCursor = null;
      _pageStartCursors = [null];
      _currentPageIndex = 0;
      _errorMessage = null;
      _posts.clear();
      _witnesses.clear();
    });
    if (tab != _FeedTab.activities) _loadFeed();
  }

  void _changeCategory(String? category) {
    if (category == 'Tribe Prayer' && !_tribeNames.containsKey(_tribeCode)) {
      _showMessage('Please select your tribe first to use Tribe Prayer.');
      return;
    }
    if (_selectedCategory == category) return;
    _feedRequestToken++;
    setState(() {
      _selectedCategory = category;
      _selectedPrivacy = null;
      _feedTab = _FeedTab.posts;
      _isLoading = false;
      _hasMore = true;
      _nextCursor = null;
      _pageStartCursors = [null];
      _currentPageIndex = 0;
      _errorMessage = null;
      _posts.clear();
      _witnesses.clear();
    });
    _loadFeed();
  }

  Future<void> _loadYCoinBalance() async {
    try {
      final balance = await widget.yCoinService.getBalance();
      if (!mounted) return;
      setState(() => _yCoinBalance = balance.balance);
    } catch (error) {
      if (!mounted) return;
      setState(() => _yCoinBalance = null);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _loadUnreadCount() async {
    try {
      final count = await widget.notificationsService.getUnreadCount();
      if (mounted) {
        setState(() {
          _unreadCount = count;
          _notificationError = null;
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _notificationError = error.toString());
    }
  }

  Future<void> _openNotifications() async {
    if (_notificationError != null) {
      _showMessage(_notificationError!);
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NotificationPage(
          notificationsService: widget.notificationsService,
          onNotificationTap: _handleNotificationTap,
        ),
      ),
    );
    _loadUnreadCount();
  }

  Future<bool> _handleNotificationTap(NotificationItem notification) async {
    final targetType = notification.targetType.toLowerCase();
    final refType = notification.refType.toLowerCase();

    if (targetType == 'user') {
      final userId =
          notification.actor?.userId ??
          (notification.refType == 'invitation'
              ? notification.refId
              : notification.targetId);
      if (!mounted) return false;
      Navigator.of(context).pop();
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ProfilePage(
            user: widget.user,
            profileService: _profileService,
            userId: userId,
          ),
        ),
      );
      return true;
    }

    if (targetType == 'post' || refType == 'post') {
      try {
        final postId = refType == 'post'
            ? notification.refId
            : notification.targetId;
        final post = await widget.postsRepository.getPost(postId);
        if (!mounted) return false;
        Navigator.of(context).pop();
        setState(() {
          _selectedIndex = 0;
          _createMode = null;
          _feedTab = _FeedTab.posts;
          _selectedCategory = post.category;
          _selectedPrivacy = post.privacy;
          _posts
            ..clear()
            ..add(post);
          _witnesses.clear();
        });
        return true;
      } catch (error) {
        if (mounted) {
          _showMessage(error.toString());
        }
        return false;
      }
    }

    if (targetType == 'activity') {
      if (!mounted) return false;
      Navigator.of(context).pop();
      setState(() {
        _selectedIndex = 0;
        _selectedCategory = 'Tribe Prayer';
        _selectedPrivacy = null;
        _feedTab = _FeedTab.activities;
        _createMode = null;
      });
      return true;
    }

    if (notification.messageKey.contains('friend')) {
      final userId =
          notification.actor?.userId ??
          (notification.refType == 'invitation'
              ? notification.refId
              : notification.targetId);
      if (!mounted) return false;
      Navigator.of(context).pop();
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ProfilePage(
            user: widget.user,
            profileService: _profileService,
            userId: userId,
          ),
        ),
      );
      return true;
    }

    return false;
  }

  Future<void> _openYCoinHistory() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => YCoinTransactionsPage(
          yCoinService: widget.yCoinService,
          onNavigate: (index) {
            Navigator.of(context).pop();
            _onNavigationSelected(index);
          },
        ),
      ),
    );
    _loadYCoinBalance();
  }

  Future<void> _openProfile() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ProfilePage(user: widget.user, profileService: _profileService),
      ),
    );
    if (mounted) await _refreshHome();
  }

  Future<void> _openTribe() async {
    if (_isLoadingProfile) return;
    final loaded = await _loadProfile();
    if (!mounted || !loaded) return;
    await Navigator.of(context).push<int>(
      MaterialPageRoute<int>(
        builder: (_) => TribePage(
          selectedTribeCode: _tribeCode,
          profileService: _profileService,
        ),
      ),
    );
    if (mounted) await _refreshHome();
  }

  Future<posts.AmenResult> _togglePostAmen(PrayerPost post) async {
    final result = await widget.postsRepository.toggleAmen(
      targetId: post.postId,
      targetType: 'post',
    );
    await _loadYCoinBalance();
    return result;
  }

  Future<void> _publishPost() async {
    final title = _titleController.text.trim();
    final content = _contentController.text.trim();
    if (title.isEmpty) {
      setState(() => _titleError = true);
      return;
    }
    if (content.isEmpty) {
      setState(() => _contentError = true);
      return;
    }
    if (_postCategory == 'Tribe Prayer' && _tribeCode == null) {
      _showMessage('Please select a tribe before using Tribe Prayer.');
      return;
    }
    if (_postPrivacy == 'tribe' && _tribeCode == null) {
      _showMessage('Please select a tribe before using Tribe privacy.');
      return;
    }
    if (content.length > 500) {
      _showMessage('Post content cannot exceed 500 characters.');
      return;
    }

    setState(() => _isSubmittingPost = true);
    try {
      final post = await widget.postsRepository.createPost(
        title: title,
        content: content,
        category: _postCategory,
        privacy: _postPrivacy,
      );
      if (!mounted) return;
      setState(() {
        _feedRequestToken++;
        _createMode = null;
        _isLoading = false;
        _isSubmittingPost = false;
        _feedTab = _FeedTab.posts;
        _selectedIndex = 0;
        _selectedCategory = post.category;
        _pageStartCursors = [null];
        _currentPageIndex = 0;
        _nextCursor = null;
        _hasMore = true;
        _posts.clear();
        _witnesses.clear();
        _contentController.clear();
        _titleController.clear();
        _hasImportedTranscript = false;
        _titleError = false;
        _contentError = false;
      });
      await Future.wait([_loadYCoinBalance(), _loadFeed(refresh: true)]);
      _showMessage('Post published.');
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSubmittingPost = false);
      _showError(error);
    }
  }

  Future<void> _handleScreenBack() async {
    if (_selectedIndex == 3) {
      setState(() {
        _selectedIndex = 0;
        _createMode = null;
      });
      return;
    }
    if (_createMode == null) return;
    if (_createMode != 'chooser') {
      if (_postSpeech.isListening) await _postSpeech.stop();
      if (!mounted) return;
      setState(() {
        _isListeningToPost = false;
        _createMode = 'chooser';
      });
      return;
    }
    setState(() {
      _selectedIndex = 0;
      _createMode = null;
    });
  }

  Future<void> _togglePostSpeech() async {
    if (_isStartingPostSpeech) return;
    if (_postSpeech.isListening) {
      await _postSpeech.stop();
      if (mounted) {
        setState(() {
          _isListeningToPost = false;
          _postSoundLevel = 0;
        });
      }
      return;
    }

    setState(() {
      _isStartingPostSpeech = true;
      _postSoundLevel = 0;
    });
    try {
      final available = await _postSpeech.initialize(
        onStatus: (status) {
          if (status == 'done' || status == 'notListening') {
            if (mounted) {
              setState(() {
                _isListeningToPost = false;
                _postSoundLevel = 0;
              });
            }
          }
        },
        onError: (error) {
          if (!mounted) return;
          setState(() {
            _isListeningToPost = false;
            _postSoundLevel = 0;
          });
          _showMessage('Speech recognition failed: ${error.errorMsg}');
        },
      );
      if (!available) {
        throw StateError('Speech recognition is not available on this device.');
      }
      if (!mounted || _createMode != 'voice') return;
      await _postSpeech.listen(
        listenOptions: stt.SpeechListenOptions(
          listenFor: const Duration(seconds: 60),
          localeId: _speechLocale,
        ),
        onSoundLevelChange: (level) {
          if (mounted) setState(() => _postSoundLevel = level);
        },
        onResult: (result) {
          if (!mounted) return;
          final transcript = result.recognizedWords;
          setState(() {
            _voiceTranscript = transcript.length > 500
                ? transcript.substring(0, 500)
                : transcript;
          });
        },
      );
      if (mounted) {
        setState(() => _isListeningToPost = _postSpeech.isListening);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isListeningToPost = false;
        _postSoundLevel = 0;
      });
      _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _isStartingPostSpeech = false);
    }
  }

  Future<void> _useVoiceTranscript() async {
    final transcript = _voiceTranscript.trim();
    if (transcript.isEmpty) return;
    if (_postSpeech.isListening) await _postSpeech.stop();
    if (!mounted) return;
    setState(() {
      _isListeningToPost = false;
      _contentController.text = transcript;
      _hasImportedTranscript = true;
      _contentError = false;
      _createMode = 'text';
    });
  }

  void _onNavigationSelected(int index) {
    if (_isSubmittingPost) return;
    if (_postSpeech.isListening) _postSpeech.stop();
    _isListeningToPost = false;
    if (index != 2) _createMode = null;
    switch (index) {
      case 0:
        setState(() {
          _selectedIndex = 0;
          _selectedCategory = _categories.first;
          _selectedPrivacy = 'public';
          _feedTab = _FeedTab.posts;
        });
        _loadFeed(refresh: true);
        break;
      case 1:
        setState(() {
          _selectedIndex = 1;
          _selectedCategory = null;
          _selectedPrivacy = 'public';
          _feedTab = _FeedTab.posts;
        });
        _loadFeed(refresh: true);
        break;
      case 2:
        setState(() {
          _selectedIndex = 2;
          _createMode = 'chooser';
        });
        break;
      case 3:
        setState(() {
          _selectedIndex = 3;
          _friendViewIsFriendsOnly = false;
          _createMode = null;
        });
        break;
      case 4:
        _openNova();
        break;
      default:
        setState(() => _selectedIndex = index);
        _showMessage('This feature is not available yet.');
    }
  }

  Future<void> _openNova() async {
    final index = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) => NovaPage(service: NovaService(widget.apiClient.dio)),
      ),
    );
    if (mounted && index != null) _onNavigationSelected(index);
  }

  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.toString())));
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _feedRequestToken++;
    _postSpeech.cancel();
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: appBackground,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: PopScope(
        canPop: _createMode == null && _selectedIndex != 3,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && !_isSubmittingPost) _handleScreenBack();
        },
        child: Scaffold(
          appBar: _createMode != null || _selectedIndex == 3
              ? AppBar(
                  backgroundColor: appBackground,
                  foregroundColor: Colors.white,
                  centerTitle: true,
                  title: Text(
                    _createMode == null
                        ? (_selectedIndex == 3
                              ? (_friendViewIsFriendsOnly
                                    ? 'Friends List'
                                    : 'Add Friend')
                              : '')
                        : switch (_createMode) {
                            'text' => 'Create text post',
                            'voice' => 'Create voice post',
                            _ => 'Create post',
                          },
                  ),
                  leading: IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: _handleScreenBack,
                  ),
                )
              : null,
          body: _createMode != null
              ? _buildCreatePostScreen()
              : _selectedIndex == 3
              ? SafeArea(
                  top: false,
                  bottom: false,
                  child: FriendSearchPage(
                    friendsService: _friendsService,
                    friendsOnly: _friendViewIsFriendsOnly,
                    onAddFriend: () {
                      setState(() {
                        _friendViewIsFriendsOnly = false;
                      });
                    },
                  ),
                )
              : SafeArea(top: true, bottom: false, child: _buildFeed()),
          bottomNavigationBar: AppBottomNavigationBar(
            selectedIndex: _selectedIndex,
            onSelected: _onNavigationSelected,
          ),
        ),
      ),
    );
  }

  Widget _buildFeed() {
    final visiblePosts = _posts
        .where(
          (post) =>
              _selectedPrivacy == null ||
              post.privacy.toLowerCase() == _selectedPrivacy,
        )
        .toList();
    final visibleWitnesses = _witnesses
        .where(
          (witness) =>
              _selectedPrivacy == null ||
              witness.originalPost?.privacy.toLowerCase() == _selectedPrivacy,
        )
        .toList();
    final itemCount = _feedTab == _FeedTab.posts
        ? visiblePosts.length
        : visibleWitnesses.length;
    return RefreshIndicator(
      onRefresh: _refreshHome,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _buildHomeHeader()),
          const SliverToBoxAdapter(
            child: Divider(height: 1, color: Colors.white24),
          ),
          SliverToBoxAdapter(child: _buildFeedFilters()),
          if (_feedTab == _FeedTab.activities &&
              _tribeNames.containsKey(_tribeCode))
            SliverFillRemaining(
              hasScrollBody: true,
              child: ActivitiesPanel(
                key: ValueKey(_tribeCode),
                tribeCode: _tribeCode!,
                service: _activitiesService,
                mediaService: widget.mediaService,
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate((context, index) {
                if (index == itemCount) {
                  return _buildFeedFooter(itemCount);
                }
                return _feedTab == _FeedTab.posts
                    ? _buildPostCard(visiblePosts[index])
                    : _buildWitnessCard(visibleWitnesses[index]);
              }, childCount: itemCount + 1),
            ),
        ],
      ),
    );
  }

  Widget _buildHomeHeader() {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isSmallPhone = screenWidth <= 480;
    final isMobile = screenWidth <= 768;
    final avatarSize = isSmallPhone ? 48.0 : (isMobile ? 52.0 : 60.0);
    final avatarBorderWidth = isMobile ? 2.0 : 3.0;
    final displayName = _displayName;
    final avatarInitial = displayName.trim().isEmpty
        ? '?'
        : displayName.trim().characters.first.toUpperCase();
    final avatarFallback = ColoredBox(
      color: const Color(0xFFCCCCCC),
      child: Center(
        child: Text(
          avatarInitial,
          style: TextStyle(color: Colors.white, fontSize: avatarSize * 0.4),
        ),
      ),
    );
    final avatar =
        widget.user['avatarUrl'] ??
        widget.user['avatar_url'] ??
        widget.user['avatar'];
    final avatarUrl = avatar is String && avatar.isNotEmpty
        ? _resolveMediaUrl(avatar)
        : null;
    final tribeIconPath = _tribeIconPath;

    return Container(
      color: const Color(0xFF2D3656),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        children: [
          SizedBox(
            height: 48,
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: _openProfile,
                    borderRadius: BorderRadius.circular(24),
                    child: Row(
                      children: [
                        Container(
                          width: avatarSize,
                          height: avatarSize,
                          padding: EdgeInsets.all(avatarBorderWidth),
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x4D000000),
                                blurRadius: 8,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: ClipOval(
                            child: avatarUrl == null
                                ? avatarFallback
                                : Image.network(
                                    avatarUrl,
                                    fit: BoxFit.cover,
                                    width: double.infinity,
                                    height: double.infinity,
                                    errorBuilder:
                                        (context, error, stackTrace) =>
                                            avatarFallback,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: isSmallPhone ? 12 : 16,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x26000000),
                                  blurRadius: 6,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Text(
                              displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.black,
                                fontSize: isSmallPhone
                                    ? 13
                                    : (isMobile ? 14 : 15),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _buildNotificationButton(),
                const SizedBox(width: 6),
                YCoinDisplay(
                  balance: _yCoinBalance ?? '--',
                  onTap: _openYCoinHistory,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 44,
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: _openTribe,
                    borderRadius: BorderRadius.circular(24),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: tribeIconPath == null
                                ? const Color(0xFFD9D9D9)
                                : Colors.transparent,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFF8B6F47),
                              width: 2,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: tribeIconPath == null
                              ? null
                              : Image.asset(tribeIconPath, fit: BoxFit.cover),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            _tribeName.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1,
                              shadows: [
                                Shadow(color: Colors.black38, blurRadius: 4),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                _buildHeaderAction(
                  tooltip: 'Family & Community',
                  onTap: () {
                    setState(() {
                      _selectedIndex = 3;
                      _friendViewIsFriendsOnly = true;
                      _createMode = null;
                    });
                  },
                  width: 42,
                  child: Image.asset(
                    'assets/icons/mdi_family.png',
                    width: 28,
                    height: 28,
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(width: 12),
                _buildHeaderAction(
                  tooltip: 'Sign out',
                  onTap: _onLogout,
                  width: 42,
                  child: const Text(
                    'LOG OUT',
                    maxLines: 1,
                    style: TextStyle(
                      color: Color(0xFF8B6F47),
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotificationButton() {
    return SizedBox(
      width: 44,
      height: 44,
      child: Material(
        color: Colors.white.withValues(alpha: 0.15),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: _openNotifications,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              const Center(
                child: Icon(
                  Icons.notifications_none,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              if (_unreadCount > 0)
                Positioned(
                  right: -2,
                  top: -2,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 18),
                    height: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF4444),
                      border: Border.all(
                        color: const Color(0xFF2D3656),
                        width: 2,
                      ),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      _unreadCount.toString(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderAction({
    required String tooltip,
    required VoidCallback onTap,
    required Widget child,
    double width = 42,
  }) {
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: width,
        height: 42,
        child: Material(
          color: appCream,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }

  Widget _buildFeedFilters() {
    final isPrayerHub = _selectedIndex == 1;
    return Column(
      children: [
        SizedBox(
          height: 98,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              children: [
                if (isPrayerHub) ...[
                  _hubFilterMenu(
                    label: _selectedPrivacy == null
                        ? 'Privacy Choices'
                        : _privacyLabel(_selectedPrivacy!),
                    iconPath: _categoryIcon('Personal & Family'),
                    value: _selectedPrivacy,
                    selectedOverride:
                        _selectedPrivacy != null &&
                        _selectedCategory == null &&
                        _feedTab == _FeedTab.posts,
                    options: const ['public', 'family', 'tribe', 'individual'],
                    onSelected: (value) {
                      setState(() {
                        _selectedPrivacy = value;
                        _selectedCategory = null;
                        _feedTab = _FeedTab.posts;
                      });
                      _loadFeed(refresh: true);
                    },
                    optionLabel: _privacyLabel,
                  ),
                  _hubFilterMenu(
                    label: _selectedCategory ?? 'Prayer Category',
                    iconPath: _categoryIcon('Church & Ministry'),
                    value: _selectedCategory,
                    selectedOverride:
                        _selectedCategory != null &&
                        _selectedPrivacy == null &&
                        _feedTab == _FeedTab.posts,
                    options: _categories
                        .where(
                          (category) =>
                              category != 'Tribe Prayer' ||
                              _tribeNames.containsKey(_tribeCode),
                        )
                        .toList(),
                    onSelected: _changeCategory,
                    optionLabel: (value) => value,
                  ),
                  _categoryChip(
                    'Witness Wall',
                    'Witness Wall',
                    _categoryIcon('Kingdom Prayer'),
                    selectedOverride: _feedTab == _FeedTab.witnesses,
                    onTap: () => _changeFeedTab(
                      _feedTab == _FeedTab.witnesses
                          ? _FeedTab.posts
                          : _FeedTab.witnesses,
                    ),
                  ),
                ] else
                  for (final category in _categories)
                    _categoryChip(category, category, _categoryIcon(category)),
              ],
            ),
          ),
        ),
        const Divider(height: 1, color: Colors.white54),
        if (!isPrayerHub) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: _feedTabButton(
                    label: 'Original Post',
                    tab: _FeedTab.posts,
                  ),
                ),
                SizedBox(width: _selectedCategory == 'Tribe Prayer' ? 8 : 20),
                Expanded(
                  child: _feedTabButton(
                    label: 'Witness Wall',
                    tab: _FeedTab.witnesses,
                  ),
                ),
                if (_selectedCategory == 'Tribe Prayer' &&
                    _tribeNames.containsKey(_tribeCode)) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: _feedTabButton(
                      label: 'Activity',
                      tab: _FeedTab.activities,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1, color: Colors.white54),
        ],
      ],
    );
  }

  Widget _hubFilterMenu({
    required String label,
    required String iconPath,
    required String? value,
    required List<String> options,
    required ValueChanged<String> onSelected,
    required String Function(String) optionLabel,
    bool? selectedOverride,
  }) {
    return Expanded(
      child: PopupMenuButton<String>(
        tooltip: label,
        initialValue: value,
        onSelected: onSelected,
        color: appCream,
        elevation: 12,
        shadowColor: Colors.black38,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: appGray, width: 1),
        ),
        itemBuilder: (context) => [
          for (final option in options)
            PopupMenuItem(
              value: option,
              height: 48,
              padding: EdgeInsets.zero,
              textStyle: TextStyle(
                color: value == option ? appIconBrown : const Color(0xFF285E9B),
                fontSize: 16,
                fontWeight: value == option ? FontWeight.w600 : FontWeight.w400,
              ),
              child: Container(
                width: double.infinity,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: value == option ? const Color(0xFFFFDC9A) : appCream,
                  borderRadius: BorderRadius.circular(0),
                ),
                child: Text(optionLabel(option)),
              ),
            ),
        ],
        child: Row(
          children: [
            _categoryChip(
              label,
              label,
              iconPath,
              selectedOverride: selectedOverride ?? value != null,
              onTap: null,
              menuTrigger: true,
            ),
          ],
        ),
      ),
    );
  }

  Widget _categoryChip(
    String label,
    String category,
    String iconPath, {
    bool? selectedOverride,
    VoidCallback? onTap,
    bool menuTrigger = false,
  }) {
    final selected = selectedOverride ?? (_selectedCategory == category);
    final locked =
        category == 'Tribe Prayer' && !_tribeNames.containsKey(_tribeCode);
    return Expanded(
      child: GestureDetector(
        onTap: menuTrigger ? null : (onTap ?? () => _changeCategory(category)),
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: locked
                    ? appGray
                    : selected
                    ? const Color(0xFFFFF9EC)
                    : appCream,
                borderRadius: BorderRadius.circular(12),
                border: selected
                    ? Border.all(color: appGold, width: 2)
                    : Border.all(color: Colors.white54, width: 1),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black12,
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: locked
                  ? const Icon(
                      Icons.lock_outline,
                      color: appIconBrown,
                      size: 30,
                    )
                  : Image.asset(
                      iconPath,
                      width: 30,
                      height: 30,
                      fit: BoxFit.contain,
                    ),
            ),
            Icon(
              Icons.arrow_drop_up,
              color: selected ? appGold : appCream,
              size: 12,
            ),
            Container(
              width: double.infinity,
              height: 22,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: selected ? const Color(0xFFFFDC9A) : appCream,
                borderRadius: BorderRadius.circular(11),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black12,
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF5D4E37),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _categoryIcon(String category) {
    return switch (category) {
      'Personal & Family' => 'assets/icons/family_and_personal.png',
      'Church & Ministry' => 'assets/icons/church.png',
      'Kingdom Prayer' => 'assets/icons/kingdom.png',
      'Tribe Prayer' => 'assets/icons/tribe.png',
      _ => 'assets/icons/Category.png',
    };
  }

  Widget _feedTabButton({required String label, required _FeedTab tab}) {
    final selected = _feedTab == tab;
    return SizedBox(
      height: 36,
      child: OutlinedButton(
        onPressed: () => _changeFeedTab(tab),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          backgroundColor: selected ? appGold : appCream,
          foregroundColor: Colors.black87,
          side: const BorderSide(color: appYellow, width: 2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
        ),
        child: Text(
          label,
          maxLines: 2,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12),
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }

  Widget _buildFeedFooter(int itemCount) {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_errorMessage != null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Text(_errorMessage!, textAlign: TextAlign.center),
            TextButton(
              onPressed: () {
                if (itemCount == 0) {
                  _loadFeed(
                    pageCursor: _pageStartCursors[_currentPageIndex],
                    usePageCursor: true,
                    replacePage: true,
                  );
                } else {
                  _loadFeed();
                }
              },
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    if (itemCount == 0) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 32, 20, 12),
        child: Column(
          children: [
            const Text('No content yet', style: TextStyle(color: Colors.white)),
            const SizedBox(height: 20),
            _buildPageNavigation(),
          ],
        ),
      );
    }
    return _buildPageNavigation();
  }

  Widget _buildPageNavigation() {
    return Column(
      children: [
        const Divider(
          height: 1,
          thickness: 1.5,
          color: Colors.black,
          indent: 4,
          endIndent: 4,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 24, 0, 20),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _currentPageIndex == 0 || _isLoading
                      ? null
                      : () => _changePage(-1),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white54,
                    side: BorderSide.none,
                    backgroundColor: const Color(0xFF4CAF50),
                    disabledBackgroundColor: const Color(0xFF9E9E9E),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('← Previous', textAlign: TextAlign.center),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'Page ${_currentPageIndex + 1}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Expanded(
                child: OutlinedButton(
                  onPressed: !_hasMore || _isLoading
                      ? null
                      : () => _changePage(1),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white54,
                    side: BorderSide.none,
                    backgroundColor: const Color(0xFF4CAF50),
                    disabledBackgroundColor: const Color(0xFF9E9E9E),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Next →', textAlign: TextAlign.center),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPostCard(PrayerPost post) {
    return _buildPrayerCard(post);
  }

  Widget _buildPrayerCard(PrayerPost post, {Widget? embeddedWitness}) {
    final isPostAuthor = _userId.isNotEmpty && _userId == post.userId;
    return PostCard(
      key: ValueKey(post.postId),
      post: post,
      isPostAuthor: isPostAuthor,
      onLike: () => _togglePostAmen(post),
      onCommentAdded: _loadYCoinBalance,
      commentsBuilder: (onClose, onCreated) => CommentsPanel(
        postsRepository: widget.postsRepository,
        postId: post.postId,
        initialCommentCount: post.commentCount,
        onCommentAdded: onCreated,
        onClose: onClose,
      ),
      witnessComposerBuilder: isPostAuthor
          ? (onClose) => WitnessComposer(
              postId: post.postId,
              witnessService: widget.witnessService,
              mediaService: widget.mediaService,
              onWitnessCreated: () async {
                await _loadYCoinBalance();
                _changeFeedTab(_FeedTab.witnesses);
              },
              onCancel: onClose,
            )
          : null,
      editFormBuilder: isPostAuthor
          ? (onClose) => PostEditForm(
              post: post,
              postsRepository: widget.postsRepository,
              onSaved: () async {
                await _loadFeed(refresh: true);
                _showMessage('Post updated');
              },
              onCancel: onClose,
            )
          : null,
      embeddedWitness: embeddedWitness,
    );
  }

  Widget _buildWitnessCard(WitnessEntry witness) {
    final original = witness.originalPost;
    if (original != null) {
      return KeyedSubtree(
        key: ValueKey('witness-${witness.witnessId}'),
        child: _buildPrayerCard(
          _toDisplayPost(original),
          embeddedWitness: _buildWitnessPreview(witness),
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      padding: const EdgeInsets.all(16),
      decoration: appCardDecoration(),
      child: _buildWitnessPreview(witness),
    );
  }

  Widget _buildWitnessPreview(WitnessEntry witness) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: appCream,
        border: Border.all(color: appYellow, width: 2),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: const Color(0xFF9DC8FF),
                backgroundImage: witness.author?.avatarUrl == null
                    ? null
                    : NetworkImage(
                        _resolveMediaUrl(witness.author!.avatarUrl!),
                      ),
                child: witness.author?.avatarUrl == null
                    ? const Icon(Icons.person, color: Color(0xFF2874D0))
                    : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      witness.author?.displayName ?? 'User',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      _formatRelativeDate(witness.createdAt),
                      style: const TextStyle(color: Colors.black54),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(witness.content, style: const TextStyle(fontSize: 17)),
          if (witness.imageUrl != null) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                _resolveMediaUrl(witness.imageUrl!),
                width: double.infinity,
                height: 220,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _resolveMediaUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri != null && uri.hasScheme) return value;
    return Uri.parse(ApiClient.baseUrl).resolve(value).toString();
  }

  String _formatRelativeDate(DateTime date) {
    final duration = DateTime.now().difference(date.toLocal());
    if (duration.inMinutes < 1) return 'Just now';
    if (duration.inHours < 1) return '${duration.inMinutes} minutes ago';
    if (duration.inDays < 1) return '${duration.inHours} hours ago';
    if (duration.inDays < 7) return '${duration.inDays} days ago';
    final local = date.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }

  Widget _buildCreatePostScreen() {
    return switch (_createMode) {
      'text' => _buildTextPostForm(),
      'voice' => _buildVoicePostForm(),
      _ => _buildPostTypeChooser(),
    };
  }

  Widget _buildPostTypeChooser() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _postTypeButton(
                title: 'Create text post',
                icon: Icons.edit_note,
                onPressed: () => setState(() => _createMode = 'text'),
              ),
              const SizedBox(height: 20),
              _postTypeButton(
                title: 'Create voice post',
                icon: Icons.mic_none,
                onPressed: () {
                  setState(() {
                    _voiceTranscript = '';
                    _createMode = 'voice';
                  });
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _postTypeButton({
    required String title,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      height: 56,
      child: FilledButton.icon(
        icon: Icon(icon),
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: appCream,
          foregroundColor: Colors.black,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        label: Text(title, style: const TextStyle(fontSize: 16)),
      ),
    );
  }

  Widget _buildTextPostForm() {
    final hasTribe = _tribeCode != null;
    final categories = hasTribe
        ? _categories
        : _categories.where((item) => item != 'Tribe Prayer').toList();
    final privacyOptions = hasTribe
        ? const ['public', 'family', 'tribe', 'individual']
        : const ['public', 'family', 'individual'];
    if (!categories.contains(_postCategory)) {
      _postCategory = categories.first;
    }
    if (!privacyOptions.contains(_postPrivacy)) {
      _postPrivacy = 'public';
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: constraints.maxHeight - 40,
              maxWidth: 560,
            ),
            child: Align(
              alignment: Alignment.center,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_hasImportedTranscript) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: appCream,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Imported from voice',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Color(0xFF26314D)),
                        ),
                      ),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: _buildPostPopupMenu(
                            value: _postPrivacy,
                            options: privacyOptions,
                            optionLabel: _privacyLabel,
                            onSelected: _isSubmittingPost
                                ? null
                                : (value) =>
                                      setState(() => _postPrivacy = value),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildPostPopupMenu(
                            value: _postCategory,
                            options: categories,
                            optionLabel: (value) => value,
                            onSelected: _isSubmittingPost
                                ? null
                                : (value) =>
                                      setState(() => _postCategory = value),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: appCream,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFF0E6D2)),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black26,
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          TextField(
                            controller: _titleController,
                            maxLength: 100,
                            enabled: !_isSubmittingPost,
                            onChanged: (_) {
                              if (_titleError)
                                setState(() => _titleError = false);
                            },
                            decoration: _postFieldDecoration(
                              hint: 'Title *',
                              error: _titleError,
                              counterText: '',
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _contentController,
                            maxLength: 500,
                            minLines: 8,
                            maxLines: 12,
                            enabled: !_isSubmittingPost,
                            onChanged: (_) {
                              if (_contentError) {
                                setState(() => _contentError = false);
                              }
                            },
                            decoration: _postFieldDecoration(
                              hint:
                                  'Write your prayer here... (Max 500 characters)',
                              error: _contentError,
                              alignLabelWithHint: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 44,
                            child: FilledButton(
                              onPressed: _isSubmittingPost
                                  ? null
                                  : _publishPost,
                              style: FilledButton.styleFrom(
                                backgroundColor: appGold,
                                foregroundColor: const Color(0xFF26314D),
                                shape: const StadiumBorder(),
                              ),
                              child: _isSubmittingPost
                                  ? const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text('Post'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: SizedBox(
                            height: 44,
                            child: OutlinedButton(
                              onPressed: _isSubmittingPost
                                  ? null
                                  : () =>
                                        setState(() => _createMode = 'chooser'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white70),
                                shape: const StadiumBorder(),
                              ),
                              child: const Text('Cancel'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPostPopupMenu({
    required String value,
    required List<String> options,
    required String Function(String) optionLabel,
    required ValueChanged<String>? onSelected,
  }) {
    return PopupMenuButton<String>(
      onSelected: onSelected,
      enabled: onSelected != null,
      color: appCream,
      elevation: 8,
      shadowColor: Colors.black26,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFE9DDBD)),
      ),
      itemBuilder: (context) => [
        for (final option in options)
          PopupMenuItem<String>(
            value: option,
            height: 48,
            padding: EdgeInsets.zero,
            child: Container(
              width: double.infinity,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: value == option ? const Color(0xFFFFDC9A) : appCream,
              ),
              child: Text(optionLabel(option), maxLines: 2),
            ),
          ),
      ],
      child: Container(
        height: 56,
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: appCream,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFE9DDBD)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                optionLabel(value),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Icon(Icons.arrow_drop_down, color: appIconBrown, size: 22),
          ],
        ),
      ),
    );
  }

  InputDecoration _postDropdownDecoration() => InputDecoration(
    filled: true,
    fillColor: appCream,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFFE9DDBD)),
    ),
  );

  InputDecoration _postFieldDecoration({
    required String hint,
    required bool error,
    String? counterText,
    bool alignLabelWithHint = false,
  }) => InputDecoration(
    hintText: hint,
    counterText: counterText,
    alignLabelWithHint: alignLabelWithHint,
    filled: true,
    fillColor: appGray,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    errorText: error
        ? (hint.startsWith('Title')
              ? 'Title is required.'
              : 'Content is required.')
        : null,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(4)),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(4),
      borderSide: const BorderSide(color: Color(0xFF555555)),
    ),
  );

  String _privacyLabel(String privacy) => switch (privacy) {
    'public' => 'Public',
    'family' => 'Family',
    'tribe' => 'Tribe',
    'individual' => 'Individual',
    _ => privacy,
  };

  Widget _buildVoicePostForm() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                initialValue: _speechLocale,
                decoration: _postDropdownDecoration(),
                items: const [
                  DropdownMenuItem(
                    value: 'zh_TW',
                    child: Text('Chinese (Taiwan)'),
                  ),
                  DropdownMenuItem(value: 'en_US', child: Text('English')),
                ],
                onChanged: _isListeningToPost || _isStartingPostSpeech
                    ? null
                    : (value) {
                        if (value != null)
                          setState(() => _speechLocale = value);
                      },
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: appCream,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    Text(
                      _isListeningToPost ? 'Listening...' : 'Speak your prayer',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF26314D),
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: 76,
                      height: 76,
                      child: FilledButton(
                        onPressed: _isStartingPostSpeech
                            ? null
                            : _togglePostSpeech,
                        style: FilledButton.styleFrom(
                          shape: const CircleBorder(),
                          backgroundColor: _isListeningToPost
                              ? const Color(0xFFB63D3D)
                              : appGold,
                          foregroundColor: const Color(0xFF26314D),
                          padding: EdgeInsets.zero,
                        ),
                        child: Icon(
                          _isListeningToPost ? Icons.stop : Icons.mic,
                          size: 34,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SoundWaveform(
                      level: _postSoundLevel,
                      isListening: _isListeningToPost,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _isListeningToPost
                          ? 'Tap to stop'
                          : 'Tap to start speech recognition',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFF59627B)),
                    ),
                    const SizedBox(height: 20),
                    Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(minHeight: 150),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: appGray,
                        border: Border.all(color: const Color(0xFF555555)),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        _voiceTranscript.isEmpty
                            ? 'Your transcription will appear here.'
                            : _voiceTranscript,
                        style: TextStyle(
                          color: _voiceTranscript.isEmpty
                              ? Colors.black54
                              : const Color(0xFF26314D),
                          height: 1.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (_voiceTranscript.isNotEmpty && !_isListeningToPost)
                      TextButton.icon(
                        onPressed: _isStartingPostSpeech
                            ? null
                            : () => setState(() => _voiceTranscript = ''),
                        icon: const Icon(Icons.restart_alt),
                        label: const Text('Re-record'),
                      ),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: FilledButton(
                        onPressed:
                            _voiceTranscript.trim().isEmpty ||
                                _isListeningToPost ||
                                _isStartingPostSpeech
                            ? null
                            : _useVoiceTranscript,
                        style: FilledButton.styleFrom(
                          backgroundColor: appGold,
                          foregroundColor: const Color(0xFF26314D),
                        ),
                        child: const Text('Confirm & edit post'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _onLogout() async {
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm sign out'),
        content: const Text('Are you sure you want to sign out?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (shouldLogout != true) return;
    try {
      await widget.onLogout();
    } catch (error) {
      _showError(error);
    }
  }
}
