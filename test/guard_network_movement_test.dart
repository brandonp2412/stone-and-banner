import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/advanced.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/network/room_protocol.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'action_helpers.dart';
import 'board_target_helpers.dart';
import 'portrait_visual_audit_test.dart' show portraitSetup, golden;

void main() {
  final initial = MatchEngine.newGame([
    'A',
    'B',
    'C',
  ], 76).copyWith(phase: MatchPhase.actions);
  final topology = initial.topology;
  final first = topology.edges.first;
  final middle = first.b;
  final secondId = topology.vertices[middle].edges.firstWhere(
    (id) => id != first.id,
  );
  final second = topology.edges[secondId];
  final from = first.a;
  final to = second.a == middle ? second.b : second.a;
  final state = initial.copyWith(
    roads: {first.id: 0, secondId: 0},
    guards: {from: const GuardPiece(0, GuardRank.warden, true, -1)},
  );

  for (final structure in Structure.values) {
    test('Guard can cross own ${structure.name}, but cannot stop there', () {
      final s = state.copyWith(sites: {middle: Site(0, structure)});
      expect(MatchEngine.legalGuardDestinations(s, from), [to]);
      final online = RoomProtocol.readView(RoomProtocol.view(s, 0));
      expect(MatchEngine.legalGuardDestinations(online, from), [to]);
      expect(MatchEngine.legalMoveGuard(s, from, middle), isFalse);
      expect(MatchEngine.legalMoveGuard(s, from, to), isTrue);
      final moved = MatchEngine.apply(s, MoveGuard(from, to));
      expect(moved.guards[from], isNull);
      expect(moved.guards[to]?.owner, 0);
      expect(moved.sites[middle]?.structure, structure);
      expect(MatchEngine.legalMoveGuard(moved, to, from), isFalse);
    });

    test('Guard can pass a rival ${structure.name} that cuts its road', () {
      final s = state.copyWith(sites: {middle: Site(1, structure)});
      expect(MatchEngine.legalGuardDestinations(s, from), [to]);
      expect(MatchEngine.legalMoveGuard(s, from, middle), isFalse);
      final moved = MatchEngine.apply(s, MoveGuard(from, to));
      expect(moved.guards[to]?.owner, 0);
      expect(moved.sites[middle]?.owner, 1);
    });
  }

  test('Connected empty junctions allow movement; rival roads do not', () {
    expect(
      MatchEngine.legalGuardDestinations(state, from),
      containsAll([middle, to]),
    );
    final rivalRoad = state.copyWith(roads: {first.id: 0, secondId: 1});
    expect(MatchEngine.legalGuardDestinations(rivalRoad, from), [middle]);
  });

  test('Guards pass other Guards, but only land on weaker rivals', () {
    for (final occupant in [
      const GuardPiece(0, GuardRank.sentinel, true, -1),
      const GuardPiece(1, GuardRank.warden, true, -1),
      const GuardPiece(1, GuardRank.champion, true, -1),
      const GuardPiece(1, GuardRank.sentinel, true, -1),
    ]) {
      final s = state.copyWith(guards: {...state.guards, middle: occupant});
      expect(MatchEngine.legalMoveGuard(s, from, to), isTrue);
      expect(
        MatchEngine.legalMoveGuard(s, from, middle),
        occupant.owner == 1 && occupant.rank == GuardRank.sentinel,
      );
      final moved = MatchEngine.apply(s, MoveGuard(from, to));
      expect(moved.guards[to]?.owner, 0);
      expect(moved.guards[middle], occupant);
    }
  });

  test('A Guard cut off by a rival Guard still moves, but cannot build', () {
    // The rival Warden sits on the only junction joining this road to the
    // owner's village, so the far road is cut off for construction.
    final village = topology.vertices[to].edges
        .map((id) => topology.edges[id])
        .firstWhere((e) => e.id != secondId);
    final beyond = village.a == to ? village.b : village.a;
    final s = state.copyWith(
      roads: {...state.roads, village.id: 0},
      sites: {beyond: const Site(0, Structure.village)},
      guards: {
        ...state.guards,
        to: const GuardPiece(1, GuardRank.warden, true, -1),
      },
      players: [
        for (final p in state.players)
          p.copyWith(stores: {for (final r in Resource.values) r: 9}),
      ],
    );
    expect(MatchEngine.legalMoveGuard(s, from, middle), isTrue);
    expect(MatchEngine.legalMoveGuard(s, from, beyond), isFalse);
    expect(MatchEngine.legalMoveGuard(s, from, to), isFalse);
    expect(MatchEngine.legalVillage(s, middle), isFalse);
    final open = topology.vertices[middle].edges.where(
      (id) => !s.roads.containsKey(id),
    );
    for (final edge in open) {
      expect(MatchEngine.legalRoad(s, edge), isFalse);
    }
  });
  // Attack from one side; the defender's road leads through a structure.
  final attackEdge = topology.vertices[from].edges.firstWhere(
    (id) => id != first.id,
  );
  final attackSide = topology.edges[attackEdge];
  final attacker = attackSide.a == from ? attackSide.b : attackSide.a;
  final defender = const GuardPiece(1, GuardRank.sentinel, true, -1);
  final attackState = state.copyWith(
    roads: {attackEdge: 0, first.id: 1, secondId: 1},
    guards: {
      attacker: const GuardPiece(0, GuardRank.warden, true, -1),
      from: defender,
    },
  );

  for (final structure in Structure.values) {
    test('Displaced Guard retreats through own ${structure.name}', () {
      final s = attackState.copyWith(sites: {middle: Site(1, structure)});
      final moved = MatchEngine.apply(s, MoveGuard(attacker, from));
      expect(moved.guards[from]?.owner, 0);
      expect(moved.guards[to]?.owner, 1);
      expect(moved.guards[to]?.rank, defender.rank);
      expect(moved.guards[to]?.active, isFalse);
      expect(moved.sites[middle]?.structure, structure);
      expect(moved.guards.length, 2);
    });

    test('Displaced Guard cannot retreat through rival ${structure.name}', () {
      final s = attackState.copyWith(sites: {middle: Site(0, structure)});
      final moved = MatchEngine.apply(s, MoveGuard(attacker, from));
      expect(moved.guards.length, 1);
      expect(moved.guards[from]?.owner, 0);
    });
  }

  test('Displaced Guard prefers the nearest available junction', () {
    final moved = MatchEngine.apply(attackState, MoveGuard(attacker, from));
    expect(moved.guards[middle]?.owner, 1);
    expect(moved.guards[to], isNull);
  });

  test('Displaced Guard retreats past its own Guard', () {
    final s = attackState.copyWith(
      guards: {
        ...attackState.guards,
        middle: const GuardPiece(1, GuardRank.warden, false, -1),
      },
    );
    final moved = MatchEngine.apply(s, MoveGuard(attacker, from));
    expect(moved.guards[middle]?.rank, GuardRank.warden);
    expect(moved.guards[to]?.owner, 1);
    expect(moved.guards.length, 3);
  });

  test('Older saves: a Guard could not retreat past its own Guard', () {
    final s = attackState.copyWith(
      guardRulesFromEvent: 1 << 30,
      guards: {
        ...attackState.guards,
        middle: const GuardPiece(1, GuardRank.warden, false, -1),
      },
    );
    final moved = MatchEngine.apply(s, MoveGuard(attacker, from));
    expect(moved.guards[middle]?.rank, GuardRank.warden);
    expect(moved.guards[to], isNull);
    expect(moved.guards.length, 2);
  });

  test('Displaced Guard cannot retreat along rival roads', () {
    final s = attackState.copyWith(
      sites: {middle: const Site(1, Structure.village)},
      roads: {...attackState.roads, secondId: 0},
    );
    final moved = MatchEngine.apply(s, MoveGuard(attacker, from));
    expect(moved.guards.length, 1);
  });

  testWidgets('Select and move a guard beyond a town on the board', (
    tester,
  ) async {
    await portraitSetup(tester);
    await tester.runAsync(loadTabletopArt);
    var current = state.copyWith(
      sites: {middle: const Site(0, Structure.town)},
    );
    final accepted = <MatchEvent>[];
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          fontFamily: 'NotoSans',
        ),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, refresh) => MatchView(
              state: current,
              onEvent: (event) {
                accepted.add(event);
                refresh(() => current = MatchEngine.apply(current, event));
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
    await tester.pumpAndSettle();
    await scrollToAction(tester, 'build-guardMove');
    await tester.tap(find.byKey(const ValueKey('build-guardMove')));
    await tester.pumpAndSettle();
    await tapBoardTarget(tester, current, vertex: from);
    await golden(tester, 'guard_through_town');
    await tapBoardTarget(tester, current, vertex: to);
    expect(accepted.single, isA<MoveGuard>());
    expect(current.guards[to]?.owner, 0);
    expect(current.guards[from], isNull);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Displaced Guard remains on the board beyond a village', (
    tester,
  ) async {
    await portraitSetup(tester);
    await tester.runAsync(loadTabletopArt);
    var current = attackState.copyWith(
      sites: {middle: const Site(1, Structure.village)},
    );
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
              state: current,
              onEvent: (event) =>
                  refresh(() => current = MatchEngine.apply(current, event)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
    await tester.pumpAndSettle();
    await scrollToAction(tester, 'build-guardMove');
    await tester.tap(find.byKey(const ValueKey('build-guardMove')));
    await tester.pumpAndSettle();
    await tapBoardTarget(tester, current, vertex: attacker);
    await tapBoardTarget(tester, current, vertex: from);
    await tester.pumpAndSettle();
    expect(current.guards[from]?.owner, 0);
    expect(current.guards[to]?.owner, 1);
    expect(current.guards[to]?.active, isFalse);
    expect(tester.takeException(), isNull);
  });
}
