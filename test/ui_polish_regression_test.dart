import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/engine/emotes.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/ui/emote_icon.dart';
import 'package:stone_and_banner/ui/match_activity.dart';
import 'package:stone_and_banner/ui/match_screen.dart';
import 'package:stone_and_banner/ui/resource_icon.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

void main() {
  _reactionColumnTests();
  setUp(() {
    SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
  });

  testWidgets('desktop prefers village over guard at shared junction', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final original = tableWithSupplies();
    final junction = Iterable<int>.generate(original.topology.vertices.length)
        .firstWhere(
          (v) =>
              !original.sites.containsKey(v) &&
              !original.guards.containsKey(v) &&
              !original.topology
                  .neighbours(v)
                  .any(original.sites.containsKey) &&
              original.topology.vertices[v].edges.any(
                (e) => !original.roads.containsKey(e),
              ),
        );
    final newEdge = original.topology.vertices[junction].edges.firstWhere(
      (e) => !original.roads.containsKey(e),
    );
    final state = original.copyWith(
      roads: {...original.roads, newEdge: original.active},
    );
    expect(MatchEngine.legalVillage(state, junction), isTrue);
    expect(MatchEngine.legalRecruit(state, junction), isTrue);
    await tester.runAsync(loadTabletopArt);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'NotoSans', brightness: Brightness.dark),
        home: MatchView(state: state, onEvent: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    final board = find.byKey(const ValueKey('realm-map'));
    final geometry = BoardGeometry(tester.getSize(board));
    final point =
        tester.getTopLeft(board) +
        geometry.vertex(state.topology.vertices[junction]);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(point);
    await tester.pump();
    expect(find.textContaining('Build a village'), findsOneWidget);
    await tester.tapAt(point);
    await tester.pumpAndSettle();
    expect(
      find.ancestor(
        of: find.text('Build village'),
        matching: find.byType(OutlinedButton),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.text('Build Guard'),
        matching: find.byType(OutlinedButton),
      ),
      findsOneWidget,
    );
    await mouse.removePointer();
  });

  for (final size in [
    const Size(900, 600),
    const Size(1280, 720),
    const Size(1440, 900),
    const Size(1920, 1080),
  ]) {
    testWidgets(
      'desktop shows reactions under the player and activity in the top toast at $size',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final state = tableWithSupplies();
        Widget screen(int serial, {String? emoji, MatchState? snapshot}) =>
            MaterialApp(
              theme: ThemeData(
                fontFamily: 'NotoSans',
                brightness: Brightness.dark,
              ),
              home: MatchView(
                state: snapshot ?? state,
                online: true,
                viewingSeat: 0,
                observing: true,
                onEvent: (_) {},
                onEmote: (_) {},
                networkEmote: emoji,
                networkEmoteSerial: serial,
                networkEmoteSeat: 1,
              ),
            );
        await tester.runAsync(loadTabletopArt);
        await tester.pumpWidget(screen(0));
        await tester.runAsync(loadTabletopArt);
        for (var i = 0; i < state.players.length; i++) {
          expect(find.byKey(ValueKey('player-emote-$i')), findsNothing);
          expect(find.byKey(ValueKey('activity-seat-$i')), findsNothing);
        }
        var serial = 0;
        final toast = find.byKey(const ValueKey('match-activity-notice'));
        for (final emoji in gameEmotes) {
          await tester.pumpWidget(screen(++serial, emoji: emoji));
          await tester.pump(const Duration(milliseconds: 450));
          expectReactionUnderTile(tester, emoji, 1);
        }
        final after = state.copyWith(
          events: [
            ...state.events,
            DiscardResources(1, {Resource.wheat: 3}),
          ],
        );
        await tester.pumpWidget(screen(serial, snapshot: after));
        await tester.pump(const Duration(milliseconds: 450));
        expect(
          find.descendant(of: toast, matching: find.textContaining('Ben')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: toast,
            matching: find.textContaining('3 resources gone'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.runAsync(loadTabletopArt);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final size in [
    const Size(640, 320),
    const Size(844, 390),
    const Size(390, 844),
  ]) {
    testWidgets('mobile reactions slide down under the player card at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final state = tableWithSupplies();
      Widget screen(int serial, String? emoji) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'NotoSans', brightness: Brightness.dark),
        home: MatchView(
          state: state,
          online: true,
          viewingSeat: 0,
          observing: true,
          onEvent: (_) {},
          onEmote: (_) {},
          networkEmote: emoji,
          networkEmoteSerial: serial,
          networkEmoteSeat: 1,
        ),
      );
      await tester.runAsync(loadTabletopArt);
      await tester.pumpWidget(screen(0, null));
      for (var i = 0; i < state.players.length; i++) {
        expect(find.byKey(ValueKey('player-emote-$i')), findsNothing);
        expect(find.byKey(ValueKey('activity-seat-$i')), findsNothing);
      }
      var serial = 0;
      for (final emoji in gameEmotes) {
        await tester.pumpWidget(screen(++serial, emoji));
        await tester.pump(const Duration(milliseconds: 700));
        expectReactionUnderTile(tester, emoji, 1);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('another player discards with a comic insult', (tester) async {
    final before = MatchEngine.newGame(['Alex', 'Mira', 'Sam'], 901);
    final after = before.copyWith(
      events: [
        ...before.events,
        DiscardResources(1, {Resource.wheat: 3}),
      ],
    );
    Widget screen(MatchState state) => MaterialApp(
      theme: ThemeData(fontFamily: 'NotoSans', brightness: Brightness.dark),
      home: Scaffold(body: MatchActivity(state: state, viewerSeat: 0)),
    );
    await tester.runAsync(loadTabletopArt);
    await tester.pumpWidget(screen(before));
    await tester.runAsync(loadTabletopArt);
    await tester.pumpWidget(screen(after));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Mira'), findsOneWidget);
    expect(find.textContaining('mugged'), findsOneWidget);
    expect(find.textContaining('3 resources gone'), findsOneWidget);
    await tester.runAsync(loadTabletopArt);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('blocked bandit displays its humiliation on the board', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final original = tableWithSupplies();
    final tile = original.board.tiles.indexWhere(
      (t) => t.productionNumber != null,
    );
    expect(tile, isNonNegative);
    final number = original.board.tiles[tile].productionNumber!;
    final before = original.copyWith(banditTile: tile);
    final after = before.copyWith(
      dice: number,
      events: [...before.events, RollDice(number ~/ 2, number - number ~/ 2)],
    );
    Widget screen(MatchState state) => MaterialApp(
      theme: ThemeData(fontFamily: 'NotoSans', brightness: Brightness.dark),
      home: MatchView(state: state, onEvent: (_) {}, observing: true),
    );
    await tester.runAsync(loadResourceIcons);
    await tester.runAsync(loadTabletopArt);
    await tester.pumpWidget(screen(before));
    await tester.runAsync(loadTabletopArt);
    await tester.pumpWidget(screen(after));
    await tester.pump(const Duration(milliseconds: 1150));
    await tester.runAsync(loadTabletopArt);
    await tester.pumpWidget(const SizedBox());
  });
}

/// Finds the reaction toast showing [emoji].
Finder reactionToast(String emoji) => find.ancestor(
  of: find.byWidgetPredicate((w) => w is GameEmoteIcon && w.emoji == emoji),
  matching: find.byWidgetPredicate(
    (w) => '${w.key}'.contains('reaction-toast-'),
  ),
);

void expectReactionUnderTile(WidgetTester tester, String emoji, int seat) {
  final toast = reactionToast(emoji);
  expect(toast, findsOneWidget);
  final tile = tester.getRect(find.byKey(ValueKey('player-tile-$seat')));
  final rect = tester.getRect(toast);
  expect(rect.top, greaterThanOrEqualTo(tile.bottom));
  expect(rect.center.dx, closeTo(tile.center.dx, 1));
}

void _reactionColumnTests() {
  Widget screen(MatchState state, List<EmoteEvent> log) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(fontFamily: 'NotoSans', brightness: Brightness.dark),
    home: MatchView(
      state: state,
      online: true,
      viewingSeat: 0,
      observing: true,
      onEvent: (_) {},
      onEmote: (_) {},
      networkEmote: log.isEmpty ? null : log.last.emoji,
      networkEmoteSerial: log.isEmpty ? 0 : log.last.serial,
      networkEmoteSeat: log.isEmpty ? null : log.last.seat,
      networkEmoteLog: log,
    ),
  );

  Future<void> show(WidgetTester tester, MatchState state, int players) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.runAsync(loadTabletopArt);
    await tester.pumpWidget(screen(state, const []));
  }

  testWidgets('reactions in different columns show together', (tester) async {
    final state = MatchEngine.newGame(['Ada', 'Ben', 'Cora'], 901);
    await show(tester, state, 3);
    await tester.pumpWidget(
      screen(state, const [
        (seat: 1, emoji: '👋', serial: 1),
        (seat: 2, emoji: '😂', serial: 2),
      ]),
    );
    await tester.pump(const Duration(milliseconds: 450));
    expectReactionUnderTile(tester, '👋', 1);
    expectReactionUnderTile(tester, '😂', 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a reaction in the same column replaces the last', (
    tester,
  ) async {
    final state = MatchEngine.newGame(['Ada', 'Ben', 'Cora', 'Dev'], 901);
    await show(tester, state, 4);
    final upper = tester.getRect(find.byKey(const ValueKey('player-tile-1')));
    final lower = tester.getRect(find.byKey(const ValueKey('player-tile-3')));
    expect(lower.center.dx, closeTo(upper.center.dx, 1));
    await tester.pumpWidget(
      screen(state, const [
        (seat: 1, emoji: '👋', serial: 1),
        (seat: 3, emoji: '😂', serial: 2),
      ]),
    );
    await tester.pump(const Duration(milliseconds: 450));
    expect(reactionToast('👋'), findsNothing);
    expectReactionUnderTile(tester, '😂', 3);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
