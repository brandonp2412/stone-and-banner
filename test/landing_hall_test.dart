import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/ui/landing_hall.dart';

void main() {
  for (final size in [const Size(360, 780), const Size(780, 360)]) {
    testWidgets('cover fills system inset and actions have icons at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 28, bottom: 24);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      void noop() {}
      await tester.pumpWidget(
        MaterialApp(
          home: LandingHall(
            onNew: noop,
            onSettings: noop,
            onContinue: noop,
            onReconnect: noop,
            onRules: noop,
            onImport: noop,
            onHistory: noop,
            onLan: noop,
            onP2p: noop,
            onFriends: noop,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final artwork = find.byWidgetPredicate(
        (w) => w is Image && w.semanticLabel == 'Stone & Banner emblem',
      );
      final rect = tester.getRect(artwork);
      expect(rect.top, 0);
      expect(rect.left, 0);
      if (size.width < size.height) expect(rect.width, size.width);
      for (final id in [
        'home-reconnect',
        'home-continue',
        'home-new-match',
        'home-multiplayer',
        'home-friends',
        'home-rules',
        'home-history',
        'home-import',
        'home-settings',
        'home-p2p',
      ]) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey(id)),
            matching: find.byType(Icon),
          ),
          findsOneWidget,
        );
      }
      for (final entry in {
        'home-continue': 'Continue',
        'home-new-match': 'Play offline',
        'home-multiplayer': 'Multiplayer',
      }.entries) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey(entry.key)),
            matching: find.text(entry.value),
          ),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('home-new-match')),
          matching: find.byIcon(Icons.sports_esports_outlined),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
