import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/cards.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/strategy_hand.dart';
import 'package:stone_and_banner/ui/labels.dart';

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
                builder: (_, refresh) => SingleChildScrollView(
                  child: StrategyHand(
                    state: state,
                    onEvent: (event) {
                      accepted.add(event);
                      refresh(() => state = MatchEngine.apply(state, event));
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('hand-card-${card.id}-0')));
        await tester.pumpAndSettle();
        final option = MatchEngine.legalCardPlays(initial, 0).first;
        final targetLabel = switch (card.power) {
          CardPower.freeRoad => 'Build road on edge ${option.vertex! + 1}',
          CardPower.freeFort => 'Fortify junction ${option.vertex! + 1}',
          CardPower.activate =>
            'Activate Guard at junction ${option.vertex! + 1}',
          CardPower.promote =>
            'Promote Guard at junction ${option.vertex! + 1}',
          CardPower.exhaust =>
            'Stand down rival Guard at junction ${option.vertex! + 1}',
          CardPower.moveBandit =>
            'Move Bandit to hex ${option.tile! + 1} '
                '(${terrainLabel(initial.board.tiles[option.tile!].land)})',
          _ => null,
        };
        if (targetLabel != null) expect(find.text(targetLabel), findsOneWidget);
        final confirm = find.byKey(const ValueKey('card-play'));
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        expect(accepted, isEmpty);
        final group = switch (card.power) {
          CardPower.seizeGood => 'player-${option.target}',
          CardPower.swap ||
          CardPower.portSwap ||
          CardPower.leverageSwap => 'give-${option.give!.name}',
          _ => null,
        };
        if (group != null) {
          final groupTile = find.byKey(ValueKey('card-group-$group'));
          await tester.ensureVisible(groupTile);
          await tester.tap(groupTile);
          await tester.pumpAndSettle();
        }
        final target = find.byKey(
          ValueKey(
            'card-option-${option.vertex ?? '-'}-${option.tile ?? '-'}-'
            '${option.target ?? '-'}-${option.give?.name ?? '-'}-${option.receive?.name ?? '-'}',
          ),
        );
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect(accepted.single, isA<PlayStrategyCard>());
        expect(state.current.cards, isEmpty);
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
