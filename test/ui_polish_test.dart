import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/cost_chips.dart';
import 'package:stone_and_banner/ui/match_screen.dart';
import 'package:stone_and_banner/ui/resource_icon.dart';

import 'animation_history_regression_test.dart' show capture;

const _stores = {
  Resource.wood: 1,
  Resource.brick: 0,
  Resource.wheat: 1,
  Resource.wool: 0,
  Resource.ore: 1,
  Resource.paper: 0,
  Resource.cloth: 0,
  Resource.coin: 1,
};

MatchState _threePlayers() {
  var state = MatchEngine.newGame(['Rowan', 'Elara', 'Mira'], 804);
  for (var i = 0; i < 6; i++) {
    state = MatchEngine.apply(
      state,
      PlaceVillage(MatchEngine.legalVertices(state).first),
    );
    state = MatchEngine.apply(
      state,
      PlaceRoad(MatchEngine.legalEdges(state).first),
    );
  }
  final players = state.players.toList();
  players[state.active] = state.current.copyWith(stores: _stores);
  return state.copyWith(phase: MatchPhase.actions, players: players);
}

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'gameplay_hints_enabled': false,
    }),
  );

  for (final (name, size, brightness, platform) in [
    ('phone', const Size(360, 780), Brightness.dark, TargetPlatform.android),
    (
      'phone-light',
      const Size(360, 780),
      Brightness.light,
      TargetPlatform.android,
    ),
    (
      'landscape',
      const Size(780, 360),
      Brightness.dark,
      TargetPlatform.android,
    ),
    ('desktop', const Size(1050, 1040), Brightness.dark, TargetPlatform.linux),
    (
      'desktop-narrow',
      const Size(432, 768),
      Brightness.dark,
      TargetPlatform.linux,
    ),
  ]) {
    testWidgets('shortages and controls read clearly on $name', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await loadTabletopArt();
        await loadResourceIcons();
      });
      final state = _threePlayers();
      final phone = size.height > size.width;
      Future<void> shot(String page) async {
        expect(tester.takeException(), isNull, reason: page);
        if (Platform.environment['STONE_CAPTURE'] == '1') {
          await capture(tester, '/tmp/stone-polish-$name-$page.png');
        }
      }

      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('capture'),
          child: MaterialApp(
            theme: ThemeData(
              brightness: brightness,
              fontFamily: 'NotoSans',
              platform: platform,
            ),
            home: Scaffold(
              body: MatchView(state: state, onEvent: (_) {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (phone) {
        final tiles = [
          for (var seat = 0; seat < 3; seat++)
            tester.getRect(find.byKey(ValueKey('player-tile-$seat'))),
        ];
        expect(tiles.map((tile) => tile.top).toSet(), hasLength(1));
        for (final tile in tiles) {
          expect(tile.right, lessThanOrEqualTo(size.width));
        }
      }
      if (size.width < 900) {
        final actions = tester.getRect(
          find.byKey(const ValueKey('mobile-open-actions')),
        );
        final done = tester.getRect(find.byKey(const ValueKey('turn-actions')));
        expect(done.height, actions.height);
        expect(done.bottom, actions.bottom);
        expect(done.left, greaterThan(actions.right));
      }
      await shot('board');

      if (size.width < 900) {
        await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
        await tester.pumpAndSettle();
      }
      Finder inButton(String id, String text) => find.descendant(
        of: find.byKey(ValueKey('build-$id')),
        matching: find.text(text),
      );
      // The hidden copy that reserves height shows an empty hand instead.
      expect(inButton('upgrade', '1/3'), findsOneWidget);
      expect(inButton('activate', 'No Guards yet'), findsOneWidget);
      expect(inButton('road', '0/1'), findsWidgets);
      // Compact desktop density must not press the content onto the border.
      for (final (id, title) in [('road', 'Road'), ('fortify', 'Fortify')]) {
        final button = tester.getRect(find.byKey(ValueKey('build-$id')));
        final chips = find.descendant(
          of: find.byKey(ValueKey('build-$id')),
          matching: find.byType(CostChips),
        );
        expect(
          tester.getRect(inButton(id, title)).top - button.top,
          greaterThanOrEqualTo(6),
        );
        expect(
          button.bottom - tester.getRect(chips.last).bottom,
          greaterThanOrEqualTo(6),
        );
      }
      // Capital goods that wrap must not slip back under the label.
      final capitalCost = find.byWidgetPredicate(
        (widget) => widget is CostChips && widget.label == 'Capital',
      );
      final icons = find.descendant(
        of: capitalCost.last,
        matching: find.byType(ResourceIcon),
      );
      expect(icons, findsNWidgets(5));
      final labelEnd = tester
          .getRect(
            find.descendant(
              of: capitalCost.last,
              matching: find.text('Capital'),
            ),
          )
          .right;
      for (var i = 0; i < 5; i++) {
        expect(tester.getRect(icons.at(i)).left, greaterThan(labelEnd));
      }
      if (name == 'desktop-narrow') {
        // Capital fits on one line here, so nothing reserves a blank one.
        final upgrade = find.byKey(const ValueKey('build-upgrade'));
        final capital = find.descendant(
          of: upgrade,
          matching: find.text('Capital'),
        );
        expect(
          tester.getRect(upgrade).bottom - tester.getRect(capital.last).bottom,
          lessThan(16),
        );
      }
      await shot('build');

      await tester.tap(find.byKey(const ValueKey('match-tab-realm')));
      await tester.pumpAndSettle();
      for (final track in StrategyDeck.values) {
        final develop = find.byKey(ValueKey('develop-${track.name}'));
        final reason = find.byKey(ValueKey('develop-reason-${track.name}'));
        final open = MatchEngine.canDevelop(state, track);
        expect(develop, open ? findsOneWidget : findsNothing);
        expect(reason, open ? findsNothing : findsOneWidget);
      }
      await shot('realm');

      await tester.tap(find.byKey(const ValueKey('match-tab-trade')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('create-player-offer')));
      await tester.pumpAndSettle();
      await shot('trade');
      await tester.tap(find.byKey(const ValueKey('trade-kind-bank')));
      await tester.pumpAndSettle();
      await shot('bank');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('a scarred village shows its Rebuild price', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final base = _threePlayers();
    Future<Rect> show(MatchState state) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'NotoSans'),
          home: Scaffold(
            body: MatchView(state: state, onEvent: (_) {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final open = find.byKey(const ValueKey('mobile-open-actions'));
      if (open.evaluate().isNotEmpty) {
        await tester.tap(open);
        await tester.pumpAndSettle();
      }
      return tester.getRect(find.byKey(const ValueKey('build-upgrade')));
    }

    final before = await show(base);
    expect(find.textContaining('Rebuild: '), findsNothing);
    final after = await show(
      base.copyWith(reaverScars: base.sites.keys.toSet()),
    );
    expect(find.text('Rebuild: 1 wheat · 2 ore'), findsOneWidget);
    expect(after, before);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
