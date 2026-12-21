import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/cards.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/card_effect.dart';
import 'package:stone_and_banner/ui/card_summary.dart';
import 'package:stone_and_banner/ui/resource_icon.dart';
import 'package:stone_and_banner/ui/strategy_hand.dart';

HeldCard held(StrategyDeck track, String id) => HeldCard(
  track,
  StrategyCards.deckForVersion(track, 4).indexWhere((c) => c.id == id),
  deckVersion: 4,
);

MatchState withHand(List<HeldCard> cards, {int round = 1}) {
  final state = MatchEngine.newGame([
    'Ada',
    'Ben',
    'Cora',
  ], 804).copyWith(phase: MatchPhase.actions, round: round);
  final players = state.players.toList();
  players[state.active] = state.current.copyWith(cards: cards);
  return state.copyWith(players: players);
}

Future<void> show(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

void main() {
  testWidgets('hand cards show effects as icons, not their rules text', (
    tester,
  ) async {
    final state = withHand([held(StrategyDeck.innovation, 'efficient-plans')]);
    final card = state.current.cards.single.definition;
    await show(tester, StrategyHand(state: state));
    expect(find.text(card.name), findsOneWidget);
    expect(find.text(card.description), findsNothing);
    expect(find.text('+1'), findsNWidgets(2));
    final icons = tester
        .widgetList<ResourceIcon>(find.byType(ResourceIcon))
        .map((icon) => icon.resource);
    expect(icons, containsAll([Resource.wood, Resource.brick]));
    expect(find.text('Take 1 wood and 1 brick from the bank.'), findsOneWidget);
  });

  test('every card has a short plain summary', () {
    for (final version in [1, 2, 3, 4]) {
      for (final track in StrategyDeck.values) {
        for (final card in StrategyCards.deckForVersion(track, version)) {
          final summary = cardSummary(card);
          expect(summary, isNot(contains('—')), reason: card.id);
          expect(summary.length, lessThanOrEqualTo(150), reason: card.id);
        }
      }
    }
    final siege = StrategyCards.offensiveDefinitions.firstWhere(
      (card) => card.power == CardPower.siege,
    );
    expect(
      cardSummary(siege),
      startsWith('From round 15, pay 2 ore and 1 coin'),
    );
  });

  testWidgets('hand drops the card draw log and the how-to sentence', (
    tester,
  ) async {
    final state = withHand([held(StrategyDeck.governance, 'rally')]).copyWith(
      lastCardEvent: 'governance · event 3 · tier 4: 0 eligible draw(s).',
    );
    await show(tester, StrategyHand(state: state));
    expect(find.textContaining('eligible draw'), findsNothing);
    expect(find.textContaining('Play a card during your turn'), findsNothing);
  });

  testWidgets('offensive cards show the round they unlock and their cost', (
    tester,
  ) async {
    final state = withHand([held(StrategyDeck.governance, 'village-raid')]);
    final card = state.current.cards.single.definition;
    await show(tester, CardEffect(card: card, state: state, options: const []));
    expect(
      find.text('Round ${MatchEngine.offensiveEarliestRound(card.power)}'),
      findsOneWidget,
    );
    expect(find.text('No target'), findsNothing);
    expect(find.text('−1'), findsOneWidget);
    expect(
      tester.widget<ResourceIcon>(find.byType(ResourceIcon)).resource,
      Resource.ore,
    );
  });

  testWidgets('cards say when they have no target or how many they have', (
    tester,
  ) async {
    final state = withHand([held(StrategyDeck.innovation, 'surveyor')]);
    final card = state.current.cards.single.definition;
    await show(tester, CardEffect(card: card, state: state, options: const []));
    expect(find.text('No target'), findsOneWidget);

    const options = [
      PlayStrategyCard(0, vertex: 3),
      PlayStrategyCard(0, vertex: 7),
      PlayStrategyCard(0, vertex: 9),
    ];
    await show(tester, CardEffect(card: card, state: state, options: options));
    expect(find.text('3'), findsOneWidget);
    expect(find.text('No target'), findsNothing);
  });

  testWidgets('off turn the effect shows without a target count', (
    tester,
  ) async {
    final state = withHand([held(StrategyDeck.innovation, 'surveyor')]);
    await show(tester, StrategyHand(state: state, optionsFor: (_) => null));
    expect(find.text('Free'), findsOneWidget);
    expect(find.text('No target'), findsNothing);
  });
}
