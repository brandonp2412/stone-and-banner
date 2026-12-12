import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/balance.dart';
import 'package:stone_and_banner/engine/heuristic_ai.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/network/room_protocol.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'advanced_test.dart' show draft, fund;
import 'new_gameplay_widget_test.dart' show capture;

MatchState seven() {
  var state = draft(
    55,
    3,
    MatchBalance.previousBaseline,
  ).copyWith(phase: MatchPhase.roll);
  final players = state.players.toList();
  for (var i = 0; i < players.length; i++) {
    players[i] = players[i].copyWith(
      stores: {
        for (final r in Resource.values) r: 0,
        if (i == 0) Resource.wood: 5,
        if (i == 0) Resource.wheat: 4,
      },
    );
  }
  state = state.copyWith(players: players);
  while (true) {
    final (a, b) = MatchEngine.expectedDice(state);
    if (a + b == 7) return state;
    state = state.copyWith(rollCount: state.rollCount + 1);
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final loader = FontLoader('NotoSans')
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    await loader.load();
  });

  test(
    'seven waits for a validated choice and returns chosen goods to bank',
    () {
      final before = seven();
      final (a, b) = MatchEngine.expectedDice(before);
      final rolled = MatchEngine.apply(before, RollDice(a, b));
      expect(rolled.pendingDiscards, {0: 4});
      expect(rolled.players[0].stores, before.players[0].stores);
      expect(() => MatchEngine.apply(rolled, MoveBandit(0)), throwsStateError);
      for (final goods in [
        {Resource.wood: 3},
        {Resource.wheat: 5, Resource.wood: -1},
        {Resource.ore: 4},
      ]) {
        expect(
          () => MatchEngine.apply(rolled, DiscardResources(0, goods)),
          throwsStateError,
        );
      }
      final event = DiscardResources(0, {Resource.wheat: 4});
      final after = MatchEngine.apply(rolled, event);
      expect(after.pendingDiscards, isEmpty);
      expect(after.players[0].stores[Resource.wood], 5);
      expect(after.players[0].stores[Resource.wheat], 0);
      expect(after.bank[Resource.wheat], rolled.bank[Resource.wheat]! + 4);
      final wire = RoomProtocol.eventFromJson(
        jsonDecode(jsonEncode(event.toJson())),
      );
      expect(wire.toJson(), event.toJson());
      final view = RoomProtocol.readView(RoomProtocol.view(rolled, 0));
      expect(view.pendingDiscards, {0: 4});
      expect(const HeuristicAi().choose(rolled), isA<DiscardResources>());
      final legacy = MatchEngine.apply(
        before,
        RollDice(a, b, chooseDiscards: false),
      );
      expect(legacy.pendingDiscards, isEmpty);
      expect(legacy.players[0].stores.values.fold<int>(0, (a, b) => a + b), 5);
    },
  );

  test('a rival discard blocks the turn instead of being auto-settled', () {
    final before = seven().copyWith(active: 1);
    final (a, b) = MatchEngine.expectedDice(before);
    final rolled = MatchEngine.apply(
      before,
      RollDice(a, b, parallelDiscards: true),
    );
    expect(rolled.pendingDiscards, {0: 4});
    expect(rolled.blocksTurnForDiscard, isTrue);
    expect(rolled.actingSeat, 0);
    expect(rolled.canDiscard(0), isTrue);
    final tile = (rolled.banditTile + 1) % rolled.board.tiles.length;
    for (final event in [MoveBandit(tile, victim: 0), const EndTurn()]) {
      expect(() => MatchEngine.apply(rolled, event), throwsStateError);
    }
    expect(MatchEngine.idleEvent(rolled), isA<DiscardResources>());
    final chosen = MatchEngine.apply(
      rolled,
      DiscardResources(0, {Resource.wheat: 4}),
    );
    expect(chosen.blocksTurnForDiscard, isFalse);
    expect(chosen.actingSeat, 1);
    final view = RoomProtocol.readView(RoomProtocol.view(rolled, 1));
    expect(view.parallelDiscards, isTrue);
    expect(view.blocksTurnForDiscard, isTrue);
  });

  test('parallel discards can be submitted in any order', () {
    final before = seven();
    final players = before.players.toList();
    players[1] = players[1].copyWith(stores: {Resource.wood: 10});
    final (a, b) = MatchEngine.expectedDice(before);
    final rolled = MatchEngine.apply(
      before.copyWith(players: players),
      RollDice(a, b, parallelDiscards: true),
    );
    final second = MatchEngine.apply(
      rolled,
      DiscardResources(1, {Resource.wood: 5}),
    );
    expect(second.pendingDiscards, {0: 4});
    expect(second.blocksTurnForDiscard, isTrue);
    final first = MatchEngine.apply(
      second,
      DiscardResources(0, {Resource.wheat: 4}),
    );
    expect(first.blocksTurnForDiscard, isFalse);
  });

  test('auto discard preserves a complete town upgrade over excess wood', () {
    final before = seven();
    final players = before.players.toList();
    players[0] = players[0].copyWith(
      stores: {Resource.wood: 5, Resource.wheat: 2, Resource.ore: 3},
    );
    final state = before.copyWith(players: players);
    final (a, b) = MatchEngine.expectedDice(state);
    final rolled = MatchEngine.apply(state, RollDice(a, b));
    final goods = MatchEngine.suggestedDiscard(rolled, 0);
    expect(goods, {Resource.wood: 5});
    final after = MatchEngine.apply(rolled, DiscardResources(0, goods));
    expect(after.pendingDiscards, isEmpty);
    expect(after.players[0].stores[Resource.wheat], 2);
    expect(after.players[0].stores[Resource.ore], 3);
  });

  for (final size in [
    const Size(1440, 900),
    const Size(800, 600),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('auto discard submits once at ${size.width}x${size.height}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final before = seven().copyWith(active: 1);
      final (a, b) = MatchEngine.expectedDice(before);
      var state = MatchEngine.apply(before, RollDice(a, b));
      final events = <MatchEvent>[];
      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('capture'),
          child: MaterialApp(
            theme: ThemeData(
              brightness: Brightness.dark,
              fontFamily: 'NotoSans',
            ),
            home: StatefulBuilder(
              builder: (context, update) => MatchView(
                state: state,
                online: true,
                visibleSeat: 0,
                onEvent: (event) => update(() {
                  events.add(event);
                  state = MatchEngine.apply(state, event);
                }),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byKey(const ValueKey('auto-discard'));
      expect(button, findsOneWidget);
      final tray = find.byKey(const ValueKey('resource-tile-wheat'));
      await tester.tap(tray);
      await tester.pump();
      expect(find.text('1 / 4 selected'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('resource-preview-wheat')))
            .data,
        '3',
      );
      await tester.tap(tray);
      await tester.pump();
      expect(find.text('2 / 4 selected'), findsOneWidget);
      expect(state.players[0].stores[Resource.wheat], 4);
      await tester.tap(find.byKey(const ValueKey('discard-remove-wheat')));
      await tester.pump();
      expect(find.text('1 / 4 selected'), findsOneWidget);
      if (const bool.fromEnvironment('STONE_VISUAL_CAPTURE')) {
        await tester.runAsync(
          () => capture(
            tester,
            '/tmp/stone-auto-discard-${size.width.toInt()}.png',
          ),
        );
      }
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(events.single, isA<DiscardResources>());
      expect(
        (events.single as DiscardResources).goods.values.reduce(
          (a, b) => a + b,
        ),
        4,
      );
      expect(state.pendingDiscards, isEmpty);
      expect(button, findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('the discard countdown leaves the rolling board mounted', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var state = seven();
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, refresh) => MatchView(
            state: state,
            onEvent: (event) => refresh(() {
              state = MatchEngine.apply(state, event);
            }),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 800));
    await tester.tap(find.byKey(const ValueKey('turn-roll')));
    await tester.pump();
    expect(find.text('45s'), findsOneWidget);
    final board = find.byKey(const ValueKey('board-interactive-paint'));
    final original = tester.widget(board);
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.text('44s'), findsOneWidget);
    expect(tester.widget(board), same(original));
  });

  testWidgets('modal requires exact selection and submits chosen resources', (
    tester,
  ) async {
    final before = seven();
    final (a, b) = MatchEngine.expectedDice(before);
    final state = MatchEngine.apply(before, RollDice(a, b));
    final events = <MatchEvent>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MatchView(state: state, onEvent: events.add),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final confirm = find.byKey(const ValueKey('discard-confirm'));
    await tester.tap(find.byKey(const ValueKey('resource-tile-coin')));
    await tester.pump();
    expect(find.text('0 / 4 selected'), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byKey(const ValueKey('resource-tile-wheat')));
      await tester.pump();
    }
    expect(find.text('4 / 4 selected'), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('resource-tile-wheat')));
    await tester.pump();
    expect(find.text('4 / 4 selected'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('discard-return-wheat')));
    await tester.pump();
    expect(find.text('3 / 4 selected'), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('resource-tile-wheat')));
    await tester.pump();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect((events.single as DiscardResources).goods, {Resource.wheat: 4});
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('minimized discard prevents bandit targeting until resolved', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var state = seven().copyWith(active: 1, phase: MatchPhase.actions);
    state = fund(state, 1, MatchEngine.effectiveRoadCost(state));
    state = MatchEngine.apply(
      state,
      PlaceRoad(MatchEngine.legalEdges(state).first),
    );
    state = fund(state, 1, {Resource.wood: 1});
    state = state.copyWith(active: 0, phase: MatchPhase.roll);
    final (a, b) = MatchEngine.expectedDice(state);
    state = MatchEngine.apply(state, RollDice(a, b));
    final tile = List.generate(state.board.tiles.length, (i) => i).firstWhere(
      (i) =>
          i != state.banditTile &&
          MatchEngine.banditVictims(state, i).contains(1),
    );
    final events = <MatchEvent>[];
    Widget screen() => MaterialApp(
      theme: ThemeData(brightness: Brightness.dark, fontFamily: 'NotoSans'),
      home: Scaffold(
        body: MatchView(state: state, onEvent: events.add),
      ),
    );
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('minimize-discard')));
    await tester.pumpAndSettle();
    final map = find.byKey(const ValueKey('realm-map'));
    final point =
        tester.getTopLeft(map) +
        BoardGeometry(tester.getSize(map))
            .tile(state.board.tiles[tile].position);
    await tester.tapAt(point);
    await tester.pumpAndSettle();
    expect(find.text('Bandit · choose who to rob'), findsNothing);
    expect(events, isEmpty);
    expect(find.text('Discard resources'), findsWidgets);
    expect(find.text('Move the Bandit'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('restore-discard')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byKey(const ValueKey('resource-tile-wheat')));
      await tester.pump();
      expect(find.text('${i + 1} / 4 selected'), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('discard-confirm')));
    await tester.pumpAndSettle();
    state = MatchEngine.apply(state, events.removeLast());
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    await tester.tapAt(point);
    await tester.pumpAndSettle();
    expect(find.text('Bandit · choose who to rob'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('action pages carry no turn status while a rival discards', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final before = seven().copyWith(active: 1);
    final (a, b) = MatchEngine.expectedDice(before);
    final state = MatchEngine.apply(before, RollDice(a, b));
    expect(state.actingSeat, 0);
    expect(state.active, 1);
    await tester.pumpWidget(
      MaterialApp(
        home: MatchView(
          state: state,
          online: true,
          visibleSeat: 1,
          observing: true,
          waitingMessage: 'Waiting for the host to confirm your move…',
          onEvent: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    // Who is discarding is shown on the player tiles and in the hint, not as
    // a header pushed into the Build, Trade, Cards and Realm pages.
    expect(find.byKey(const ValueKey('acting-player-status')), findsNothing);
    final page = find.byKey(const ValueKey('action-page-0'));
    expect(page, findsOneWidget);
    expect(
      find.descendant(of: page, matching: find.text(state.players[0].id)),
      findsNothing,
    );
    expect(
      find.descendant(of: page, matching: find.textContaining('Waiting for')),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('turn flag and countdown follow the required discard player', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final before = seven().copyWith(active: 1);
    final (a, b) = MatchEngine.expectedDice(before);
    final state = MatchEngine.apply(before, RollDice(a, b));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark, fontFamily: 'NotoSans'),
        builder: (_, child) =>
            RepaintBoundary(key: const ValueKey('capture'), child: child!),
        home: MatchView(
          state: state,
          online: true,
          visibleSeat: 1,
          observing: true,
          onEvent: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    Finder tile(int seat) => find.byKey(ValueKey('player-tile-$seat'));
    expect(
      find.descendant(of: tile(0), matching: find.byIcon(Icons.flag_rounded)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tile(1), matching: find.byIcon(Icons.flag_rounded)),
      findsNothing,
    );
    expect(
      find.descendant(of: tile(0), matching: find.textContaining('Discard')),
      findsOneWidget,
    );
    if (const bool.fromEnvironment('STONE_VISUAL_CAPTURE')) {
      await tester.runAsync(
        () => capture(
          tester,
          '/tmp/stone-bughunt-1909/discard-acting-player.png',
        ),
      );
    }
    await tester.pumpWidget(const SizedBox());
  });
}
