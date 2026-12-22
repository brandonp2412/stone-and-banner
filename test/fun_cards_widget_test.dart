import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/advanced.dart';
import 'package:stone_and_banner/engine/cards.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'strategy_cards_test.dart' as fixtures;

MatchState _holding(String id, {MatchPhase phase = MatchPhase.actions}) {
  final s = fixtures.prepared(cardDeckVersion: 5);
  final card = StrategyCards.funDefinitions.firstWhere((c) => c.id == id);
  final players = s.players.toList();
  players[0] = players[0].copyWith(
    cards: [
      HeldCard(
        card.track,
        StrategyCards.deckForVersion(
          card.track,
          5,
        ).indexWhere((c) => c.id == id),
        deckVersion: 5,
      ),
    ],
  );
  return s.copyWith(players: players, phase: phase);
}

Future<void> _openCard(
  WidgetTester tester,
  MatchState state,
  String id,
  List<MatchEvent> events,
) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MatchView(state: state, visibleSeat: 0, onEvent: events.add),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('match-tab-cards')));
  await tester.pumpAndSettle();
  final card = find.byKey(ValueKey('hand-card-$id-0'));
  await tester.ensureVisible(card);
  await tester.pumpAndSettle();
  await tester.tap(card);
  await tester.pumpAndSettle();
}

Future<void> _tapTile(WidgetTester tester, MatchState state, int tile) async {
  final map = find.byKey(const ValueKey('realm-map'));
  final geometry = BoardGeometry(tester.getSize(map));
  await tester.tapAt(
    tester.getTopLeft(map) + geometry.tile(state.board.tiles[tile].position),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Loaded Dice picks a total before the roll', (tester) async {
    final events = <MatchEvent>[];
    final state = _holding('loaded-dice', phase: MatchPhase.roll);
    await _openCard(tester, state, 'loaded-dice', events);
    expect(find.byKey(const ValueKey('card-roll-7')), findsNothing);
    final discard = tester.widget<TextButton>(
      find.byKey(const ValueKey('card-discard')),
    );
    expect(discard.onPressed, isNull, reason: 'discards wait for the roll');
    await tester.tap(find.byKey(const ValueKey('card-roll-9')));
    await tester.pumpAndSettle();
    final play = events.single as PlayStrategyCard;
    expect(play.roll, 9);
    expect(MatchEngine.roll(MatchEngine.apply(state, play)).dice, 9);
  });

  testWidgets('Clerical Error takes two taps on the map', (tester) async {
    final events = <MatchEvent>[];
    final state = _holding('clerical-error');
    await _openCard(tester, state, 'clerical-error', events);
    final option = MatchEngine.legalCardPlays(state, 0).first;
    await _tapTile(tester, state, option.tile!);
    expect(events, isEmpty);
    expect(find.text('Tap the hex to swap with'), findsOneWidget);
    await _tapTile(tester, state, option.tile!);
    expect(find.text('Tap a number to move'), findsOneWidget);
    await _tapTile(tester, state, option.tile!);
    await _tapTile(tester, state, option.otherTile!);
    final play = events.single as PlayStrategyCard;
    expect((play.tile, play.otherTile), (option.tile, option.otherTile));
  });

  testWidgets('Turncoat is played on a rival Guard', (tester) async {
    final events = <MatchEvent>[];
    var state = _holding('turncoat');
    final ownRoad = state.roads.entries.firstWhere((e) => e.value == 0).key;
    final edge = state.topology.edges[ownRoad];
    final spot = [
      edge.a,
      edge.b,
    ].firstWhere((v) => !state.sites.containsKey(v));
    state = state.copyWith(
      guards: {
        ...state.guards,
        spot: const GuardPiece(1, GuardRank.warden, true, -1),
      },
    );
    await _openCard(tester, state, 'turncoat', events);
    final map = find.byKey(const ValueKey('realm-map'));
    final geometry = BoardGeometry(tester.getSize(map));
    await tester.tapAt(
      tester.getTopLeft(map) + geometry.vertex(state.topology.vertices[spot]),
    );
    await tester.pumpAndSettle();
    // Turncoat is an attack, so it is confirmed in the card panel.
    if (events.isEmpty) {
      await tester.tap(find.byKey(const ValueKey('card-play')));
      await tester.pumpAndSettle();
    }
    final play = events.single as PlayStrategyCard;
    expect(play.vertex, spot);
    expect(tester.takeException(), isNull);
  });
}
