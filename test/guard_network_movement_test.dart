import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/advanced.dart';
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

    test('Rival ${structure.name} blocks passage', () {
      final s = state.copyWith(sites: {middle: Site(1, structure)});
      expect(MatchEngine.legalGuardDestinations(s, from), isEmpty);
      expect(() => MatchEngine.apply(s, MoveGuard(from, to)), throwsStateError);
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

  test('Guards block passage, including displaceable rivals', () {
    for (final occupant in [
      const GuardPiece(0, GuardRank.sentinel, true, -1),
      const GuardPiece(1, GuardRank.warden, true, -1),
      const GuardPiece(1, GuardRank.sentinel, true, -1),
    ]) {
      final s = state.copyWith(guards: {...state.guards, middle: occupant});
      expect(MatchEngine.legalMoveGuard(s, from, to), isFalse);
      expect(
        MatchEngine.legalMoveGuard(s, from, middle),
        occupant.owner == 1 && occupant.rank == GuardRank.sentinel,
      );
    }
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
}
