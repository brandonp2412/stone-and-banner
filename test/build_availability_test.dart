import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/advanced.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'animation_history_regression_test.dart' show capture;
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

  for (final size in [const Size(393, 852), const Size(1440, 1000)]) {
    testWidgets('stable Build grid and legal purchases at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final base = tableWithSupplies();
      final initial = MatchEngine.newGame(
        base.players.map((p) => p.id).toList(),
        base.seed,
      );
      final setupRoad = MatchEngine.apply(
        initial,
        PlaceVillage(MatchEngine.legalVertices(initial).first),
      );
      final poor = base.copyWith(
        players: [
          for (final player in base.players)
            player.copyWith(
              stores: {for (final good in Resource.values) good: 0},
            ),
        ],
      );
      final guardVertex =
          MatchEngine.legalVertices(base).firstOrNull ??
          List.generate(
            base.topology.vertices.length,
            (i) => i,
          ).firstWhere((i) => !base.sites.containsKey(i));
      final withGuard = base.copyWith(
        guards: {
          guardVertex: const GuardPiece(0, GuardRank.sentinel, true, -1),
        },
      );
      final ids = [
        'road',
        'village',
        'upgrade',
        'fortify',
        'recruit',
        'activate',
        'promote',
        'guardMove',
      ];
      final events = <MatchEvent>[];
      Future<void> show(MatchState state) async {
        await tester.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('capture'),
            child: MaterialApp(
              theme: ThemeData(
                useMaterial3: true,
                brightness: Brightness.dark,
                fontFamily: 'NotoSans',
              ),
              home: MatchView(
                state: state,
                viewingSeat: 0,
                onEvent: events.add,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Finder button(String id) => find.byKey(ValueKey('build-$id'));
      bool enabled(String id) =>
          tester.widget<OutlinedButton>(button(id)).onPressed != null;
      Map<String, Rect> positions() => {
        for (final id in ids) id: tester.getRect(button(id)),
      };
      await tester.runAsync(loadTabletopArt);
      await show(initial);
      if (size.width < 900) {
        await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
        await tester.pumpAndSettle();
      }
      final start = positions();
      expect(
        find.descendant(
          of: find.byKey(
            size.width < 900
                ? const ValueKey('mobile-action-hub')
                : const PageStorageKey('panel-0'),
          ),
          matching: find.text('Place your village'),
        ),
        findsNothing,
      );
      for (final id in ids) {
        expect(enabled(id), isFalse, reason: id);
      }
      if (Platform.environment['STONE_CAPTURE'] == '1') {
        await capture(
          tester,
          '/tmp/stone-build-${size.width.toInt()}-setup.png',
        );
      }
      await show(setupRoad);
      expect(positions(), start);
      await show(poor);
      expect(positions(), start);
      for (final id in ids) {
        expect(enabled(id), isFalse, reason: id);
      }
      if (Platform.environment['STONE_CAPTURE'] == '1') {
        await capture(
          tester,
          '/tmp/stone-build-${size.width.toInt()}-poor.png',
        );
      }
      await show(base);
      expect(positions(), start);
      expect(enabled('road'), isTrue);
      expect(enabled('upgrade'), isTrue);
      expect(enabled('promote'), isFalse);
      await show(withGuard);
      expect(enabled('promote'), isTrue);
      if (Platform.environment['STONE_CAPTURE'] == '1') {
        await capture(
          tester,
          '/tmp/stone-build-${size.width.toInt()}-funded.png',
        );
      }
      expect(events, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
