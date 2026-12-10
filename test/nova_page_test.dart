import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pray_like_incense/pages/nova_page.dart';
import 'package:pray_like_incense/services/nova_service.dart';
import 'package:pray_like_incense/widgets/app_bottom_navigation_bar.dart';

class _NovaService extends NovaService {
  int used = 0;
  int sends = 0;
  int deletes = 0;
  int ends = 0;
  List<NovaSession> sessions = [];
  List<NovaMessage> messages = [];
  final reply = Completer<NovaMessage>();
  _NovaService() : super(Dio());

  @override
  Future<NovaUsage> getUsage() async =>
      NovaUsage(used: used, limit: 10, windowHours: 24, resetsAt: null);

  @override
  Future<NovaSessionPage> getSessions({int page = 1}) async =>
      NovaSessionPage(items: sessions, hasNext: false);

  @override
  Future<NovaConversation> getSession(String id) async => NovaConversation(
    session: sessions.firstWhere((session) => session.id == id),
    messages: messages,
  );

  @override
  Future<void> deleteSession(String id) async {
    deletes++;
    sessions = sessions.where((session) => session.id != id).toList();
  }

  @override
  Future<NovaSession> endSession(String id) async {
    ends++;
    return NovaSession(
      id: id,
      title: 'Prayer',
      preview: '',
      expired: false,
      endedAt: DateTime(2026, 12, 10),
      lastInteractionAt: null,
    );
  }

  @override
  Future<NovaChatReceipt> sendMessage(
    String content, {
    String? sessionId,
  }) async {
    sends++;
    return const NovaChatReceipt(
      sessionId: 'session-1',
      messageId: 'message-1',
    );
  }

  @override
  Future<NovaMessage> getMessage(String sessionId, String messageId) =>
      reply.future;
}

void main() {
  const expired = NovaSession(
    id: 'expired',
    title: 'Family prayer',
    preview: '',
    expired: true,
    endedAt: null,
    lastInteractionAt: null,
  );
  const active = NovaSession(
    id: 'active',
    title: 'Prayer',
    preview: '',
    expired: false,
    endedAt: null,
    lastInteractionAt: null,
  );

  testWidgets('phone palette, welcome geometry and composer match Nova', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(384, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: NovaPage(service: _NovaService())),
    );
    await tester.pumpAndSettle();
    final header = find.byKey(const ValueKey('nova-header'));
    expect(find.byType(Drawer).hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Close conversations'));
    await tester.pumpAndSettle();
    expect(tester.getSize(header).height, 58);
    expect(
      (tester.widget<Container>(header).decoration as BoxDecoration).color,
      const Color(0xFF16213E),
    );
    final bubble = find.byKey(const ValueKey('nova-bubble-welcome'));
    expect(tester.getRect(bubble).left, 51);
    expect(tester.getRect(bubble).top, 74);
    expect(tester.getSize(bubble).width, closeTo(306, 1));
    expect(
      (tester.widget<Container>(bubble).decoration as BoxDecoration).color,
      const Color(0xFF2D3748),
    );
    final timestamp = find.byKey(const ValueKey('nova-time-welcome'));
    final initialTime = tester.widget<Text>(timestamp).data;
    expect(tester.getRect(timestamp).left, 55);
    await tester.pump(const Duration(minutes: 1));
    expect(tester.widget<Text>(timestamp).data, initialTime);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.minLines, 1);
    expect(field.maxLines, 1);
    expect(field.textInputAction, TextInputAction.send);
    expect(field.maxLength, 4000);
    expect(field.decoration!.counterText, '');
    expect(field.decoration!.hintText, 'Ask Nova anything...');
    final wrapper = tester.widget<Container>(
      find.byKey(const ValueKey('nova-input-wrapper')),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('nova-input-wrapper'))).height,
      44,
    );
    expect(
      (wrapper.decoration as BoxDecoration).color,
      const Color(0xFF1A1A2E),
    );
    final send = find.byKey(const ValueKey('nova-send'));
    expect(tester.getSize(send), const Size(36, 36));
    expect(
      tester.widget<IconButton>(send).style!.backgroundColor!.resolve({
        WidgetState.disabled,
      }),
      const Color(0xFF16213E),
    );
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.pump();
    expect(
      tester.widget<IconButton>(send).style!.backgroundColor!.resolve({}),
      const Color(0xFF7C3AED),
    );
    await tester.enterText(find.byType(TextField), 'Long message ' * 30);
    await tester.pump();
    expect(
      tester.getSize(find.byKey(const ValueKey('nova-input-wrapper'))).height,
      44,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'drawer usage, real expired badge and undimmed bottom navigation',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service = _NovaService()..sessions = [expired];
      await tester.pumpWidget(MaterialApp(home: NovaPage(service: service)));
      await tester.pumpAndSettle();
      final nav = find.byType(AppBottomNavigationBar);
      final navRect = tester.getRect(nav);
      final navColor = tester
          .widget<ColoredBox>(
            find.descendant(of: nav, matching: find.byType(ColoredBox)).first,
          )
          .color;
      expect(find.byType(Drawer).hitTestable(), findsOneWidget);
      await tester.pumpAndSettle();
      final closeButton = tester.widget<IconButton>(
        find.byWidgetPredicate(
          (widget) =>
              widget is IconButton && widget.tooltip == 'Close conversations',
        ),
      );
      expect((closeButton.icon as Icon).icon, Icons.chevron_left);
      final deleteButton = tester.widget<IconButton>(
        find.byWidgetPredicate(
          (widget) =>
              widget is IconButton && widget.tooltip == 'Delete conversation',
        ),
      );
      expect(deleteButton.icon, isA<Text>());
      expect(tester.getSize(find.byType(Drawer)).width, 260);
      expect(tester.getRect(find.byType(Drawer)).bottom, navRect.top);
      expect(tester.getRect(nav), navRect);
      expect(
        tester
            .widget<ColoredBox>(
              find.descendant(of: nav, matching: find.byType(ColoredBox)).first,
            )
            .color,
        navColor,
      );
      // The scrim belongs to the inner body Scaffold, never the nav owner.
      expect(
        find.ancestor(of: nav, matching: find.byType(Scaffold)),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('bottom-navigation-0')).hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Usage'), findsOneWidget);
      expect(find.text('10 Remaining'), findsOneWidget);
      expect(find.text('0 / 10 questions'), findsOneWidget);
      expect(
        find.text('ℹ️ Timer starts after 24 hours of conversation'),
        findsOneWidget,
      );
      final card = tester.widget<Container>(
        find.byKey(const ValueKey('nova-usage-card')),
      );
      expect(
        ((card.decoration as BoxDecoration).gradient as LinearGradient).colors,
        [const Color(0xFF7C3AED), const Color(0xFFA855F7)],
      );
      expect(find.text('Expired'), findsOneWidget);
      expect(find.text('No messages'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Leave Nova?'), findsNothing);
      expect(find.byType(Drawer).hitTestable(), findsNothing);
      await tester.tap(find.byTooltip('Conversations'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Family prayer'));
      await tester.pumpAndSettle();
      expect(find.text('Conversation expired'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
      expect(find.byKey(const ValueKey('nova-time-welcome')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('end and delete contextual actions still require confirmation', (
    tester,
  ) async {
    final service = _NovaService()..sessions = [active];
    await tester.pumpWidget(MaterialApp(home: NovaPage(service: service)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Prayer'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Nova AI Assistant'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('End conversation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(service.ends, 0);
    await tester.longPress(find.text('Nova AI Assistant'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('End conversation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('End'));
    await tester.pumpAndSettle();
    expect(service.ends, 1);
    expect(find.text('Conversation ended'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete conversation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(service.deletes, 0);
    await tester.tap(find.byTooltip('Delete conversation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(service.deletes, 1);
    expect(find.text('Conversation ended'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'history timestamps are optional and drawer scrolls above keyboard',
    (tester) async {
      tester.view.physicalSize = const Size(390, 500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.viewInsets = const FakeViewPadding(bottom: 160);
      addTearDown(tester.view.resetViewInsets);
      final service = _NovaService()
        ..sessions = [active]
        ..messages = [
          NovaMessage(
            id: 'dated',
            role: 'assistant',
            content: 'Dated reply',
            createdAt: DateTime(2026, 12, 10, 10, 30),
          ),
          const NovaMessage(
            id: 'undated',
            role: 'assistant',
            content: 'Undated reply',
          ),
        ];
      await tester.pumpWidget(MaterialApp(home: NovaPage(service: service)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Conversations'));
      await tester.pumpAndSettle();
      await tester.drag(find.text('Usage'), const Offset(0, -220));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Prayer'));
      await tester.tap(find.text('Prayer'));
      await tester.pumpAndSettle();
      expect(find.text('10:30 AM'), findsOneWidget);
      expect(find.byKey(const ValueKey('nova-time-undated')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final content in [
    'Hi',
    'Please pray for my family',
    List.filled(12, 'Please pray for my family.').join(' '),
  ]) {
    testWidgets(
      'phone chat sends once and renders asynchronous Markdown reply',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final service = _NovaService();
        await tester.pumpWidget(MaterialApp(home: NovaPage(service: service)));
        await tester.pumpAndSettle();
        expect(find.text('Online • 10 questions remaining'), findsOneWidget);
        await tester.tap(find.byTooltip('Close conversations'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), content);
        await tester.pump();
        await tester.tap(find.byTooltip('Send message'));
        await tester.pump();
        expect(service.sends, 1);
        expect(find.text('Nova is thinking...'), findsOneWidget);
        final userBubble = find
            .ancestor(of: find.text(content), matching: find.byType(Container))
            .first;
        expect(tester.getRect(userBubble).right, closeTo(374, 1));
        expect(
          tester.widget<TextField>(find.byType(TextField)).enabled,
          isFalse,
        );
        service.reply.complete(
          const NovaMessage(
            id: 'message-1',
            role: 'assistant',
            content: '**Peace** for your family.',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Copy reply'), findsNothing);
        final replyBubble = find.byKey(const ValueKey('nova-bubble-message-1'));
        expect(tester.getRect(replyBubble).left, closeTo(51, 1));
        expect(tester.getRect(userBubble).right, closeTo(374, 1));
        await tester.longPress(replyBubble);
        await tester.pumpAndSettle();
        expect(find.text('Copy reply'), findsOneWidget);
        await tester.tap(find.text('Copy reply'));
        await tester.pumpAndSettle();
        expect(find.text('Nova is thinking...'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Conversations'));
        await tester.pumpAndSettle();
        expect(find.text('No conversations yet.'), findsOneWidget);
        await tester.tap(find.text('New Chat'));
        await tester.pumpAndSettle();
        expect(find.text(content), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('wide layout shows sidebar and quota blocks submission', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = _NovaService()..used = 10;
    await tester.pumpWidget(MaterialApp(home: NovaPage(service: service)));
    await tester.pumpAndSettle();
    expect(find.text('CONVERSATIONS'), findsOneWidget);
    expect(find.text('Usage limit reached'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('leaving Nova requires confirmation', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => NovaPage(service: _NovaService()),
                ),
              ),
              child: const Text('Open Nova'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Nova'));
    await tester.pumpAndSettle();
    if (find.byTooltip('Close conversations').evaluate().isNotEmpty) {
      await tester.tap(find.byTooltip('Close conversations'));
      await tester.pumpAndSettle();
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Confirm Exit'), findsNWidgets(2));
    expect(
      find.text('Are you sure you want to leave Nova AI Assistant?'),
      findsOneWidget,
    );
    expect(
      find.text('Your conversation will be saved to history'),
      findsOneWidget,
    );
    final exitHeader = tester.widget<Container>(
      find.byKey(const ValueKey('nova-exit-header')),
    );
    expect(
      ((exitHeader.decoration as BoxDecoration).gradient as LinearGradient)
          .colors,
      [const Color(0xFF7C3AED), const Color(0xFFA855F7)],
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(NovaPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nova-confirm-exit')));
    await tester.pumpAndSettle();
    expect(find.text('Open Nova'), findsOneWidget);
  });
}
