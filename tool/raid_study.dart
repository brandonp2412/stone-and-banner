import 'dart:convert';
import 'dart:io';

import 'package:stone_and_banner/engine/ai.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/heuristic_ai.dart';
import 'package:stone_and_banner/engine/match.dart';

/// Hard-bot raid study: who spends on defence, and who the fleet hits.
///
/// Usage: dart run tool/raid_study.dart FIRST_SEED COUNT old|new|mixed
///
/// old: always-hit-the-leader raids and always-defend Hard bots. new: drawn
/// raids and raid-aware Hard bots. mixed: drawn raids, alternating bots.
/// A player "leads" when no Town or Capital owner has more Renown.
void main(List<String> args) {
  final first = args.isNotEmpty ? int.parse(args[0]) : 1;
  final count = args.length > 1 ? int.parse(args[1]) : 100;
  final mode = args.length > 2 ? args[2] : 'new';
  const seatCounts = [3, 4];
  const aware = HeuristicAi(), legacy = HeuristicAi(raidAware: false);
  var awareWins = 0, legacyWins = 0, awareSeats = 0, legacySeats = 0;
  final names = ['Ada', 'Ben', 'Cora', 'Dov', 'Eli', 'Fay'];
  var leaderDefence = 0, otherDefence = 0;
  var leaderTurns = 0, otherTurns = 0;
  var raids = 0, leaderHit = 0, otherHit = 0, defended = 0;
  var finished = 0, rounds = 0, games = 0;
  for (final seats in seatCounts) {
    for (var seed = first; seed < first + count; seed++) {
      var state = MatchEngine.newGame(
        names.sublist(0, seats),
        seed,
        weightedRaidsFromEvent: mode == 'old' ? 1 << 30 : 0,
      );
      // Mixed tables swap which seats are aware on alternate seeds.
      bool isAware(int seat) =>
          mode == 'new' || (mode == 'mixed' && (seat + seed).isEven);
      var lastTurn = -1;
      for (var i = 0; i < 6000 && state.phase != MatchPhase.finished; i++) {
        final event = (isAware(state.actingSeat) ? aware : legacy).choose(
          state,
        );
        if (event == null) break;
        final actor = state.actingSeat;
        final leaders = _leaders(state);
        final hasTown = state.sites.values.any(
          (s) => s.owner == actor && s.structure != Structure.village,
        );
        if (state.phase == MatchPhase.actions &&
            state.tactical == null &&
            hasTown &&
            state.turnSerial != lastTurn) {
          lastTurn = state.turnSerial;
          if (leaders.contains(actor)) {
            leaderTurns++;
          } else {
            otherTurns++;
          }
        }
        final defence =
            event is RecruitGuard ||
            event is ActivateGuard ||
            event is PromoteGuard ||
            event is FortifyTown ||
            (event is RespondTactical && event.choice == TacticalChoice.aid);
        if (defence && hasTown) {
          if (leaders.contains(actor)) {
            leaderDefence++;
          } else {
            otherDefence++;
          }
        }
        final before = state;
        final view = AiActionAdapter.observe(state, actor);
        state = AiActionAdapter.applySelected(state, view, event);
        if (event is ResolveInvasion) {
          if (state.lastInvasion.startsWith('Defended')) defended++;
          for (final entry in before.sites.entries) {
            final after = state.sites[entry.key]!;
            final lostFort =
                before.fortified.contains(entry.key) &&
                !state.fortified.contains(entry.key);
            if (after.structure != entry.value.structure || lostFort) {
              raids++;
              if (leaders.contains(entry.value.owner)) {
                leaderHit++;
              } else {
                otherHit++;
              }
            }
          }
        }
      }
      games++;
      rounds += state.round;
      final winner = MatchEngine.winner(state);
      if (winner != null) finished++;
      for (var seat = 0; seat < seats; seat++) {
        if (isAware(seat)) {
          awareSeats++;
          if (winner == seat) awareWins++;
        } else {
          legacySeats++;
          if (winner == seat) legacyWins++;
        }
      }
    }
  }
  String pct(int a, int b) =>
      b == 0 ? '-' : '${(100 * a / b).toStringAsFixed(1)}%';
  stdout.writeln(
    jsonEncode({
      'games': games,
      'finished': finished,
      'avgRounds': (rounds / games).toStringAsFixed(1),
      'leaderDefencePerTurn': (leaderDefence / leaderTurns).toStringAsFixed(3),
      'otherDefencePerTurn': (otherDefence / otherTurns).toStringAsFixed(3),
      'nonLeaderShareOfDefence': pct(
        otherDefence,
        leaderDefence + otherDefence,
      ),
      'raidsDefended': defended,
      'raidsLanded': raids,
      'leaderHit': pct(leaderHit, raids),
      'otherHit': pct(otherHit, raids),
      'awareWinRate': pct(awareWins, awareSeats),
      'legacyWinRate': pct(legacyWins, legacySeats),
    }),
  );
}

Set<int> _leaders(MatchState s) {
  final owners = {
    for (final site in s.sites.values)
      if (site.structure != Structure.village) site.owner,
  };
  if (owners.isEmpty) return {};
  final scores = {for (final o in owners) o: MatchEngine.score(s, o)};
  final best = scores.values.reduce((a, b) => a > b ? a : b);
  return {
    for (final o in owners)
      if (scores[o] == best) o,
  };
}
