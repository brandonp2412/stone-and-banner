import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/cards.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';
import 'package:stone_and_banner/ui/strategy_hand.dart';

import 'action_helpers.dart';
import 'strategy_cards_test.dart' as fixtures;

void main() {
  const current = StrategyCards.currentVersion;
  final cases = [
    for (final card in StrategyCards.definitions) (card, 1),
    for (final track in StrategyDeck.values)
      for (final card in StrategyCards.deckForVersion(track, current).toSet())
        if ({
          'road-to-nowhere',
          'resource-levy',
          'supply-raid',
        }.contains(card.id))
          (card, current),
  ];
  for (final scale in [1.0, 1.6]) {
    for (final (card, version) in cases) {
      testWidgets('${card.name}: choose and confirm at text scale $scale', (
        tester,
      ) async {
        tester.view.physicalSize = scale == 1
            ? const Size(640, 320)
            : const Size(844, 390);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final initial = fixtures.holding(
          fixtures.prepared(cardDeckVersion: version),
          card,
        );
        final accepted = <MatchEvent>[];
        var state = initial;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              brightness: Brightness.dark,
              fontFamily: 'NotoSans',
            ),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (_, refresh) => MatchView(
                  state: state,
                  visibleSeat: initial.active,
                  onEvent: (event) {
                    accepted.add(event);
                    refresh(() => state = MatchEngine.apply(state, event));
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
        await tester.pumpAndSettle();
        await scrollToAction(tester, 'strategy-hand');
        final held = find.byKey(ValueKey('hand-card-${card.id}-0'));
        await tester.ensureVisible(held);
        await tester.pumpAndSettle();
        await tester.tap(held);
        await tester.pumpAndSettle();
        final option = MatchEngine.legalCardPlays(initial, 0).first;
        final play = find.byKey(const ValueKey('card-play'));

        if (StrategyHand.usesMap(card.power)) {
          // Map cards skip the sheet and go straight to their targets.
          expect(find.byKey(const ValueKey('inline-card-panel')), findsNothing);
          expect(
            find.byKey(const ValueKey('cancel-card-map-target')),
            findsOneWidget,
          );
          expect(accepted, isEmpty);
          final anchor = switch (card.power) {
            CardPower.freeRoad ||
            CardPower.sabotageRoad => 'board-edge-${option.vertex}',
            CardPower.moveBandit ||
            CardPower.massExhaust => 'board-tile-${option.tile}',
            CardPower.seizeGood =>
              'board-vertex-${initial.sites.keys.firstWhere((v) => initial.sites[v]!.owner == option.target)}',
            _ => 'board-vertex-${option.vertex}',
          };
          await tester.tapAt(tester.getCenter(find.byKey(ValueKey(anchor))));
          await tester.pumpAndSettle();
          // Offensive cards and rival goods are settled above the tray.
          if (accepted.isEmpty) {
            expect(
              find.byKey(const ValueKey('inline-card-panel')),
              findsOneWidget,
            );
            final receive = find.byKey(
              ValueKey('card-receive-${option.receive?.name}'),
            );
            if (option.receive != null && receive.evaluate().isNotEmpty) {
              await tester.tap(receive);
              await tester.pumpAndSettle();
            }
            if (accepted.isEmpty) {
              await tester.tap(play);
              await tester.pumpAndSettle();
            }
          }
        } else {
          expect(
            find.byKey(const ValueKey('inline-card-panel')),
            findsOneWidget,
          );
          final automatic = MatchEngine.legalCardPlays(initial, 0).length == 1;
          if (option.receive != null) {
            // Cards that take a good play on that tap, so no button shows.
            expect(play, findsNothing);
          } else {
            expect(
              tester.widget<FilledButton>(play).onPressed,
              automatic ? isNotNull : isNull,
            );
          }
          if (option.give != null) {
            await tester.tap(
              find.byKey(ValueKey('resource-tile-${option.give!.name}')),
            );
            await tester.pumpAndSettle();
            expect(
              find.byKey(ValueKey('card-remove-give-${option.give!.name}')),
              findsOneWidget,
            );
          }
          if (option.receive != null) {
            final receive = find.byKey(
              ValueKey('card-receive-${option.receive!.name}'),
            );
            await tester.ensureVisible(receive);
            await tester.pumpAndSettle();
            await tester.tap(receive);
            await tester.pumpAndSettle();
          } else {
            expect(accepted, isEmpty);
            expect(tester.widget<FilledButton>(play).onPressed, isNotNull);
            await tester.tap(play);
            await tester.pumpAndSettle();
          }
          // Picking the good to take plays the card straight away.
          expect(accepted.single.toJson(), option.toJson());
        }
        expect(accepted.single, isA<PlayStrategyCard>());
        expect(state.current.cards, isEmpty);
        expect(find.byKey(const ValueKey('inline-card-panel')), findsNothing);
        expect(find.byType(Dialog), findsNothing);
        fixtures.checkConservation(state);
        fixtures.checkCards(state);
        expect(
          MatchEngine.snapshot(state),
          MatchEngine.snapshot(MatchEngine.apply(initial, accepted.single)),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }
}
