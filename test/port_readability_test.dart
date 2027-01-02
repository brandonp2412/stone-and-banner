import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

/// A board after setup, or late in a game with a capital on both ends of
/// every port and the dice box showing.
MatchState _board(int seed, {required bool crowded}) {
  var state = MatchEngine.newGame(['Ada', 'Ben', 'Cora', 'Dee'], seed);
  for (var i = 0; i < 8; i++) {
    state = MatchEngine.apply(
      state,
      PlaceVillage(MatchEngine.legalVertices(state).last),
    );
    state = MatchEngine.apply(
      state,
      PlaceRoad(MatchEngine.legalEdges(state).first),
    );
  }
  if (!crowded) return state;
  final sites = Map<int, Site>.of(state.sites);
  var owner = 0;
  for (final dock in state.topology.docks) {
    for (final vertex in [dock.edge.a, dock.edge.b]) {
      sites[vertex] = Site(owner++ % 4, Structure.capital);
    }
  }
  return state.copyWith(sites: sites, dice: 9);
}

/// A spread of boards, so ports land on every coast.
const _seeds = [804, 7, 19, 42, 123, 2027, 31337, 5];

void main() {
  for (final (name, size) in const [
    ('phone portrait', Size(360, 780)),
    ('phone landscape', Size(780, 360)),
    ('wide phone', Size(915, 412)),
    ('short landscape', Size(740, 320)),
    ('shortest landscape', Size(640, 290)),
    ('tablet portrait', Size(800, 1280)),
    ('tablet landscape', Size(1280, 800)),
    ('laptop', Size(1366, 768)),
    ('desktop', Size(1920, 1080)),
  ]) {
    for (final seed in _seeds) {
      for (final crowded in [false, true]) {
        testWidgets('every port reads clearly: $name, board $seed, '
            '${crowded ? 'late game' : 'after setup'}', (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: MatchView(
                  state: _board(seed, crowded: crowded),
                  onEvent: (_) {},
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 250));
          var checked = 0;
          for (final element in find.byType(CustomPaint).evaluate()) {
            final box = element.renderObject! as RenderBox;
            final layout = debugDockLayouts(
              (element.widget as CustomPaint).painter,
              box.size,
            );
            if (layout == null) continue;
            checked++;
            _expectReadable(layout, box.size);
          }
          expect(checked, 1);
        });
      }
    }
  }
}

void _expectReadable(
  ({
    List<({Offset start, Offset end, Rect badge, bool resource, bool piers})>
    docks,
    List<Rect> buildings,
    List<Rect> controls,
  })
  layout,
  Size size,
) {
  for (final (i, dock) in layout.docks.indexed) {
    final badge = dock.badge;
    final reason = 'port $i';
    // Fully on the map, clear of buttons and of every other badge.
    expect(badge.left, greaterThanOrEqualTo(0), reason: reason);
    expect(badge.top, greaterThanOrEqualTo(0), reason: reason);
    expect(badge.right, lessThanOrEqualTo(size.width), reason: reason);
    expect(badge.bottom, lessThanOrEqualTo(size.height), reason: reason);
    expect(layout.controls.any(badge.overlaps), isFalse, reason: reason);
    // Its piers show: the badge never covers where they leave the coast.
    // A badge seated on its side, where the water runs out, has none.
    if (dock.piers) {
      expect(
        badge.overlaps(Rect.fromPoints(dock.start, dock.end).inflate(1)),
        isFalse,
        reason: reason,
      );
    }
    for (final (k, other) in layout.docks.indexed) {
      if (k == i) continue;
      expect(badge.overlaps(other.badge), isFalse, reason: reason);
      // No pier runs behind another port's badge.
      for (final pier in [
        if (dock.piers) ...[dock.start, dock.end],
      ]) {
        for (var s = 1; s < 10; s++) {
          expect(
            other.badge.contains(Offset.lerp(pier, badge.center, s / 10)!),
            isFalse,
            reason: '$reason crosses port $k',
          );
        }
      }
    }
    // It stays beside its own side rather than drifting along the coast.
    final middle = (dock.start + dock.end) / 2;
    final along = (dock.end - dock.start) / (dock.end - dock.start).distance;
    final drift = badge.center - middle;
    expect(
      (drift.dx * along.dx + drift.dy * along.dy).abs(),
      lessThan(40),
      reason: reason,
    );
  }
}
