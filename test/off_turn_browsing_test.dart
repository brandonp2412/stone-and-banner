import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';
import 'package:stone_and_banner/ui/trade_market.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'gameplay_hints_enabled': false,
    }),
  );

  for (final size in [const Size(844, 390), const Size(1440, 900)]) {
    testWidgets('off-turn browsing works at $size, actions stay blocked', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final state = tableWithSupplies(withCards: true).copyWith(active: 1);
      final events = <MatchEvent>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'NotoSans', brightness: Brightness.dark),
          home: Scaffold(
            body: MatchView(
              state: state,
              online: true,
              viewingSeat: 0,
              observing: true,
              onEvent: events.add,
            ),
          ),
        ),
      );
      await tester.pump();
      final mobile = size.width < 900;
      if (mobile) {
        await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
        await tester.pump();
      }

      await tester.tap(find.byKey(const ValueKey('match-tab-trade')));
      await tester.pumpAndSettle();
      expect(find.byType(TradeMarket), findsOneWidget);
      expect(find.textContaining('Waiting for Ben'), findsNothing);
      final create = find.byKey(const ValueKey('create-player-offer'));
      expect(create, findsOneWidget);
      await tester.tap(create);
      await tester.pumpAndSettle();
      final submit = find.byKey(const ValueKey('trade-submit'));
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pump();
      expect(find.text("It's not your turn."), findsNothing);
      await tester.tap(submit);
      await tester.pump();
      expect(find.text("It's not your turn."), findsOneWidget);
      expect(events, isEmpty);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('match-tab-cards')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Strategy hand'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('match-tab-realm')));
      await tester.pumpAndSettle();
      expect(find.text('Your realm'), findsNothing);
      expect(find.text('Town Developments'), findsNothing);
      expect(find.byKey(const ValueKey('realm-developments')), findsOneWidget);
      final develop = find.byKey(const ValueKey('develop-innovation'));
      await tester.ensureVisible(develop);
      await tester.tap(develop);

      await tester.tap(find.byKey(const ValueKey('match-tab-build')));
      await tester.pumpAndSettle();
      final road = find.byKey(const ValueKey('build-road'));
      await tester.ensureVisible(road);
      await tester.tap(road);
      expect(events, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
