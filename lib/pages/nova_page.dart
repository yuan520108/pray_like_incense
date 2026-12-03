import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_theme.dart';
import '../services/nova_service.dart';
import '../widgets/app_bottom_navigation_bar.dart';

class NovaPage extends StatefulWidget {
  final NovaService service;
  const NovaPage({super.key, required this.service});

  @override
  State<NovaPage> createState() => _NovaPageState();
}

class _NovaPageState extends State<NovaPage> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  List<NovaSession> _sessions = [];
  List<NovaMessage> _messages = [];
  NovaSession? _session;
  NovaUsage? _usage;
  String? _sessionId;
  String? _error;
  String? _historyError;
  String? _usageError;
  Timer? _usageTimer;
  Timer? _pollTimer;
  int _generation = 0;
  int _historyGeneration = 0;
  int _page = 1;
  bool _hasNext = false;
  bool _loadingHistory = false;
  bool _loadingChat = false;
  bool _sending = false;
  bool _updatingUsage = false;
  bool _leaving = false;

  NovaMessage? get _pending {
    for (final message in _messages) {
      if (message.role == 'assistant' && message.status == 'pending')
        return message;
    }
    return null;
  }

  bool get _busy => _sending || _loadingChat;
  bool get _locked => _session?.locked == true;
  bool get _canSend =>
      !_busy &&
      !_locked &&
      _pending == null &&
      _usage != null &&
      _usage!.remaining > 0 &&
      _usageError == null;

  @override
  void initState() {
    super.initState();
    _loadHistory();
    _loadUsage();
    _usageTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _loadUsage(),
    );
  }

  @override
  void dispose() {
    _generation++;
    _historyGeneration++;
    _usageTimer?.cancel();
    _pollTimer?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadUsage() async {
    if (_updatingUsage) return;
    _updatingUsage = true;
    try {
      final usage = await widget.service.getUsage();
      if (mounted)
        setState(() {
          _usage = usage;
          _usageError = null;
        });
    } catch (error) {
      if (mounted) setState(() => _usageError = error.toString());
    } finally {
      _updatingUsage = false;
    }
  }

  Future<void> _loadHistory({bool more = false}) async {
    if (_loadingHistory) return;
    final token = ++_historyGeneration;
    final page = more ? _page + 1 : 1;
    setState(() {
      _loadingHistory = true;
      _historyError = null;
    });
    try {
      final result = await widget.service.getSessions(page: page);
      if (!mounted || token != _historyGeneration) return;
      setState(() {
        _sessions = more ? [..._sessions, ...result.items] : result.items;
        _page = page;
        _hasNext = result.hasNext;
      });
    } catch (error) {
      if (mounted && token == _historyGeneration) {
        setState(() => _historyError = error.toString());
      }
    } finally {
      if (mounted && token == _historyGeneration)
        setState(() => _loadingHistory = false);
    }
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _closeDrawer() {
    if (_scaffoldKey.currentState?.isDrawerOpen == true) Navigator.pop(context);
  }

  void _newChat() {
    if (_busy) return;
    _generation++;
    _pollTimer?.cancel();
    _closeDrawer();
    setState(() {
      _session = null;
      _sessionId = null;
      _messages = [];
      _error = null;
      _input.clear();
    });
    _loadUsage();
  }

  Future<void> _openSession(String id) async {
    if (_busy) return;
    _closeDrawer();
    final token = ++_generation;
    _pollTimer?.cancel();
    setState(() {
      _loadingChat = true;
      _error = null;
    });
    try {
      final result = await widget.service.getSession(id);
      if (!mounted || token != _generation) return;
      setState(() {
        _session = result.session;
        _sessionId = result.session.id;
        _messages = result.messages;
        _input.clear();
      });
      _scrollDown();
      _loadUsage();
      final pending = _pending;
      if (pending != null) _poll(id, pending.id, token, 0);
    } catch (error) {
      if (mounted && token == _generation)
        setState(() => _error = error.toString());
    } finally {
      if (mounted && token == _generation) setState(() => _loadingChat = false);
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (!_canSend || text.isEmpty) return;
    final token = _generation;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final receipt = await widget.service.sendMessage(
        text,
        sessionId: _sessionId,
      );
      if (!mounted || token != _generation) return;
      setState(() {
        _sessionId = receipt.sessionId;
        _input.clear();
        _messages = [
          ..._messages,
          NovaMessage(
            id: 'local-${receipt.messageId}',
            role: 'user',
            content: text,
          ),
          NovaMessage(
            id: receipt.messageId,
            role: 'assistant',
            content: '',
            status: 'pending',
          ),
        ];
      });
      _scrollDown();
      _loadUsage();
      _loadHistory();
      _poll(receipt.sessionId, receipt.messageId, token, 0);
    } catch (error) {
      if (!mounted || token != _generation) return;
      setState(() => _error = error.toString());
      _loadUsage();
      if (error is NovaException &&
          [
            'AI_SESSION_ENDED',
            'AI_SESSION_IDLE_EXPIRED',
          ].contains(error.code) &&
          _sessionId != null) {
        _openSessionAfterSend(_sessionId!);
      }
    } finally {
      if (mounted && token == _generation) setState(() => _sending = false);
    }
  }

  Future<void> _openSessionAfterSend(String id) async {
    final token = _generation;
    try {
      final result = await widget.service.getSession(id);
      if (mounted && token == _generation)
        setState(() => _session = result.session);
    } catch (_) {}
  }

  Future<void> _poll(
    String sessionId,
    String messageId,
    int token,
    int attempt,
  ) async {
    if (!mounted || token != _generation) return;
    try {
      final result = await widget.service.getMessage(sessionId, messageId);
      if (!mounted || token != _generation) return;
      setState(() {
        _messages = _messages
            .map((message) => message.id == messageId ? result : message)
            .toList();
      });
      _scrollDown();
      if (result.status != 'pending') {
        _loadUsage();
        _loadHistory();
        return;
      }
      if (attempt >= 59) {
        setState(
          () => _error =
              'Nova is still processing. Refresh this conversation to check again.',
        );
        return;
      }
      _pollTimer = Timer(
        const Duration(seconds: 2),
        () => _poll(sessionId, messageId, token, attempt + 1),
      );
    } catch (error) {
      if (mounted && token == _generation)
        setState(() => _error = error.toString());
    }
  }

  Future<bool> _confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _delete(NovaSession session) async {
    if (_busy ||
        !await _confirm('Delete conversation?', session.title, 'Delete'))
      return;
    if (!mounted) return;
    setState(() => _loadingChat = true);
    try {
      await widget.service.deleteSession(session.id);
      if (!mounted) return;
      setState(() {
        _sessions.removeWhere((item) => item.id == session.id);
        _loadingChat = false;
      });
      if (_sessionId == session.id) _newChat();
      _loadHistory();
    } catch (error) {
      if (mounted) setState(() => _historyError = error.toString());
    } finally {
      if (mounted) setState(() => _loadingChat = false);
    }
  }

  Future<void> _end() async {
    final id = _sessionId;
    if (id == null ||
        _busy ||
        _pending != null ||
        !await _confirm(
          'End conversation?',
          'This conversation will become read-only.',
          'End',
        ))
      return;
    if (!mounted) return;
    setState(() => _loadingChat = true);
    try {
      final session = await widget.service.endSession(id);
      if (mounted) setState(() => _session = session);
      _loadHistory();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loadingChat = false);
    }
  }

  Future<void> _leave([int index = 0]) async {
    if (_leaving) return;
    _leaving = true;
    final confirmed = await _confirm(
      'Leave Nova?',
      'Your conversation will remain in history.',
      'Leave',
    );
    _leaving = false;
    if (!mounted || !confirmed) return;
    _generation++;
    _pollTimer?.cancel();
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, index);
    });
  }

  String _date(DateTime date) {
    final local = date.toLocal();
    return '${local.year}/${local.month.toString().padLeft(2, '0')}/${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  Widget _notice(String text, VoidCallback retry) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: Row(
      children: [
        const Icon(Icons.info_outline, color: appGold, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: appGold, fontSize: 13),
          ),
        ),
        IconButton(
          tooltip: 'Retry',
          onPressed: retry,
          icon: const Icon(Icons.refresh, color: appGold),
        ),
      ],
    ),
  );

  Widget _history() => ColoredBox(
    color: appDarkSurface,
    child: SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Image.asset('assets/icons/Nova_com.png', width: 32, height: 32),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Conversations',
                    style: TextStyle(color: Colors.white, fontSize: 18),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh history',
                  onPressed: _loadingHistory ? null : () => _loadHistory(),
                  icon: const Icon(Icons.refresh, color: Colors.white70),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton.icon(
              onPressed: _busy ? null : _newChat,
              style: OutlinedButton.styleFrom(
                foregroundColor: appGold,
                side: const BorderSide(color: appGold),
              ),
              icon: const Icon(Icons.add),
              label: const Text('New chat'),
            ),
          ),
          if (_historyError != null)
            _notice(_historyError!, () => _loadHistory()),
          Expanded(
            child: ListView(
              children: [
                if (_sessions.isEmpty &&
                    !_loadingHistory &&
                    _historyError == null)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No conversations yet.',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ),
                for (final session in _sessions)
                  ListTile(
                    selected: session.id == _sessionId,
                    selectedTileColor: appSurface,
                    onTap: _busy ? null : () => _openSession(session.id),
                    title: Text(
                      session.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white),
                    ),
                    subtitle: Text(
                      [
                        if (session.locked)
                          session.endedAt != null ? 'Ended' : 'Expired',
                        if (session.preview.isNotEmpty) session.preview,
                        if (session.lastInteractionAt != null)
                          _date(session.lastInteractionAt!),
                      ].join('\n'),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 12,
                      ),
                    ),
                    trailing: IconButton(
                      tooltip: 'Delete conversation',
                      onPressed: _busy ? null : () => _delete(session),
                      icon: const Icon(
                        Icons.delete_outline,
                        color: Colors.white60,
                      ),
                    ),
                  ),
                if (_loadingHistory)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(color: appGold),
                    ),
                  ),
                if (_hasNext && !_loadingHistory)
                  TextButton(
                    onPressed: () => _loadHistory(more: true),
                    child: const Text(
                      'Load more',
                      style: TextStyle(color: appGold),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _bubble(NovaMessage message) {
    final user = message.role == 'user';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        mainAxisAlignment: user
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (user) const SizedBox(width: 40),
          if (!user)
            Padding(
              padding: const EdgeInsets.only(right: 8, top: 4),
              child: Image.asset(
                'assets/icons/Nova_com.png',
                width: 28,
                height: 28,
              ),
            ),
          Flexible(
            flex: 5,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: user ? appGold : appSurface,
                borderRadius: BorderRadius.circular(8),
              ),
              child: message.status == 'pending'
                  ? const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: appGold,
                          ),
                        ),
                        SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            'Nova is thinking...',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (user)
                          SelectableText(
                            message.content,
                            style: const TextStyle(color: appDarkSurface),
                          )
                        else
                          MarkdownBody(
                            data: message.displayContent,
                            selectable: true,
                            styleSheet:
                                MarkdownStyleSheet.fromTheme(
                                  Theme.of(context),
                                ).copyWith(
                                  p: const TextStyle(
                                    color: Colors.white,
                                    height: 1.5,
                                  ),
                                  h1: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                  ),
                                  h2: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                  ),
                                  h3: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                  ),
                                  listBullet: const TextStyle(
                                    color: Colors.white,
                                  ),
                                  code: const TextStyle(
                                    color: appDarkSurface,
                                    backgroundColor: appCream,
                                  ),
                                  a: const TextStyle(color: appGold),
                                ),
                            onTapLink: (_, href, _) async {
                              final uri = Uri.tryParse(href ?? '');
                              if (uri == null ||
                                  !['https', 'http'].contains(uri.scheme))
                                return;
                              try {
                                if (!await launchUrl(
                                      uri,
                                      mode: LaunchMode.externalApplication,
                                    ) &&
                                    mounted) {
                                  setState(
                                    () => _error = 'Unable to open this link.',
                                  );
                                }
                              } catch (_) {
                                if (mounted)
                                  setState(
                                    () => _error = 'Unable to open this link.',
                                  );
                              }
                            },
                          ),
                        if (!user)
                          Align(
                            alignment: Alignment.centerRight,
                            child: IconButton(
                              tooltip: 'Copy reply',
                              iconSize: 16,
                              icon: const Icon(
                                Icons.copy_outlined,
                                color: Colors.white60,
                              ),
                              onPressed: () => Clipboard.setData(
                                ClipboardData(text: message.displayContent),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
          if (!user) const SizedBox(width: 40),
        ],
      ),
    );
  }

  Widget _chat(bool wide) => Column(
    children: [
      SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              if (!wide)
                IconButton(
                  tooltip: 'Conversations',
                  onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                  icon: const Icon(Icons.menu, color: Colors.white),
                ),
              Image.asset('assets/icons/Nova_com.png', width: 36, height: 36),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Nova',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      _session?.title ?? 'AI Assistant',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'New chat',
                onPressed: _busy ? null : _newChat,
                icon: const Icon(Icons.add_comment_outlined, color: appGold),
              ),
              IconButton(
                tooltip: 'Refresh conversation',
                onPressed: _busy
                    ? null
                    : () {
                        _loadUsage();
                        if (_sessionId != null) _openSession(_sessionId!);
                      },
                icon: const Icon(Icons.refresh, color: Colors.white70),
              ),
              if (_sessionId != null)
                IconButton(
                  tooltip: 'End conversation',
                  onPressed: _busy || _locked || _pending != null ? null : _end,
                  icon: const Icon(
                    Icons.stop_circle_outlined,
                    color: Colors.white70,
                  ),
                ),
            ],
          ),
        ),
      ),
      const Divider(height: 1, color: Colors.white24),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _usage == null
                  ? 'Loading usage...'
                  : '${_usage!.remaining} remaining · ${_usage!.used} / ${_usage!.limit} questions',
              style: const TextStyle(color: appGold, fontSize: 13),
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: _usage == null
                  ? null
                  : _usage!.limit > 0
                  ? (_usage!.used / _usage!.limit).clamp(0.0, 1.0)
                  : 0,
              color: appGold,
              backgroundColor: appSurface,
              minHeight: 3,
            ),
            if (_usage?.resetsAt != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Resets at ${_date(_usage!.resetsAt!)}',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
      if (_usageError != null) _notice(_usageError!, _loadUsage),
      if (_error != null)
        _notice(_error!, () {
          if (_sessionId != null) {
            _openSession(_sessionId!);
          } else {
            _loadUsage();
          }
        }),
      if (_locked)
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            _session?.endedAt != null
                ? 'Conversation ended'
                : 'Conversation expired',
            style: const TextStyle(color: appGold),
          ),
        ),
      if (_usage != null && _usage!.remaining == 0)
        const Padding(
          padding: EdgeInsets.all(8),
          child: Text('Usage limit reached', style: TextStyle(color: appGold)),
        ),
      Expanded(
        child: _loadingChat
            ? const Center(child: CircularProgressIndicator(color: appGold))
            : ListView(
                controller: _scroll,
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  if (_messages.isEmpty)
                    _bubble(
                      const NovaMessage(
                        id: 'welcome',
                        role: 'assistant',
                        content:
                            'Hello! I am **Nova**, your AI assistant. How can I help you today?',
                      ),
                    ),
                  ..._messages.map(_bubble),
                ],
              ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _input,
                enabled: _canSend,
                minLines: 1,
                maxLines: 4,
                maxLength: 4000,
                style: const TextStyle(color: Colors.white),
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  hintText: 'Message Nova...',
                  hintStyle: const TextStyle(color: Colors.white54),
                  counterStyle: const TextStyle(color: Colors.white54),
                  filled: true,
                  fillColor: appSurface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: ValueListenableBuilder(
                valueListenable: _input,
                builder: (context, value, child) => IconButton(
                  tooltip: 'Send message',
                  onPressed: _canSend && value.text.trim().isNotEmpty
                      ? _send
                      : null,
                  icon: _sending
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: appGold,
                          ),
                        )
                      : Icon(
                          Icons.send_rounded,
                          color: _canSend && value.text.trim().isNotEmpty
                              ? appGold
                              : Colors.white30,
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _leaving,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) _leave();
    },
    child: LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 800;
        return Scaffold(
          key: _scaffoldKey,
          backgroundColor: appBackground,
          drawer: wide
              ? null
              : Drawer(backgroundColor: appDarkSurface, child: _history()),
          body: Row(
            children: [
              if (wide) SizedBox(width: 280, child: _history()),
              Expanded(child: _chat(wide)),
            ],
          ),
          bottomNavigationBar: AppBottomNavigationBar(
            selectedIndex: 4,
            onSelected: (index) {
              if (index != 4) _leave(index);
            },
          ),
        );
      },
    ),
  );
}
