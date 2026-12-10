import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pray_like_incense/widgets/app_bottom_navigation_bar.dart';

void main() {
  testWidgets('add navigation uses the same sizes as other navigation items', (
    tester,
  ) async {
    for (final selectedIndex in [0, 2]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: AppBottomNavigationBar(
              selectedIndex: selectedIndex,
              onSelected: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (var index = 0; index < 5; index++) {
        final button = find.byKey(ValueKey('bottom-navigation-$index'));
        final background = find.descendant(
          of: button,
          matching: find.byType(AnimatedContainer),
        );
        final image = find.descendant(of: button, matching: find.byType(Image));
        final size = index == selectedIndex ? 48.0 : 42.0;
        expect(tester.getSize(background), Size.square(size));
        expect(tester.getSize(image), const Size.square(20));
      }
    }
  });

  testWidgets('navigation background covers the bottom safe area', (
    tester,
  ) async {
    int? selectedIndex;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(padding: EdgeInsets.only(bottom: 24)),
          child: Scaffold(
            bottomNavigationBar: AppBottomNavigationBar(
              selectedIndex: 0,
              onSelected: (index) => selectedIndex = index,
            ),
          ),
        ),
      ),
    );

    final bar = find.byType(AppBottomNavigationBar);
    expect(tester.getSize(bar).height, 98);
    final background = find
        .descendant(of: bar, matching: find.byType(ColoredBox))
        .first;
    expect(tester.getSize(background).height, 98);
    expect(
      tester.widget<ColoredBox>(background).color,
      const Color(0xFF2D3656),
    );
    final overlay = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.descendant(
        of: bar,
        matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
      ),
    );
    expect(overlay.value.systemNavigationBarContrastEnforced, isFalse);
    expect(overlay.value.systemNavigationBarDividerColor, Colors.transparent);
    final buttons = find.descendant(
      of: bar,
      matching: find.byType(GestureDetector),
    );
    expect(buttons, findsNWidgets(5));
    await tester.tap(buttons.at(1));
    expect(selectedIndex, 1);
    expect(tester.takeException(), isNull);
  });
}
