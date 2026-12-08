import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/match.dart';

import 'advanced_test.dart' show draft;

void main() {
  test('saved turns from before offers expired still carry them', () {
    var state = draft(55, 3).copyWith(phase: MatchPhase.actions);
    final give = Resource.values.firstWhere(
      (good) => (state.current.stores[good] ?? 0) > 0,
    );
    final want = Resource.values.firstWhere((good) => good != give);
    state = MatchEngine.apply(state, ProposeTrade(1, give, 1, want, 1));

    expect(MatchEngine.apply(state, const EndTurn()).offers, isEmpty);
    expect(
      MatchEngine.apply(state, const EndTurn(expiresOffers: false)).offers,
      hasLength(1),
    );
  });

  test('a saved log that played past a background discard still loads', () {
    // Seed and moves are driven through the reducer's replay path, which is
    // the only one allowed to skip an unfinished discard.
    for (var seed = 1; seed < 400; seed++) {
      var state = MatchEngine.newGame(['Ada', 'Ben', 'Cora'], seed);
      while (state.phase == MatchPhase.setupVillage ||
          state.phase == MatchPhase.setupRoad) {
        state = MatchEngine.apply(state, MatchEngine.idleEvent(state)!);
      }
      for (var turn = 0; turn < 120; turn++) {
        if (state.phase == MatchPhase.finished) break;
        if (state.phase == MatchPhase.roll) {
          final (a, b) = MatchEngine.expectedDice(state);
          state = MatchEngine.apply(
            state,
            RollDice(a, b, parallelDiscards: true),
          );
          if (state.pendingDiscards.isNotEmpty &&
              !state.pendingDiscards.containsKey(state.active)) {
            final tile = (state.banditTile + 1) % state.board.tiles.length;
            final replay = jsonDecode(
              MatchEngine.exportReplay(state),
            ) as Map<String, dynamic>;
            final victims = MatchEngine.banditVictims(state, tile);
            final move = MoveBandit(
              tile,
              victim: victims.isEmpty ? null : victims.first,
            );
            expect(() => MatchEngine.apply(state, move), throwsStateError);
            (replay['events'] as List).add(move.toJson());
            final restored = MatchEngine.importReplay(jsonEncode(replay));
            expect(restored.events, hasLength(state.events.length + 1));
            return;
          }
        } else {
          state = MatchEngine.apply(state, MatchEngine.idleEvent(state)!);
        }
      }
    }
    fail('No seed produced a rival-only discard.');
  });
}
