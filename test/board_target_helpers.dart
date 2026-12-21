import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

Future<void> tapBoardTarget(
  WidgetTester tester,
  MatchState state, {
  int? vertex,
  int? edge,
  bool unavailable = false,
}) async {
  final road = edge != null || state.phase == MatchPhase.setupRoad;
  final id = road
      ? edge ?? MatchEngine.legalEdges(state).first
      : vertex ?? MatchEngine.legalVertices(state).first;
  final target = find.byKey(ValueKey('board-${road ? 'edge' : 'vertex'}-$id'));
  if (!unavailable) {
    expect(target, findsOneWidget);
    // Real pointer gesture, not a direct call into the match engine.
    await tester.tapAt(tester.getCenter(target));
    await tester.pumpAndSettle();
    return;
  }

  final map = find.byKey(const ValueKey('realm-map'));
  final geometry = BoardGeometry(tester.getSize(map));
  final Offset point;
  if (edge != null || state.phase == MatchPhase.setupRoad) {
    final road =
        state.topology.edges[edge ?? MatchEngine.legalEdges(state).first];
    point =
        (geometry.vertex(state.topology.vertices[road.a]) +
            geometry.vertex(state.topology.vertices[road.b])) /
        2;
  } else {
    point = geometry.vertex(
      state.topology.vertices[vertex ?? MatchEngine.legalVertices(state).first],
    );
  }
  await tester.tapAt(tester.getTopLeft(map) + point);
  await tester.pumpAndSettle();
}
