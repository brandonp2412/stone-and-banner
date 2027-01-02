import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/advanced.dart';
import 'package:stone_and_banner/engine/heuristic_ai.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/network/room_protocol.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'board_target_helpers.dart';
import 'portrait_visual_audit_test.dart' show portraitSetup;

void main() {
  final initial = MatchEngine.newGame([
    'A',
    'B',
    'C',
  ], 76).copyWith(phase: MatchPhase.actions);
  final t = initial.topology;
  // Seat 0 pushes seat 1's Sentinel off [hub], which has two Roads out.
  final hub = t.vertices.firstWhere((v) => v.edges.length == 3).id;
  final edges = t.vertices[hub].edges;
  int far(int id) => t.edges[id].a == hub ? t.edges[id].b : t.edges[id].a;
  final attacker = far(edges[0]);
  final left = far(edges[1]), right = far(edges[2]);
  final pushed = const GuardPiece(1, GuardRank.sentinel, true, -1);
  final state = initial.copyWith(
    roads: {edges[0]: 0, edges[1]: 1, edges[2]: 1},
    guards: {
      attacker: const GuardPiece(0, GuardRank.warden, true, -1),
      hub: pushed,
    },
  );
  final push = MoveGuard(attacker, hub);

  test('Two equally near junctions let the pushed owner pick', () {
    expect(
      MatchEngine.retreatChoices(state, attacker, hub),
      unorderedEquals([left, right]),
    );
    final open = MatchEngine.apply(state, push);
    expect(open.tactical?.kind, TacticalKind.retreat);
    expect(open.tactical?.responder, 1);
    expect(open.guards[hub], same(pushed));
    expect(() => MatchEngine.apply(open, const EndTurn()), throwsStateError);
    expect(
      () => MatchEngine.apply(
        open,
        RespondTactical(
          open.tactical!.id,
          1,
          TacticalChoice.retreat,
          vertex: attacker,
        ),
      ),
      throwsStateError,
    );
    for (final spot in [left, right]) {
      final moved = MatchEngine.apply(
        open,
        RespondTactical(
          open.tactical!.id,
          1,
          TacticalChoice.retreat,
          vertex: spot,
        ),
      );
      expect(moved.tactical, isNull);
      expect(moved.guards[hub]?.owner, 0);
      expect(moved.guards[attacker], isNull);
      expect(moved.guards[spot]?.owner, 1);
      expect(moved.guards[spot]?.active, isFalse);
      expect(moved.guards.length, 2);
    }
  });

  test('Passing or running out of time takes the suggested junction', () {
    final open = MatchEngine.apply(state, push);
    final best = MatchEngine.retreatChoices(state, attacker, hub).first;
    for (final answer in [
      RespondTactical(open.tactical!.id, 1, TacticalChoice.pass),
      TimeoutTactical(open.tactical!.id, 1),
    ]) {
      final moved = MatchEngine.apply(open, answer);
      expect(moved.guards[best]?.owner, 1);
      expect(moved.guards.length, 2);
    }
  });

  test('A single open junction is taken without asking', () {
    final s = state.copyWith(roads: {edges[0]: 0, edges[1]: 1});
    final moved = MatchEngine.apply(s, push);
    expect(moved.tactical, isNull);
    expect(moved.guards[left]?.owner, 1);
  });

  test('Bots answer the retreat with a legal junction', () {
    final open = MatchEngine.apply(state, push);
    final answer = const HeuristicAi().choose(open)!;
    expect(answer, isA<RespondTactical>());
    final moved = MatchEngine.apply(open, answer);
    expect(moved.tactical, isNull);
    expect(moved.guards.values.where((g) => g.owner == 1), hasLength(1));
  });

  test('Remote players see the retreat and can answer it', () {
    final open = MatchEngine.apply(state, push);
    final seen = RoomProtocol.readView(RoomProtocol.view(open, 1));
    expect(seen.tactical?.kind, TacticalKind.retreat);
    final move = seen.tactical!.guardMove!;
    expect(
      MatchEngine.retreatChoices(seen, move.from, move.to),
      MatchEngine.retreatChoices(open, attacker, hub),
    );
    final answer = RespondTactical(
      open.tactical!.id,
      1,
      TacticalChoice.retreat,
      vertex: right,
    );
    final sent = RoomProtocol.eventFromJson(answer.toJson());
    expect((sent as RespondTactical).vertex, right);
  });

  test('A pushed Guard passes its own Guard to reach an open junction', () {
    final s = state.copyWith(
      roads: {
        edges[0]: 0,
        edges[1]: 1,
        t.vertices[left].edges.firstWhere((e) => e != edges[1]): 1,
      },
      guards: {
        ...state.guards,
        left: const GuardPiece(1, GuardRank.warden, false, -1),
      },
    );
    final moved = MatchEngine.apply(s, push);
    expect(moved.guards.values.where((g) => g.owner == 1), hasLength(2));
  });

  test('With nowhere to go the pushed Guard is removed', () {
    final s = state.copyWith(roads: {edges[0]: 0});
    final moved = MatchEngine.apply(s, push);
    expect(moved.guards.length, 1);
    expect(moved.guards[hub]?.owner, 0);
  });

  testWidgets('The pushed owner taps a highlighted junction on the map', (
    tester,
  ) async {
    await portraitSetup(tester);
    await tester.runAsync(loadTabletopArt);
    var current = MatchEngine.apply(state, push);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark, fontFamily: 'NotoSans'),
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
    expect(
      find.byKey(ValueKey('retreat-panel-${current.tactical!.id}')),
      findsOneWidget,
    );
    await tapBoardTarget(tester, current, vertex: right);
    expect(current.tactical, isNull);
    expect(current.guards[right]?.owner, 1);
    expect(tester.takeException(), isNull);
  });
}
