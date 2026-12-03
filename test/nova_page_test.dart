import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pray_like_incense/pages/nova_page.dart';
import 'package:pray_like_incense/services/nova_service.dart';

class _NovaService extends NovaService {
  int used = 0;
  int sends = 0;
  final reply = Completer<NovaMessage>();
  _NovaService() : super(Dio());

  @override
  Future<NovaUsage> getUsage() async =>
      NovaUsage(used: used, limit: 10, windowHours: 24, resetsAt: null);

  @override
  Future<NovaSessionPage> getSessions({int page = 1}) async =>
      const NovaSessionPage(items: [], hasNext: false);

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
        expect(find.text('10 remaining · 0 / 10 questions'), findsOneWidget);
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
        expect(find.byTooltip('Copy reply'), findsOneWidget);
        final replyBubble = find
            .ancestor(
              of: find.byTooltip('Copy reply'),
              matching: find.byType(Container),
            )
            .first;
        expect(tester.getRect(replyBubble).left, closeTo(52, 1));
        expect(tester.getRect(userBubble).right, closeTo(374, 1));
        expect(find.text('Nova is thinking...'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Conversations'));
        await tester.pumpAndSettle();
        expect(find.text('No conversations yet.'), findsOneWidget);
        await tester.tap(find.text('New chat'));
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
    expect(find.text('Conversations'), findsOneWidget);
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
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Leave Nova?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(NovaPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(find.text('Open Nova'), findsOneWidget);
  });
}
