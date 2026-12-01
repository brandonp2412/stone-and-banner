import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/ai.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/bot_emotes.dart';
import 'package:stone_and_banner/engine/heuristic_ai.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/cards.dart';
import 'package:stone_and_banner/engine/match.dart';

import 'ai_cards_reactions_test.dart' show cards, stock;

void main() {
  const ai = HeuristicAi();

  MatchState fixture(BotTemperament type, {int seat = 0}) {
    final seed = Iterable<int>.generate(1000)
        .firstWhere((seed) => BotEmotes.personality(seed, seat) == type);
    return MatchEngine.newGame(
      ['A', 'B', 'C'],
      42,
      boardSeed: seed,
      cardDeckVersion: StrategyCards.currentVersion,
    ).copyWith(phase: MatchPhase.actions, active: seat);
  }

  test('gameplay and emotes use the same stable personality across turns', () {
    for (final type in BotTemperament.values) {
      for (final seat in [0, 1, 2]) {
        final state = fixture(type, seat: seat);
        final later = state.copyWith(round: 10, turnSerial: 50);
        expect(ai.personality(state), type);
        expect(ai.personality(later), type);
        expect(AiActionAdapter.observe(later, seat).personality, type);
      }
    }
  });

  test('actual hard AI favors economy or aggression with identical hands', () {
    for (final type in [BotTemperament.reserved, BotTemperament.competitive]) {
      var state = fixture(type);
      state = cards(state, 0, [
        for (final (track, id) in [
          (StrategyDeck.innovation, 'efficient-plans'),
          (StrategyDeck.governance, 'royal-audit'),
        ])
          HeldCard(
            track,
            StrategyCards.deckForVersion(
              track,
              StrategyCards.currentVersion,
            ).indexWhere((c) => c.id == id),
            deckVersion: StrategyCards.currentVersion,
          ),
      ]);
      state = stock(state, 1, {Resource.wood: 1});
      state = stock(state, 2, {Resource.brick: 1});
      final move = ai.choose(state);
      expect(move, isA<PlayStrategyCard>());
      expect(
        (move as PlayStrategyCard).handIndex,
        type == BotTemperament.reserved ? 0 : 1,
      );
      expect(ai.choose(state)!.toJson(), move.toJson());
      final view = AiActionAdapter.observe(state, 0);
      expect(
        () => AiActionAdapter.applySelected(state, view, move),
        returnsNormally,
      );
    }
  });

  test('friendly bots seek more trading turns than reserved bots', () {
    final base = fixture(BotTemperament.friendly);
    var friendly = 0;
    var reserved = 0;
    for (var round = 1; round <= 200; round++) {
      final view = AiActionAdapter.observe(base.copyWith(round: round), 0);
      if (view.triesPersonalityTrade(BotTemperament.friendly)) friendly++;
      if (view.triesPersonalityTrade(BotTemperament.reserved)) reserved++;
    }
    expect(friendly, greaterThan(reserved * 2));
  });
}
