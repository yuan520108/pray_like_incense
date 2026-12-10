import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pray_like_incense/services/activities_service.dart';
import 'package:pray_like_incense/services/media_service.dart';
import 'package:pray_like_incense/widgets/activities_panel.dart';

class _ActivitiesService extends ActivitiesService {
  final List<int> requestedPages = [];
  _ActivitiesService() : super(Dio());
  TribeActivity _item(int page) => TribeActivity(
    id: 'activity-$page',
    tribeCode: 1,
    title: 'Prayer meeting $page',
    location: 'Church',
    eventDate: '2026-12-25',
    eventClock: '19:30',
    description: 'Join our prayer meeting',
    status: 'published',
    publishedAt: DateTime(2026, 12, 1),
    creator: null,
    coverImageUrl: null,
    imageUrls: [],
  );
  @override
  Future<ActivityPage> getPage({required int tribeCode, int page = 1}) async {
    requestedPages.add(page);
    return ActivityPage(items: [_item(page)], page: page, hasNext: page == 1);
  }

  @override
  Future<TribeActivity> getActivity(String id) async => _item(1);
}

void main() {
  testWidgets(
    'activity list displays details, paginates and opens validated form',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service = _ActivitiesService();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ActivitiesPanel(
              tribeCode: 1,
              service: service,
              mediaService: MediaService(Dio()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Prayer meeting 1'), findsOneWidget);
      expect(find.text('Join our prayer meeting'), findsOneWidget);
      final panelRect = tester.getRect(find.byType(ActivitiesPanel));
      final createRect = tester.getRect(find.byTooltip('Create activity'));
      expect(createRect.right, closeTo(panelRect.right - 12, 0.01));
      expect(createRect.bottom, closeTo(panelRect.bottom - 12, 0.01));
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Prayer meeting 2'), findsOneWidget);
      await tester.tap(find.text('Previous'));
      await tester.pumpAndSettle();
      expect(service.requestedPages, [1, 2, 1]);
      await tester.tap(find.byTooltip('Create activity'));
      await tester.pumpAndSettle();
      expect(find.text('New promotional activity'), findsOneWidget);
      await tester.ensureVisible(find.text('Create activity'));
      await tester.tap(find.text('Create activity'));
      await tester.pumpAndSettle();
      expect(find.text('Enter the event name'), findsOneWidget);
      expect(find.text('Enter the event location'), findsOneWidget);
      await tester.enterText(
        find.byType(TextFormField).first,
        'Unsaved activity',
      );
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Discard activity?'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('Prayer meeting 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
