import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/ui/strategy_hand.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'portrait_visual_audit_test.dart' show portraitSetup;

import 'package:stone_and_banner/engine/cards.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/network/room_protocol.dart';

import 'strategy_cards_test.dart' as fixtures;

void main() {
  test('v4 preserves v3 physical positions; exact deck weights', () {
    final counts = <int>[];
    for (final track in StrategyDeck.values) {
      final old = StrategyCards.deckForVersion(track, 3);
      final deck = StrategyCards.deckForVersion(track, 4);
      expect(deck.take(old.length), old);
      counts.add(deck.length);
    }
    expect(counts, [22, 20, 24]);
    expect(StrategyCards.offensiveDefinitions.map((c) => c.copies), [
      2,
      2,
      1,
      1,
    ]);
  });

  for (final card in StrategyCards.offensiveDefinitions) {
    test('${card.name}: legal targets, protections, effects and wire view', () {
      var s = fixtures
          .prepared(cardDeckVersion: 4)
          .copyWith(round: 20, guards: {});
      final v = s.topology.vertices.firstWhere(
        (v) =>
            !s.sites.containsKey(v.id) &&
            !s.topology.neighbours(v.id).any(s.sites.containsKey),
      );
      final road = s.topology.edges
          .asMap()
          .entries
          .firstWhere(
            (e) => !s.roads.containsKey(e.key) && e.key != v.edges.first,
          )
          .key;
      final structure = switch (true) {
        _ when card.power == CardPower.siege => Structure.capital,
        _ => card.power == CardPower.annex ? Structure.town : Structure.village,
      };
      s = s.copyWith(
        sites: {...s.sites, v.id: Site(1, structure)},
        roads: {...s.roads, v.edges.first: 0, road: 1},
      );
      s = fixtures.holding(s, card);
      expect(MatchEngine.legalCardPlays(s.copyWith(round: 1), 0), isEmpty);
      final options = MatchEngine.legalCardPlays(s, 0);
      final target = card.power == CardPower.sabotageRoad ? road : v.id;
      final play = options.firstWhere(
        (o) => o.vertex == target && o.target == 1,
      );
      expect(
        RoomProtocol.readView(RoomProtocol.view(s, 0))
            .current
            .cards
            .single
            .definition
            .id,
        card.id,
      );
      expect(
        (RoomProtocol.view(s, 0)['options'] as Map)['0'],
        contains(equals(play.toJson())),
      );
      if (card.power != CardPower.sabotageRoad) {
        expect(
          MatchEngine.legalCardPlays(
            s.copyWith(fortified: {v.id}),
            0,
          ).any((o) => o.vertex == v.id),
          isFalse,
        );
        expect(
          MatchEngine.legalCardPlays(
            s.copyWith(sites: {...s.sites}..remove(v.id)),
            0,
          ),
          isEmpty,
        );
      }
      final counter = StrategyCards.deckForVersion(
        StrategyDeck.governance,
        4,
      ).firstWhere((c) => c.id == 'defection');
      final challenged = fixtures
          .holding(s.copyWith(active: 1), counter)
          .copyWith(active: s.active);
      final pending = MatchEngine.apply(challenged, play);
      expect(pending.tactical, isNotNull);
      final victimView = RoomProtocol.readView(RoomProtocol.view(pending, 1));
      expect(victimView.players[s.active].cards, isEmpty);
      expect(
        MatchEngine.counterCards(victimView, 1, victimView.tactical!.card!),
        [0],
      );
      final canceled = MatchEngine.apply(
        pending,
        RespondTactical(
          pending.tactical!.id,
          1,
          TacticalChoice.counter,
          cardIndex: 0,
        ),
      );
      expect(canceled.sites[v.id]?.owner, challenged.sites[v.id]?.owner);
      expect(canceled.roads, challenged.roads);
      expect(canceled.current.cards, isEmpty);
      expect(canceled.current.stores, challenged.current.stores);
      fixtures.checkCards(canceled);
      final passed = MatchEngine.apply(
        pending,
        RespondTactical(pending.tactical!.id, 1, TacticalChoice.pass),
      );
      expect(passed.current.cards, isEmpty);
      expect(
        passed.sites[v.id]?.owner,
        MatchEngine.apply(s, play).sites[v.id]?.owner,
      );
      expect(passed.roads, MatchEngine.apply(s, play).roads);
      fixtures.checkConservation(passed);
      final next = MatchEngine.apply(s, play);
      if (card.power == CardPower.sabotageRoad) {
        expect(next.roads.containsKey(road), isFalse);
      } else if (card.power == CardPower.annex) {
        expect(next.sites[v.id]?.owner, 0);
        expect(next.sites[v.id]?.structure, structure);
      } else {
        expect(next.sites.containsKey(v.id), isFalse);
      }
      expect(next.current.cards, isEmpty);
      for (final cost in StrategyCards.offensiveCost(card.power).entries) {
        expect(
          next.current.stores[cost.key],
          s.current.stores[cost.key]! - cost.value,
        );
      }
      fixtures.checkCards(next);
      fixtures.checkConservation(next);
      final remote = RoomProtocol.readView(RoomProtocol.view(next, 1));
      expect(remote.sites[v.id]?.owner, next.sites[v.id]?.owner);
      expect(remote.sites[v.id]?.structure, next.sites[v.id]?.structure);
      expect(remote.roads, next.roads);
      expect(
        MatchEngine.snapshot(next),
        MatchEngine.snapshot(MatchEngine.apply(s, play)),
      );
    });
  }

  for (final width in [393.0, 1000.0]) {
    testWidgets('offensive card gallery at $width', (tester) async {
      await (FontLoader(
        'NotoSans',
      )..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))).load();
      await (FontLoader(
        'NotoSans',
      )..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf'))).load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      tester.view.physicalSize = Size(width, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var state = fixtures
          .prepared(cardDeckVersion: 4)
          .copyWith(round: 20, guards: {});
      for (final card in StrategyCards.offensiveDefinitions) {
        state = fixtures.holding(state, card);
      }
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            fontFamily: 'NotoSans',
          ),
          home: Scaffold(
            body: RepaintBoundary(
              key: const ValueKey('offensive-card-gallery'),
              child: SingleChildScrollView(child: StrategyHand(state: state)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byKey(const ValueKey('offensive-card-gallery')),
        matchesGoldenFile('goldens/offensive_cards_${width.toInt()}.png'),
      );
    });
  }

  for (final size in [const Size(1440, 900), const Size(393, 852)]) {
    testWidgets('destructive map target confirms and cancels at $size', (
      tester,
    ) async {
      await portraitSetup(tester);
      tester.view.physicalSize = size;
      await tester.runAsync(loadTabletopArt);
      var s = fixtures
          .prepared(cardDeckVersion: 4)
          .copyWith(round: 20, guards: {});
      final road = s.topology.edges
          .firstWhere((e) => !s.roads.containsKey(e.id))
          .id;
      s = fixtures.holding(
        s.copyWith(roads: {...s.roads, road: 1}),
        StrategyCards.offensiveDefinitions.first,
      );
      final options = MatchEngine.legalCardPlays(s, 0);
      expect(options, isNotEmpty);
      final events = <MatchEvent>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.dark, fontFamily: 'NotoSans'),
          home: Scaffold(
            body: MatchView(state: s, visibleSeat: 0, onEvent: events.add),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (size.width < 600) {
        await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('match-tab-cards')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('hand-card-road-sabotage-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('card-choose-map')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('cancel-card-map-target')),
        findsOneWidget,
      );
      final surface = tester.renderObject<RenderBox>(
        find.byKey(const ValueKey('realm-map')),
      );
      final geometry = BoardGeometry(surface.size);
      final edge = s.topology.edges[options.first.vertex!];
      final position = surface.localToGlobal(
        (geometry.vertex(s.topology.vertices[edge.a]) +
                geometry.vertex(s.topology.vertices[edge.b])) /
            2,
      );
      await tester.tapAt(position);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('inline-card-panel')), findsOneWidget);
      expect(find.byKey(const ValueKey('card-target')), findsOneWidget);
      // The card's cost is previewed on the resource tray before playing.
      expect(find.byKey(const ValueKey('card-preview')), findsOneWidget);
      expect(events, isEmpty);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/offensive_target_${size.width.toInt()}.png'),
      );
      await tester.tap(find.byKey(const ValueKey('card-close')));
      await tester.pumpAndSettle();
      expect(events, isEmpty);
      expect(
        find.byKey(const ValueKey('cancel-card-map-target')),
        findsOneWidget,
      );
      await tester.tapAt(position);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('card-play')));
      await tester.pumpAndSettle();
      expect(events.single.toJson(), options.first.toJson());
      expect(tester.takeException(), isNull);
    });
  }
}
