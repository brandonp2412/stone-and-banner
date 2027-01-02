import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/advanced.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/network/room_protocol.dart';

import 'stage5_reactions_test.dart' show draft, grant;

void main() {
  // Seat 1 has goods, a building on [tile] and one Guard on its corner.
  (MatchState, int, int) robbable(GuardRank rank, {int fromEvent = 0}) {
    final s = grant(
      draft(77).copyWith(phase: MatchPhase.bandit),
      1,
      Resource.ore,
      3,
    ).copyWith(guardRulesFromEvent: fromEvent);
    final site = s.sites.entries.firstWhere((e) => e.value.owner == 1).key;
    final tile = s.topology.vertices[site].tiles.firstWhere(
      (t) => t != s.banditTile,
    );
    final corner = s.topology.tileVertices[tile].firstWhere(
      (v) => !s.sites.containsKey(v),
    );
    return (
      s.copyWith(
        builders: {...s.builders, 1},
        guards: {corner: GuardPiece(1, rank, true, -1)},
      ),
      tile,
      corner,
    );
  }

  int goods(MatchState s) =>
      s.players[1].stores.values.fold<int>(0, (a, b) => a + b);

  // Rob seat 1 again later, with the Bandit parked elsewhere first.
  MatchState robAgain(MatchState s, int tile) {
    final away = List.generate(
      s.board.tiles.length,
      (t) => t,
    ).firstWhere((t) => t != tile);
    return MatchEngine.apply(
      s.copyWith(phase: MatchPhase.bandit, banditTile: away),
      MoveBandit(tile, victim: 1),
    );
  }

  test('A Sentinel still asks before its only block', () {
    final (s, tile, _) = robbable(GuardRank.sentinel);
    final open = MatchEngine.apply(s, MoveBandit(tile, victim: 1));
    expect(open.tactical?.kind, TacticalKind.bandit);
  });

  test('A Warden blocks once by itself, then asks on its last block', () {
    final (s, tile, corner) = robbable(GuardRank.warden);
    final before = goods(s);
    final first = MatchEngine.apply(s, MoveBandit(tile, victim: 1));
    expect(first.tactical, isNull);
    expect(goods(first), before);
    expect(first.guards[corner]!.active, isTrue);
    expect(first.guards[corner]!.blocks, 1);
    expect(first.reactionsUsed, isNot(contains(1)));
    expect(first.banditTile, tile);

    final second = robAgain(first, tile);
    expect(second.tactical?.kind, TacticalKind.bandit);
    final kept = MatchEngine.apply(
      second,
      RespondTactical(second.tactical!.id, 1, TacticalChoice.intercept),
    );
    expect(goods(kept), before);
    expect(kept.guards[corner]!.active, isFalse);
    expect(kept.guards[corner]!.blocks, 0);

    final lost = MatchEngine.apply(
      second,
      RespondTactical(second.tactical!.id, 1, TacticalChoice.pass),
    );
    expect(goods(lost), before - 1);
    expect(lost.guards[corner]!.active, isTrue);
  });

  test('A Champion blocks twice by itself before asking', () {
    final (s, tile, corner) = robbable(GuardRank.champion);
    var next = MatchEngine.apply(s, MoveBandit(tile, victim: 1));
    expect(next.tactical, isNull);
    next = robAgain(next, tile);
    expect(next.tactical, isNull);
    expect(next.guards[corner]!.blocks, 2);
    next = robAgain(next, tile);
    expect(next.tactical?.kind, TacticalKind.bandit);
  });

  test('Activating a Guard again restores its blocks', () {
    final (s, tile, corner) = robbable(GuardRank.warden);
    final blocked = MatchEngine.apply(s, MoveBandit(tile, victim: 1));
    var ready = blocked.copyWith(
      active: 1,
      phase: MatchPhase.actions,
      turnSerial: blocked.turnSerial + 1,
      guards: {corner: blocked.guards[corner]!.copyWith(active: false)},
    );
    for (final good in [Resource.wheat, Resource.ore, Resource.wool]) {
      ready = grant(ready, 1, good, 2);
    }
    expect(ready.guards[corner]!.blocks, 1);
    final active = MatchEngine.apply(ready, ActivateGuard(corner));
    expect(active.guards[corner]!.active, isTrue);
    expect(active.guards[corner]!.blocks, 0);
  });

  test('Older saves keep asking on every block', () {
    final (s, tile, _) = robbable(GuardRank.warden, fromEvent: 1 << 30);
    final open = MatchEngine.apply(s, MoveBandit(tile, victim: 1));
    expect(open.tactical?.kind, TacticalKind.bandit);
  });

  test('Used blocks reach other players', () {
    final (s, tile, corner) = robbable(GuardRank.champion);
    final blocked = MatchEngine.apply(s, MoveBandit(tile, victim: 1));
    final seen = RoomProtocol.readView(RoomProtocol.view(blocked, 0));
    expect(seen.guards[corner]!.blocks, 1);
    expect(seen.guards[corner]!.autoBlocksLeft, 1);
  });
}
