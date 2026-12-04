import 'dart:io';

import 'package:stone_and_banner/engine/ai.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/heuristic_ai.dart';
import 'package:stone_and_banner/engine/match.dart';

/// Produce an independent, repeatable match for public screenshots.
/// Every placement and turn passes through the normal engine reducer.
const screenshotScenes = [
  'board',
  'setup',
  'roll',
  'cards',
  'bank',
  'finished',
];

void main(List<String> args) {
  stdout.write(generateScreenshotReplay(args.isEmpty ? 'board' : args.single));
}

/// Search a small deterministic set of matches. A changed bot strategy may
/// never reach a particular scene in one match; an illegal reducer event is
/// still a real failure and is never caught or ignored.
String generateScreenshotReplay(String scene) {
  if (!screenshotScenes.contains(scene)) throw ArgumentError.value(scene);
  for (final seed in [987654, 987655, 987656, 987657]) {
    final replay = _replayForSeed(scene, seed);
    if (replay != null) return replay;
  }
  throw StateError('Screenshot scene $scene not reached in any of 4 seeds.');
}

String? _replayForSeed(String scene, int seed) {
  var state = MatchEngine.newGame(
    ['Rowan', 'Elara', 'Mira'],
    seed,
    cardDeckVersion: 2,
  );
  const policy = HeuristicAi();
  for (var step = 0; step < 10000; step++) {
    final board =
        state.round >= 6 &&
        state.active == 0 &&
        state.phase == MatchPhase.actions &&
        state.tactical == null &&
        !state.blocksTurnForDiscard &&
        state.pendingDiscards.isEmpty;
    final ready = switch (scene) {
      'setup' => state.phase == MatchPhase.setupVillage,
      'roll' =>
        state.round >= 2 && state.active == 0 && state.phase == MatchPhase.roll,
      'cards' => board && state.players[0].cards.isNotEmpty,
      'bank' =>
        board &&
            Resource.values.any(
              (good) =>
                  (state.current.stores[good] ?? 0) >=
                  MatchEngine.tradeRate(state, state.active, good),
            ),
      'finished' => state.phase == MatchPhase.finished,
      'board' => board,
      _ => throw ArgumentError.value(scene),
    };
    if (ready) {
      // Resolve outstanding offers so imports open on the board rather than
      // an incoming-trade dialog. These are ordinary, recorded responses.
      for (final offer
          in (state.phase == MatchPhase.actions ? state.offers.toList() : [])) {
        if (offer.proposer == state.active) {
          state = MatchEngine.apply(state, WithdrawTrade(offer.id));
        } else if (offer.canRespond(state.active)) {
          state = MatchEngine.apply(
            state,
            RespondTrade(state.active, false, offerId: offer.id),
          );
        }
      }
      final replay = MatchEngine.exportReplay(state);
      if (MatchEngine.snapshot(MatchEngine.importReplay(replay)) !=
          MatchEngine.snapshot(state)) {
        throw StateError('Screenshot replay did not reconstruct its state.');
      }
      return replay;
    }
    if (state.phase == MatchPhase.finished) return null;
    final event = policy.choose(state);
    if (event == null) throw StateError('Screenshot match has no legal move.');
    state = MatchEngine.apply(
      state,
      AiActionAdapter.settleTradeResponse(state, event),
    );
  }
  return null;
}
