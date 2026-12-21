import 'package:stone_and_banner/engine/cards.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'portrait_visual_audit_test.dart'
    show portraitSetup, renderMatch, golden;
import 'board_target_helpers.dart';

import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/network/room_protocol.dart';

void main() {
  testWidgets('isolated village and road cannot be built from the board', (
    tester,
  ) async {
    await portraitSetup(tester);
    final base = MatchEngine.newGame(['Ada', 'Ben', 'Cora'], 56);
    final ring = base.topology.tileVertices.first;
    int edge(int a, int b) => base.topology.vertices[a].edges.firstWhere(
      (id) => base.topology.edges[id].a == b || base.topology.edges[id].b == b,
    );
    final players = base.players.toList();
    players[0] = players[0].copyWith(
      stores: {for (final r in Resource.values) r: 15},
    );
    final open = base.copyWith(
      phase: MatchPhase.actions,
      players: players,
      sites: {ring[5]: const Site(0, Structure.village)},
      roads: {
        for (final i in [5, 0, 1, 2]) edge(ring[i], ring[(i + 1) % 6]): 0,
      },
    );
    final blocked = open.copyWith(
      sites: {...open.sites, ring[1]: const Site(1, Structure.village)},
    );
    await renderMatch(tester, state: blocked);
    final events = <MatchEvent>[];
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          fontFamily: 'NotoSans',
        ),
        home: Scaffold(
          body: MatchView(state: blocked, onEvent: events.add),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapBoardTarget(tester, blocked, vertex: ring[3], unavailable: true);
    expect(
      find.byKey(const ValueKey('build-village-at-junction')),
      findsNothing,
    );
    expect(events.whereType<PlaceVillage>(), isEmpty);
    // Guard options may still be offered; close that dialog if present.
    final dialog = find.byType(Dialog);
    if (dialog.evaluate().isNotEmpty) {
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
    }
    await tapBoardTarget(
      tester,
      blocked,
      edge: edge(ring[3], ring[4]),
      unavailable: true,
    );
    expect(events.whereType<PlaceRoad>(), isEmpty);
    await golden(tester, 'village_road_isolation');
  });

  for (final structure in Structure.values) {
    test('enemy ${structure.name} isolates road construction', () {
      final base = MatchEngine.newGame(['A', 'B', 'C'], 56);
      final ring = base.topology.tileVertices.first;
      final start = ring[5], cut = ring[1], end = ring[3], far = ring[4];
      int edge(int a, int b) => base.topology.vertices[a].edges.firstWhere(
        (id) =>
            base.topology.edges[id].a == b || base.topology.edges[id].b == b,
      );
      final extension = edge(end, far);
      const track = StrategyDeck.innovation;
      final cardIndex = StrategyCards.deckForVersion(
        track,
        1,
      ).indexWhere((card) => card.power == CardPower.freeRoad);
      final players = base.players.toList();
      players[0] = players[0].copyWith(
        stores: {for (final r in Resource.values) r: 15},
        cards: [HeldCard(track, cardIndex, deckVersion: 1)],
      );
      final open = base.copyWith(
        phase: MatchPhase.actions,
        players: players,
        sites: {start: const Site(0, Structure.village)},
        roads: {
          edge(start, ring[0]): 0,
          edge(ring[0], cut): 0,
          edge(cut, ring[2]): 0,
          edge(ring[2], end): 0,
        },
      );
      bool freeRoad(MatchState s) => MatchEngine.legalCardPlays(
        s,
        0,
      ).any((play) => play.vertex == extension);
      expect(MatchEngine.legalVillage(open, end), isTrue);
      expect(MatchEngine.legalRoad(open, extension), isTrue);
      expect(freeRoad(open), isTrue);
      expect(MatchEngine.crownRoad(open, 0), 4);
      final blocked = open.copyWith(
        sites: {...open.sites, cut: Site(1, structure)},
      );
      expect(MatchEngine.crownRoad(blocked, 0), 2);
      for (final state in [
        blocked,
        RoomProtocol.readView(RoomProtocol.view(blocked, 0)),
      ]) {
        expect(MatchEngine.legalVillage(state, end), isFalse);
        expect(MatchEngine.legalRoad(state, extension), isFalse);
        expect(freeRoad(state), isFalse);
      }
      expect(
        () => MatchEngine.apply(blocked, PlaceVillage(end)),
        throwsStateError,
      );
      expect(
        () => MatchEngine.apply(blocked, PlaceRoad(extension)),
        throwsStateError,
      );
      expect(blocked.roads, open.roads);
      final alternate = blocked.copyWith(
        roads: {...blocked.roads, edge(start, far): 0, extension: 0},
      );
      expect(MatchEngine.legalVillage(alternate, end), isTrue);
      final anchored = blocked.copyWith(
        sites: {...blocked.sites, end: const Site(0, Structure.village)},
      );
      expect(MatchEngine.legalRoad(anchored, extension), isTrue);
      expect(freeRoad(anchored), isTrue);
      final legacy = blocked.copyWith(knightIsolationFromEvent: 1);
      expect(MatchEngine.legalVillage(legacy, end), isTrue);
      expect(MatchEngine.legalRoad(legacy, extension), isTrue);
      expect(freeRoad(legacy), isTrue);
    });
  }
}
