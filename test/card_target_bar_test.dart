import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/cards.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

MatchState _withSurveyor() {
  final state = tableWithSupplies().copyWith(cardDeckVersion: 2);
  final deck = StrategyCards.expandedDeck(StrategyDeck.innovation);
  final index = deck.indexWhere((card) => card.id == 'surveyor');
  final players = state.players.toList();
  players[0] = players[0].copyWith(
    cards: [HeldCard(StrategyDeck.innovation, index)],
  );
  return state.copyWith(players: players);
}

Future<void> _pump(WidgetTester tester, Size size, MatchState state) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MatchView(state: state, visibleSeat: 0, onEvent: (_) {}),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  for (final size in const [Size(1440, 900), Size(412, 915)]) {
    testWidgets('a map card shows one slim target bar at $size', (
      tester,
    ) async {
      await _pump(tester, size, _withSurveyor());
      if (size.width < 600) {
        await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
        await tester.pumpAndSettle();
      } else {
        await tester.tap(find.byKey(const ValueKey('match-tab-cards')));
        await tester.pumpAndSettle();
      }
      final card = find.byKey(const ValueKey('hand-card-surveyor-0'));
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('inline-card-panel')), findsNothing);
      expect(find.byKey(const ValueKey('card-target-bar')), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('card-target-hint')))
            .data,
        'Tap a glowing road',
      );
      expect(
        find.byKey(const ValueKey('cancel-card-map-target')),
        findsOneWidget,
      );

      // Discarding from the bar still asks before the card is lost.
      await tester.tap(find.byKey(const ValueKey('card-target-discard')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('card-target-bar')), findsNothing);
      expect(
        find.byKey(const ValueKey('card-confirm-discard')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
