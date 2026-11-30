import 'dart:convert';
import 'dart:io';

import 'package:stone_and_banner/engine/ai.dart';
import 'package:stone_and_banner/engine/cards.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/heuristic_ai.dart';
import 'package:stone_and_banner/engine/match.dart';

void main(List<String> args) {
  final games = args.isEmpty ? 4 : int.parse(args.first);
  for (final difficulty in BotDifficulty.values) {
    for (final version in [3, 4]) {
      final played = <String, int>{};
      var finished = 0, rounds = 0, minSites = 999, steps = 0, canceled = 0;
      for (var seed = 601; seed < 601 + games; seed++) {
        var state = MatchEngine.newGame(
          ['A', 'B', 'C'],
          seed,
          boardSeed: seed * 7 + 11,
          cardDeckVersion: version,
        );
        for (
          var n = 0;
          n < 5000 && state.round <= 60 && state.phase != MatchPhase.finished;
          n++
        ) {
          final seat = state.actingSeat;
          final bot = HeuristicAi(
            difficulty: difficulty,
            track: StrategyDeck.values[(seat + seed) % 3],
          );
          final event = bot.choose(state)!;
          if (event is PlayStrategyCard) {
            final card = state.current.cards[event.handIndex].definition;
            played.update(card.id, (n) => n + 1, ifAbsent: () => 1);
          }
          if (event is RespondTactical &&
              event.choice == TacticalChoice.counter &&
              state.tactical?.card != null &&
              StrategyCards.isOffensive(
                state
                    .current
                    .cards[state.tactical!.card!.handIndex]
                    .definition
                    .power,
              )) {
            canceled++;
          }
          state = AiActionAdapter.applySelected(
            state,
            AiActionAdapter.observe(state, seat),
            event,
          );
          steps++;
          if (state.round > 1) {
            for (var i = 0; i < 3; i++) {
              final sites = state.sites.values
                  .where((s) => s.owner == i)
                  .length;
              if (sites < minSites) minSites = sites;
              if (sites < 2) {
                throw StateError('Seat lost starting settlement floor');
              }
            }
          }
        }
        if (state.phase == MatchPhase.finished) finished++;
        if (state.phase != MatchPhase.finished && state.round <= 60) {
          throw StateError('Step limit');
        }
        rounds += state.round;
        final replayed = MatchEngine.importReplay(
          MatchEngine.exportReplay(state),
        );
        if (MatchEngine.snapshot(replayed) != MatchEngine.snapshot(state)) {
          throw StateError('Replay mismatch: $version $difficulty seed $seed');
        }
      }
      stdout.writeln(
        jsonEncode({
          'difficulty': difficulty.name,
          'version': version,
          'games': games,
          'finished': finished,
          'meanRounds': rounds / games,
          'minSites': minSites,
          'steps': steps,
          'totalCards': played.values.fold<int>(0, (a, b) => a + b),
          'offensive': {
            for (final card in StrategyCards.offensiveDefinitions)
              card.id: played[card.id] ?? 0,
          },
          'canceled': canceled,
        }),
      );
    }
  }
}
