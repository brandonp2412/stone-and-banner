import 'package:material_ui/material_ui.dart';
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
      expect(tester.widget<FilledButton>(create).onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('match-tab-cards')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('strategy-hand')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('match-tab-realm')));
      await tester.pumpAndSettle();
      expect(find.text('Your realm'), findsNothing);
      expect(find.text('Town Developments'), findsNothing);
      expect(find.byKey(const ValueKey('realm-developments')), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Develop innovation'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Develop innovation'),
            )
            .onPressed,
        isNull,
      );

      await tester.tap(find.byKey(const ValueKey('match-tab-build')));
      await tester.pumpAndSettle();
      final road = find.widgetWithText(OutlinedButton, 'Road');
      expect(road, findsOneWidget);
      expect(tester.widget<OutlinedButton>(road).onPressed, isNull);
      expect(events, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
