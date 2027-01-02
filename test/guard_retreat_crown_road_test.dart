import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/advanced.dart';
import 'package:stone_and_banner/engine/match.dart';

void main() {
  for (final legacy in [true, false]) {
    test(
      legacy
          ? 'older saves: displaced Guard never retreats onto the attacker road'
          : 'displaced Guard falls back onto the attacker road, not removed',
      () {
        final init = MatchEngine.newGame(['A', 'B', 'C'], 76).copyWith(
          phase: MatchPhase.actions,
          guardRulesFromEvent: legacy ? 1 << 30 : 0,
        );
        final t = init.topology;
        // A simple chain of 10 edges owned by seat 0.
        final path = <int>[];
        final verts = <int>[t.edges.first.a];
        final seen = {verts.first};
        while (path.length < 10) {
          final v = verts.last;
          final id = t.vertices[v].edges.firstWhere((e) {
            final ed = t.edges[e];
            return !seen.contains(ed.a == v ? ed.b : ed.a);
          });
          final ed = t.edges[id];
          final n = ed.a == v ? ed.b : ed.a;
          seen.add(n);
          verts.add(n);
          path.add(id);
        }
        final k = [
          for (var i = 2; i < 9; i++)
            if (t.vertices[verts[i]].edges.length > 2) i,
        ].first;
        // Seat 1 owns the road leading off the chain at vertex 4 to a spur, and
        // its Guard cuts seat 0 at vertex 4. Its only retreat touches seat 0.
        final spurEdge = t.vertices[verts[k]].edges.firstWhere(
          (e) => !path.contains(e),
        );
        final spur = t.edges[spurEdge];
        final spurEnd = spur.a == verts[k] ? spur.b : spur.a;
        final feeder = t.vertices[spurEnd].edges.firstWhere(
          (e) => e != spurEdge && !path.contains(e),
        );
        var s = init.copyWith(
          roads: {for (final e in path) e: 0, spurEdge: 1, feeder: 0},
          guards: {
            verts[k]: const GuardPiece(1, GuardRank.sentinel, true, -1),
            verts[0]: const GuardPiece(0, GuardRank.warden, true, -1),
          },
        );
        expect(MatchEngine.crownRoad(s, 0), lessThan(10));
        s = MatchEngine.apply(s, MoveGuard(verts[0], verts[k]));
        if (legacy) {
          expect(MatchEngine.crownRoad(s, 0), 10);
          expect(s.crownRoadHolder, 0);
          expect(s.guards[spurEnd], isNull);
        } else {
          // Its only junction is on the pusher's Road, so it goes there.
          expect(s.guards[spurEnd]?.owner, 1);
          expect(s.guards[spurEnd]?.active, isFalse);
        }
      },
    );
  }
}
