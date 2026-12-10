import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/nova_service.dart';
import '../widgets/app_bottom_navigation_bar.dart';

const _chatBackground = Color(0xFF1A1A2E);
const _navy = Color(0xFF16213E);
const _sidebar = Color(0xFF0F1419);
const _border = Color(0xFF2D3748);
const _muted = Color(0xFF8B96A5);
const _purple = Color(0xFF7C3AED);
const _purpleLight = Color(0xFFA855F7);
const _online = Color(0xFF10B981);
const _amber = Color(0xFFF59E0B);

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
  bool _drawerOpen = false;
  DateTime _welcomeTime = DateTime.now();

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scaffoldKey.currentState?.openDrawer();
    });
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
    _scaffoldKey.currentState?.closeDrawer();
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
      _welcomeTime = DateTime.now();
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
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: .7),
      builder: (dialogContext) => BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
        child: Dialog(
          backgroundColor: _navy,
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 24,
          ),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: _border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    key: const ValueKey('nova-exit-header'),
                    padding: const EdgeInsets.all(24),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [_purple, _purpleLight],
                      ),
                    ),
                    child: const Text(
                      'Confirm Exit',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(24, 24, 24, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Are you sure you want to leave Nova AI Assistant?',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            height: 1.6,
                          ),
                        ),
                        SizedBox(height: 16),
                        Row(
                          children: [
                            Text('💾', style: TextStyle(fontSize: 20)),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Your conversation will be saved to history',
                                style: TextStyle(
                                  color: _muted,
                                  fontSize: 14,
                                  height: 1.6,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () =>
                                Navigator.pop(dialogContext, false),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: _chatBackground,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              side: const BorderSide(color: _border),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: const Text('Cancel'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [_purple, _purpleLight],
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: TextButton(
                              key: const ValueKey('nova-confirm-exit'),
                              onPressed: () =>
                                  Navigator.pop(dialogContext, true),
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              child: const Text(
                                'Confirm Exit',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    _leaving = false;
    if (!mounted || confirmed != true) return;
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
        const Icon(Icons.info_outline, color: _amber, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: _amber, fontSize: 13),
          ),
        ),
        IconButton(
          tooltip: 'Retry',
          onPressed: retry,
          icon: const Icon(Icons.refresh, color: _amber),
        ),
      ],
    ),
  );

  Widget _portrait() => ClipOval(
    child: Image.asset(
      'assets/icons/Nova_com.png',
      width: 32,
      height: 32,
      fit: BoxFit.cover,
    ),
  );

  // Context actions leave the compact screenshot header uncluttered.
  Future<void> _actions(Offset position, {bool history = false}) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final action = await showMenu<String>(
      context: context,
      color: _navy,
      position: RelativeRect.fromRect(
        position & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        if (history)
          PopupMenuItem(
            value: 'history',
            enabled: !_loadingHistory,
            child: const Text('Refresh history'),
          )
        else ...[
          PopupMenuItem(
            value: 'new',
            enabled: !_busy,
            child: const Text('New Chat'),
          ),
          PopupMenuItem(
            value: 'refresh',
            enabled: !_busy,
            child: const Text('Refresh conversation'),
          ),
          if (_sessionId != null)
            PopupMenuItem(
              value: 'end',
              enabled: !_busy && !_locked && _pending == null,
              child: const Text('End conversation'),
            ),
        ],
      ],
    );
    if (!mounted) return;
    switch (action) {
      case 'history':
        _loadHistory();
      case 'new':
        _newChat();
      case 'refresh':
        _loadUsage();
        if (_sessionId != null) _openSession(_sessionId!);
      case 'end':
        _end();
    }
  }

  Widget _usageCard() => Container(
    key: const ValueKey('nova-usage-card'),
    margin: const EdgeInsets.all(12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment(-1, -0.6),
        end: Alignment(1, 0.6),
        colors: [_purple, _purpleLight],
      ),
      borderRadius: BorderRadius.circular(12),
      boxShadow: [
        BoxShadow(
          color: _purple.withValues(alpha: .3),
          offset: const Offset(0, 4),
          blurRadius: 12,
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text('Usage', style: TextStyle(fontSize: 14)),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .25),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _usage == null
                    ? 'Loading...'
                    : '${_usage!.remaining} Remaining',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: _usage == null
                ? null
                : _usage!.limit > 0
                ? (_usage!.used / _usage!.limit).clamp(0.0, 1.0)
                : 0,
            color: const Color(0xFF4ADE80),
            backgroundColor: Colors.white.withValues(alpha: .2),
            minHeight: 8,
          ),
        ),
        const SizedBox(height: 12),
        Text.rich(
          TextSpan(
            children: _usage == null
                ? const [TextSpan(text: 'Loading usage...')]
                : [
                    TextSpan(
                      text: '${_usage!.used}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextSpan(text: ' / ${_usage!.limit} questions'),
                  ],
          ),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .1),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            _usage?.resetsAt == null
                ? 'ℹ️ Timer starts after ${_usage?.windowHours ?? 24} hours of conversation'
                : 'Resets at ${_date(_usage!.resetsAt!)}',
            style: const TextStyle(fontSize: 12, height: 1.5),
          ),
        ),
      ],
    ),
  );

  Widget _history(bool wide) => Material(
    color: _sidebar,
    child: SafeArea(
      bottom: false,
      child: Column(
        children: [
          Semantics(
            label: 'History actions',
            onLongPress: () => _actions(const Offset(16, 58), history: true),
            child: GestureDetector(
              onLongPressStart: (details) =>
                  _actions(details.globalPosition, history: true),
              onSecondaryTapDown: (details) =>
                  _actions(details.globalPosition, history: true),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: _border)),
                ),
                child: Row(
                  children: [
                    _portrait(),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text('Nova AI', style: TextStyle(fontSize: 16)),
                    ),
                    if (!wide)
                      IconButton(
                        tooltip: 'Close conversations',
                        onPressed: _closeDrawer,
                        icon: const Icon(Icons.chevron_left, color: _muted),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _usageCard(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  child: SizedBox(
                    height: 52,
                    child: ElevatedButton.icon(
                      onPressed: _busy ? null : _newChat,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _purple,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        elevation: 0,
                      ),
                      icon: const Icon(Icons.add, size: 20),
                      label: const Text(
                        'New Chat',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 12, 20, 8),
                  child: Text(
                    'CONVERSATIONS',
                    style: TextStyle(
                      color: _muted,
                      fontSize: 12,
                      letterSpacing: 0,
                    ),
                  ),
                ),
                if (_historyError != null)
                  _notice(_historyError!, () => _loadHistory()),
                if (_sessions.isEmpty &&
                    !_loadingHistory &&
                    _historyError == null)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No conversations yet.',
                      style: TextStyle(color: _muted),
                    ),
                  ),
                for (final session in _sessions)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 2,
                    ),
                    child: Container(
                      key: ValueKey('nova-session-${session.id}'),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border(
                          left: BorderSide(
                            color: session.id == _sessionId
                                ? _purple
                                : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                        ),
                        selected: session.id == _sessionId,
                        selectedTileColor: _navy,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        onTap: _busy ? null : () => _openSession(session.id),
                        onLongPress: _busy ? null : () => _delete(session),
                        leading: const Text(
                          '💬',
                          style: TextStyle(fontSize: 22),
                        ),
                        minLeadingWidth: 18,
                        horizontalTitleGap: 10,
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                session.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            if (session.locked)
                              Container(
                                margin: const EdgeInsets.only(left: 4),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: _amber.withValues(alpha: .2),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  session.endedAt != null ? 'Ended' : 'Expired',
                                  style: const TextStyle(
                                    color: _amber,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        subtitle: Text(
                          session.preview.isEmpty
                              ? 'No messages'
                              : session.preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: _muted, fontSize: 12),
                        ),
                        trailing: IconButton(
                          tooltip: 'Delete conversation',
                          onPressed: _busy ? null : () => _delete(session),
                          padding: EdgeInsets.zero,
                          icon: const Text(
                            '🗑️',
                            style: TextStyle(fontSize: 22),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_loadingHistory)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(color: _purple),
                    ),
                  ),
                if (_hasNext && !_loadingHistory)
                  TextButton(
                    onPressed: () => _loadHistory(more: true),
                    child: const Text(
                      'Load more',
                      style: TextStyle(color: _purpleLight),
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
    final time = message.id == 'welcome'
        ? (_sessionId == null ? _welcomeTime : null)
        : message.createdAt;
    return Padding(
      padding: EdgeInsets.fromLTRB(user ? 16 : 12, 8, user ? 16 : 27, 8),
      child: Row(
        mainAxisAlignment: user
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (user) const SizedBox(width: 40),
          if (!user)
            Padding(
              // Seven pixels keeps the phone bubble at x=51.
              padding: const EdgeInsets.only(right: 7),
              child: _portrait(),
            ),
          Flexible(
            flex: 5,
            child: Column(
              crossAxisAlignment: user
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  label: user ? 'Message' : 'Reply actions',
                  onLongPress: !user && message.status != 'pending'
                      ? () => _copyMenu(message, const Offset(55, 100))
                      : null,
                  child: GestureDetector(
                    onLongPressStart: !user && message.status != 'pending'
                        ? (details) =>
                              _copyMenu(message, details.globalPosition)
                        : null,
                    onSecondaryTapDown: !user && message.status != 'pending'
                        ? (details) =>
                              _copyMenu(message, details.globalPosition)
                        : null,
                    child: Container(
                      key: ValueKey('nova-bubble-${message.id}'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: user ? _purple : _border,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(12),
                          topRight: const Radius.circular(12),
                          bottomLeft: Radius.circular(user ? 12 : 4),
                          bottomRight: Radius.circular(user ? 4 : 12),
                        ),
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
                                    color: _purpleLight,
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
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      height: 1.7,
                                    ),
                                  )
                                else
                                  MarkdownBody(
                                    data: message.displayContent,
                                    // Let the bubble own long press; copying is in its
                                    // context menu rather than competing text selection.
                                    selectable: false,
                                    styleSheet:
                                        MarkdownStyleSheet.fromTheme(
                                          Theme.of(context),
                                        ).copyWith(
                                          p: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 14,
                                            height: 1.7,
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
                                            color: Colors.white,
                                            backgroundColor: _navy,
                                          ),
                                          a: const TextStyle(
                                            color: _purpleLight,
                                          ),
                                        ),
                                    onTapLink: (_, href, _) async {
                                      final uri = Uri.tryParse(href ?? '');
                                      if (uri == null ||
                                          ![
                                            'https',
                                            'http',
                                          ].contains(uri.scheme))
                                        return;
                                      try {
                                        if (!await launchUrl(
                                              uri,
                                              mode: LaunchMode
                                                  .externalApplication,
                                            ) &&
                                            mounted) {
                                          setState(
                                            () => _error =
                                                'Unable to open this link.',
                                          );
                                        }
                                      } catch (_) {
                                        if (mounted)
                                          setState(
                                            () => _error =
                                                'Unable to open this link.',
                                          );
                                      }
                                    },
                                  ),
                              ],
                            ),
                    ),
                  ),
                ),
                if (time != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 4, right: 4, top: 8),
                    child: Text(
                      _time(time),
                      key: ValueKey('nova-time-${message.id}'),
                      style: const TextStyle(fontSize: 11, color: _muted),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _time(DateTime date) {
    final local = date.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    return '${hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')} ${local.hour < 12 ? 'AM' : 'PM'}';
  }

  Future<void> _copyMenu(NovaMessage message, Offset position) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final copy = await showMenu<bool>(
      context: context,
      color: _navy,
      position: RelativeRect.fromRect(
        position & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: const [PopupMenuItem(value: true, child: Text('Copy reply'))],
    );
    if (copy == true)
      await Clipboard.setData(ClipboardData(text: message.displayContent));
  }

  Widget _chat(bool wide) => Column(
    children: [
      SafeArea(
        bottom: false,
        child: Container(
          key: const ValueKey('nova-header'),
          height: 58,
          decoration: const BoxDecoration(
            color: _navy,
            border: Border(bottom: BorderSide(color: _border)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              if (!wide)
                IconButton(
                  tooltip: 'Conversations',
                  onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                  icon: const Text(
                    '☰',
                    style: TextStyle(color: Colors.white, fontSize: 26),
                  ),
                ),
              Expanded(
                child: Semantics(
                  label: 'Conversation header actions',
                  onLongPress: () => _actions(const Offset(55, 58)),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onLongPressStart: (details) =>
                        _actions(details.globalPosition),
                    onSecondaryTapDown: (details) =>
                        _actions(details.globalPosition),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Nova AI Assistant',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          _usage == null
                              ? 'Loading usage...'
                              : 'Online • ${_usage!.remaining} questions remaining',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: _online, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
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
            style: const TextStyle(color: _amber),
          ),
        ),
      if (_usage != null && _usage!.remaining == 0)
        const Padding(
          padding: EdgeInsets.all(8),
          child: Text('Usage limit reached', style: TextStyle(color: _amber)),
        ),
      Expanded(
        child: _loadingChat
            ? const Center(child: CircularProgressIndicator(color: _purple))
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
      Container(
        key: const ValueKey('nova-composer'),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: const BoxDecoration(
          color: _navy,
          border: Border(top: BorderSide(color: _border)),
        ),
        child: Container(
          key: const ValueKey('nova-input-wrapper'),
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: _chatBackground,
            border: Border.all(color: _border),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  enabled: _canSend,
                  minLines: 1,
                  maxLines: 1,
                  maxLength: 4000,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    height: 1.5,
                  ),
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) {
                    if (_canSend && _input.text.trim().isNotEmpty) _send();
                  },
                  decoration: const InputDecoration(
                    hintText: 'Ask Nova anything...',
                    hintStyle: TextStyle(color: _muted, fontSize: 14),
                    counterText: '',
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 4),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 10),
                child: ValueListenableBuilder(
                  valueListenable: _input,
                  builder: (context, value, child) => IconButton(
                    key: const ValueKey('nova-send'),
                    style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      minimumSize: const Size(36, 36),
                      maximumSize: const Size(36, 36),
                      padding: EdgeInsets.zero,
                      backgroundColor: _purple,
                      disabledBackgroundColor: _navy,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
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
                              color: _purpleLight,
                            ),
                          )
                        : Icon(
                            Icons.send,
                            color: _canSend && value.text.trim().isNotEmpty
                                ? Colors.white
                                : _muted,
                            size: 20,
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _leaving && !_drawerOpen,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) {
        if (_drawerOpen) {
          _closeDrawer();
        } else {
          _leave();
        }
      }
    },
    child: LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 800;
        return Scaffold(
          backgroundColor: _chatBackground,
          body: Theme(
            data: Theme.of(context).copyWith(
              brightness: Brightness.dark,
              textTheme: Theme.of(context).textTheme.apply(
                bodyColor: Colors.white,
                displayColor: Colors.white,
              ),
              popupMenuTheme: const PopupMenuThemeData(
                color: _navy,
                textStyle: TextStyle(color: Colors.white),
              ),
            ),
            child: Scaffold(
              key: _scaffoldKey,
              backgroundColor: _chatBackground,
              resizeToAvoidBottomInset: false,
              onDrawerChanged: (open) => setState(() => _drawerOpen = open),
              drawer: wide
                  ? null
                  : Drawer(
                      width: constraints.maxWidth <= 480
                          ? constraints.maxWidth * 2 / 3
                          : 280,
                      shape: const RoundedRectangleBorder(),
                      backgroundColor: _sidebar,
                      child: _history(false),
                    ),
              body: Row(
                children: [
                  if (wide) SizedBox(width: 280, child: _history(true)),
                  Expanded(child: _chat(wide)),
                ],
              ),
            ),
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
