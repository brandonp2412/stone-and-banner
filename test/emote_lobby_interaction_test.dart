import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/ui/match_screen.dart';
import 'package:stone_and_banner/ui/match_end_modal.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/engine/emotes.dart';

import 'animation_history_regression_test.dart' show capture;

import 'package:stone_and_banner/ui/p2p_room_page.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

void main() {
  setUpAll(() async {
    await (FontLoader(
      'NotoSans',
    )..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'gameplay_hints_enabled': false,
    }),
  );
  Widget app(Widget child) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(fontFamily: 'NotoSans', brightness: Brightness.dark),
    home: child,
  );
  testWidgets(
    'expanded menu sends sunglasses and hurry up on compact display',
    (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final sent = <String>[];
      final state = tableWithSupplies();
      await tester.runAsync(loadTabletopArt);
      await tester.pumpWidget(
        app(
          MatchView(
            state: state,
            online: true,
            viewingSeat: 0,
            observing: true,
            onEvent: (_) {},
            onEmote: sent.add,
          ),
        ),
      );
      for (final emoji in ['😎', '👉⌚']) {
        await tester.tap(find.byKey(const ValueKey('match-react')));
        await tester.pumpAndSettle();
        final option = find.byKey(ValueKey('emote-$emoji'));
        await tester.ensureVisible(option);
        await tester.pumpAndSettle();
        await tester.tap(option);
        await tester.pumpAndSettle();
      }
      expect(sent, ['😎', '👉⌚']);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  for (final size in [
    const Size(393, 852),
    const Size(844, 390),
    const Size(1440, 900),
  ]) {
    testWidgets('two-column reaction picker at ${size.width}x${size.height}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final sent = <String>[];
      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('capture'),
          child: app(
            MatchView(
              state: tableWithSupplies(),
              online: true,
              viewingSeat: 0,
              onEvent: (_) {},
              onEmote: sent.add,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('match-react')));
      await tester.pumpAndSettle();
      final options = [
        for (final emoji in gameEmotes) find.byKey(ValueKey('emote-$emoji')),
      ];
      expect(options, hasLength(10));
      expect(find.byKey(const ValueKey('emote-😄')), findsNothing);
      final centers = options.map(tester.getCenter).toList();
      expect(centers.map((p) => p.dx).toSet(), hasLength(2));
      for (var i = 0; i < centers.length; i += 2) {
        expect(centers[i].dy, centers[i + 1].dy);
        expect(centers[i].dx, lessThan(centers[i + 1].dx));
      }
      if (Platform.environment['STONE_CAPTURE'] == '1') {
        await tester.runAsync(() async {
          // Let the asynchronous asset decode complete before capturing.
          await Future<void>.delayed(const Duration(milliseconds: 150));
        });
        await tester.pump();
        await capture(
          tester,
          '/tmp/stone-emote-grid-${size.width.toInt()}.png',
        );
      }
      await tester.tap(find.byKey(const ValueKey('emote-😂')));
      await tester.pumpAndSettle();
      expect(sent, ['😂']);
      expect(tester.takeException(), isNull);
    });
  }
  for (final size in [
    const Size(393, 852),
    const Size(393, 650),
    const Size(844, 390),
    const Size(960, 900),
    const Size(1920, 900),
  ]) {
    testWidgets('emote anchor stays fixed through results at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final state = tableWithSupplies();
      final sent = <String>[];
      Widget match(MatchState state) => RepaintBoundary(
        key: const ValueKey('capture'),
        child: app(
          MatchView(
            state: state,
            online: true,
            viewingSeat: 0,
            onEvent: (_) {},
            onEmote: sent.add,
          ),
        ),
      );
      await tester.runAsync(loadTabletopArt);
      await tester.pumpWidget(match(state));
      await tester.pump(const Duration(milliseconds: 1200));
      final react = find.byKey(
        ValueKey(size.width == 1920 ? 'emote-👋' : 'match-react'),
      );
      expect(react.hitTestable(), findsOneWidget);
      final initial = tester.getRect(react);
      if (Platform.environment['STONE_CAPTURE'] == '1') {
        await capture(
          tester,
          '/tmp/stone-anchor-${size.width.toInt()}-${size.height.toInt()}-board.png',
        );
      }
      await tester.pumpWidget(
        match(state.copyWith(phase: MatchPhase.finished)),
      );
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.byType(MatchEndModal), findsOneWidget);
      expect(react.hitTestable(), findsOneWidget);
      expect(tester.getRect(react), initial);
      if (Platform.environment['STONE_CAPTURE'] == '1') {
        await capture(
          tester,
          '/tmp/stone-anchor-${size.width.toInt()}-${size.height.toInt()}-results.png',
        );
      }
      await tester.tap(react);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      if (size.width != 1920) {
        final wave = find.byKey(const ValueKey('emote-👋'));
        await tester.ensureVisible(wave);
        await tester.tap(wave);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(sent, ['👋']);
      await tester.tap(find.byKey(const ValueKey('match-finale-review')));
      await tester.pumpAndSettle();
      expect(react.hitTestable(), findsOneWidget);
      expect(tester.getRect(react), initial);
      await tester.tap(find.byKey(const ValueKey('reopen-match-finale')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1200));
      expect(tester.getRect(react), initial);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('reactions appear above the results screen', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(loadTabletopArt);
    await tester.pumpWidget(
      app(
        RepaintBoundary(
          key: const ValueKey('capture'),
          child: MatchView(
            state: tableWithSupplies().copyWith(phase: MatchPhase.finished),
            onEvent: (_) {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.tap(find.byKey(const ValueKey('match-react')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final option = find.byKey(const ValueKey('emote-😎'));
    await tester.ensureVisible(option);
    await tester.tap(option);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(MatchEndModal), findsOneWidget);
    expect(find.byKey(const ValueKey('center-emote-empty')), findsNothing);
    if (Platform.environment['STONE_CAPTURE'] == '1') {
      await capture(tester, '/tmp/stone-five-finale.png');
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'newly connected lobby player gets a visible, nonblocking alert',
    (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app(const P2pRoomPage()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('p2p-host')));
      await tester.pumpAndSettle();
      final dynamic page = tester.state(find.byType(P2pRoomPage));
      final dynamic room = page.room;
      room.players = <String>['Host', 'Mira'];
      room.connectedPlayers = <bool>[true, true];
      room.notifyListeners();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Mira joined the lobby'), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
      expect(find.byKey(const ValueKey('lobby-player-1')), findsOneWidget);
      expect(
        tester
            .getRect(find.text('Mira joined the lobby'))
            .overlaps(tester.getRect(find.byKey(const ValueKey('p2p-start')))),
        isFalse,
      );
      room.notifyListeners();
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Mira joined the lobby'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
