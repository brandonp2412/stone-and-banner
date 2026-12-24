import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/advanced.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_activity.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

List<int> pathOfLength(BoardTopology topology, int length) {
  List<int>? walk(int vertex, List<int> path, Set<int> visited) {
    if (path.length == length) return path;
    for (final id in topology.vertices[vertex].edges) {
      final edge = topology.edges[id];
      final to = edge.a == vertex ? edge.b : edge.a;
      if (visited.contains(to)) continue;
      final found = walk(to, [...path, id], {...visited, to});
      if (found != null) return found;
    }
    return null;
  }

  for (final v in topology.vertices) {
    final found = walk(v.id, [], {v.id});
    if (found != null) return found;
  }
  throw StateError('Could not make a route');
}

MatchState longRoad() {
  final game = MatchEngine.newGame(['A', 'B', 'C', 'D'], 818);
  final route = pathOfLength(game.topology, 5);
  return game.copyWith(
    phase: MatchPhase.actions,
    roads: {for (final edge in route) edge: 0},
  );
}

void main() {
  test('highlighted road is an actual connected scoring route', () {
    final game = longRoad();
    final path = MatchEngine.crownRoadPath(game, 0);
    expect(path.length, MatchEngine.crownRoad(game, 0));
    expect(path.toSet().length, path.length);
    for (var i = 0; i < path.length - 1; i++) {
      final a = game.topology.edges[path[i]];
      final b = game.topology.edges[path[i + 1]];
      expect({a.a, a.b}.intersection({b.a, b.b}), isNotEmpty);
    }
  });

  testWidgets('crown road ownership change animates and clears', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final completed = longRoad();
    final finalEdge = completed.roads.keys.last;
    final initial = completed.copyWith(
      roads: Map.of(completed.roads)..remove(finalEdge),
    );
    Widget app(MatchState state) => MaterialApp(
      home: MatchView(state: state, onEvent: (_) {}),
    );
    await tester.pumpWidget(app(initial));
    await tester.pump();
    await tester.pumpWidget(
      app(
        completed.copyWith(
          crownRoadHolder: 0,
          events: [...initial.events, PlaceRoad(finalEdge)],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(const ValueKey('crown-road-award-animation')),
      findsOneWidget,
    );
    expect(find.text('🏆 CROWN ROAD!'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('crown-road-award-animation')),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('a cut route keeps Crown Road while longest and regains it if lost', () {
    final base = longRoad();
    final topology = base.topology;
    var route = pathOfLength(topology, 8);
    int joint(int i) {
      final a = topology.edges[route[i]], b = topology.edges[route[i + 1]];
      return {a.a, a.b}.intersection({b.a, b.b}).single;
    }

    // Seat 1's Guard stands off the route, one step from the junction.
    MatchState cutAt(int i) {
      final at = joint(i);
      final spur = topology.vertices[at].edges.firstWhere(
        (e) => !route.contains(e),
      );
      final link = topology.edges[spur];
      final from = link.a == at ? link.b : link.a;
      return MatchEngine.apply(
        base.copyWith(
          active: 1,
          crownRoadHolder: 0,
          roads: {for (final edge in route) edge: 0, spur: 1},
          guards: {from: const GuardPiece(1, GuardRank.sentinel, true, -1)},
        ),
        MoveGuard(from, at),
      );
    }

    bool hasSpur(int i) => topology.vertices[joint(i)].edges.length > 2;
    MatchState pushOff(MatchState s, int at) {
      final edge = topology.edges[route.first];
      final end = edge.a == joint(0) ? edge.b : edge.a;
      return MatchEngine.apply(
        s.copyWith(
          active: 0,
          guards: {
            ...s.guards,
            end: const GuardPiece(0, GuardRank.warden, true, -1),
          },
        ),
        MoveGuard(end, at),
      );
    }

    final near = [1, 2].firstWhere(hasSpur);
    final kept = cutAt(near);
    expect(MatchEngine.crownRoad(kept, 0), route.length - near - 1);
    expect(kept.crownRoadHolder, 0);
    expect(pushOff(kept, joint(near)).crownRoadHolder, 0);

    // One road shorter, the same kind of cut leaves only four.
    route = route.sublist(1);
    const middle = 3;
    final lost = cutAt(middle);
    expect(MatchEngine.crownRoad(lost, 0), 4);
    expect(lost.crownRoadHolder, isNull);
    final regained = pushOff(lost, joint(middle));
    expect(MatchEngine.crownRoad(regained, 0), route.length);
    expect(regained.crownRoadHolder, 0);
  });

  testWidgets('a cut that keeps Crown Road does not say it broke', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
    final base = longRoad();
    final route = pathOfLength(base.topology, 7);
    final a = base.topology.edges[route[0]];
    final b = base.topology.edges[route[1]];
    final blocker = {a.a, a.b}.intersection({b.a, b.b}).single;
    final before = base.copyWith(
      crownRoadHolder: 0,
      roads: {for (final edge in route) edge: 0},
    );
    final after = before.copyWith(
      guards: {blocker: const GuardPiece(1, GuardRank.sentinel, true, 0)},
      events: [...before.events, MoveGuard(0, blocker)],
    );
    Widget app(MatchState state) => MaterialApp(
      home: MatchView(state: state, onEvent: (_) {}),
    );
    await tester.pumpWidget(app(before));
    await tester.pump();
    await tester.pumpWidget(app(after));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('ROAD CUT'), findsOneWidget);
    expect(find.text('A: 7 → 6 roads'), findsOneWidget);
    expect(find.text('Still the longest. Crown Road is kept.'), findsOneWidget);
    expect(find.text('💔 CROWN ROAD BROKEN'), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final reducedMotion in [false, true]) {
    testWidgets('guard breaks Crown Road; reduced motion $reducedMotion', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
      final base = longRoad();
      final route = MatchEngine.crownRoadPath(base, 0);
      final a = base.topology.edges[route[1]];
      final b = base.topology.edges[route[2]];
      final blocker = {a.a, a.b}.intersection({b.a, b.b}).single;
      final before = base.copyWith(crownRoadHolder: 0);
      final after = before.copyWith(
        clearRoadHolder: true,
        guards: {blocker: const GuardPiece(1, GuardRank.sentinel, true, 0)},
        events: [...before.events, MoveGuard(0, blocker)],
      );
      expect(MatchEngine.crownRoad(after, 0), 3);
      Widget app(MatchState state) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reducedMotion),
          child: MatchView(state: state, onEvent: (_) {}),
        ),
      );
      await tester.pumpWidget(app(before));
      await tester.pump();
      await tester.pumpWidget(app(after));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.byKey(const ValueKey('crown-road-break-animation')),
        reducedMotion ? findsNothing : findsOneWidget,
      );
      if (!reducedMotion) {
        expect(find.text('💔 CROWN ROAD BROKEN'), findsOneWidget);
        expect(find.text('A: 5 → 3 roads · −2 Renown'), findsOneWidget);
      }
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('crown-road-break-animation')),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('bot offer does not generate duplicate activity toast', (
    tester,
  ) async {
    final before = MatchEngine.newGame([
      'Human',
      'Bot',
      'Other',
    ], 819).copyWith(active: 1, phase: MatchPhase.actions);
    final after = before.copyWith(
      events: [
        ...before.events,
        const ProposeTrade(0, Resource.wood, 1, Resource.brick, 1),
      ],
    );
    Widget app(MatchState state) => MaterialApp(
      home: MatchActivity(
        state: state,
        viewerSeat: 0,
        computerSeats: const {1},
      ),
    );
    await tester.pumpWidget(app(before));
    await tester.pumpWidget(app(after));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('match-activity-notice')), findsNothing);
  });
}
