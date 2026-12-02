import 'dart:convert';
import 'dart:io';

import 'package:stone_and_banner/engine/balance.dart';
import 'package:stone_and_banner/engine/heuristic_ai.dart';
import 'package:stone_and_banner/engine/match.dart';

void main(List<String> args) {
  final count = args.isEmpty ? 20 : int.parse(args.first);
  final variants = {
    'old': MatchBalance.previousBaseline,
    'skip_next_seven': const MatchBalance(
      reworkedRealmRewards: true,
      discardConsecutiveSevenProtection: true,
    ),
    'eight_goods': const MatchBalance(
      reworkedRealmRewards: true,
      discardConsecutiveSevenProtection: true,
      baseHandCapacity: 8,
    ),
    'nine_goods': const MatchBalance(
      reworkedRealmRewards: true,
      discardConsecutiveSevenProtection: true,
      baseHandCapacity: 9,
    ),
    'eight_16': const MatchBalance(
      reworkedRealmRewards: true,
      discardConsecutiveSevenProtection: true,
      baseHandCapacity: 8,
      renownTarget: 16,
    ),
    'nine_16': const MatchBalance(
      reworkedRealmRewards: true,
      discardConsecutiveSevenProtection: true,
      baseHandCapacity: 9,
      renownTarget: 16,
    ),
    'eight_17': const MatchBalance(
      reworkedRealmRewards: true,
      discardConsecutiveSevenProtection: true,
      baseHandCapacity: 8,
      renownTarget: 17,
    ),
    'nine_17': const MatchBalance(
      reworkedRealmRewards: true,
      discardConsecutiveSevenProtection: true,
      baseHandCapacity: 9,
      renownTarget: 17,
    ),
  };
  for (final variant in variants.entries.where(
    (entry) => args.length < 2 || args[1].split(',').contains(entry.key),
  )) {
    var turns = 0, thefts = 0, discards = 0, goodsDiscarded = 0;
    var repeats = 0,
        finished = 0,
        sevens = 0,
        staleDeclines = 0,
        repeatDiscards = 0;
    for (var i = 0; i < count; i++) {
      var s = MatchEngine.newGame(
        ['A', 'B', 'C', 'D'],
        1000 + i,
        balance: variant.value,
        cardDeckVersion: 4,
      );
      int? last;
      var previous = <int>{};
      var current = <int>{};
      for (
        var step = 0;
        s.round <= 70 && s.phase != MatchPhase.finished;
        step++
      ) {
        if (step >= 15000) throw StateError('Event limit');
        var event = const HeuristicAi().choose(s)!;
        MatchState next;
        try {
          next = MatchEngine.apply(s, event);
        } on StateError catch (error) {
          if (event is! RespondTrade ||
              !event.accept ||
              !error.message.toString().contains('Decline instead.')) {
            rethrow;
          }
          event = RespondTrade(event.player, false, offerId: event.offerId);
          next = MatchEngine.apply(s, event);
          staleDeclines++;
        }
        if (event is RollDice && event.first + event.second == 7) {
          sevens++;
          previous = current;
          current = {};
        }
        if (event is DiscardResources) {
          discards++;
          if (previous.contains(event.player)) repeatDiscards++;
          current.add(event.player);
          goodsDiscarded += event.goods.values.fold(0, (a, b) => a + b);
        }
        final victim = switch (event) {
          MoveBandit() when next.tactical == null => event.victim,
          RespondTactical() || TimeoutTactical()
              when s.tactical?.kind == TacticalKind.bandit =>
            s.tactical?.bandit?.victim,
          _ => null,
        };
        if (victim != null &&
            MatchEngine.resourceHandSize(next, victim) <
                MatchEngine.resourceHandSize(s, victim)) {
          thefts++;
          if (last == victim) repeats++;
          last = victim;
        }
        s = next;
      }
      turns += s.turnSerial;
      if (s.phase == MatchPhase.finished) finished++;
      final restored = MatchEngine.importReplay(MatchEngine.exportReplay(s));
      if (MatchEngine.snapshot(restored) != MatchEngine.snapshot(s)) {
        throw StateError('Replay mismatch');
      }
    }
    stdout.writeln(
      jsonEncode({
        'variant': variant.key,
        'matches': count,
        'finished': finished,
        'meanTurns': turns / count,
        'sevens': sevens,
        'theftsPer100Turns': thefts * 100 / turns,
        'repeatThefts': repeats,
        'repeatDiscards': repeatDiscards,
        'staleDeclines': staleDeclines,
        'thefts': thefts,
        'discardsPer100Turns': discards * 100 / turns,
        'goodsDiscardedPer100Turns': goodsDiscarded * 100 / turns,
      }),
    );
  }
}
