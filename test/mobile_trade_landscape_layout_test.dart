import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/ui/match_screen.dart';
import 'package:stone_and_banner/engine/match.dart';

import 'portrait_visual_audit_test.dart' show portraitSetup, renderMatch;

import 'landscape_tabletop_test.dart' show tableWithSupplies;
import 'resource_label_finder.dart';

void main() {
  for (final width in [640.0, 768.0, 844.0]) {
    testWidgets('all four landscape cards fit at $width without scrolling', (
      tester,
    ) async {
      await portraitSetup(tester);
      tester.view.physicalSize = Size(width, 360);
      await tester.runAsync(loadTabletopArt);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(brightness: Brightness.dark, fontFamily: 'NotoSans'),
          home: Scaffold(
            body: MatchView(
              state: MatchEngine.newGame([
                'bdog',
                'manai',
                'Mira',
                'Oswin',
              ], 804),
              onEvent: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final cards = [
        for (var i = 0; i < 4; i++)
          tester.getRect(find.byKey(ValueKey('player-tile-$i'))),
      ];
      expect(find.byKey(const ValueKey('player-bar-scroll')), findsNothing);
      final reaction = tester.getRect(
        find.byKey(const ValueKey('match-react')),
      );
      expect(cards.last.right, lessThanOrEqualTo(reaction.left + 1));
      for (final card in cards) {
        expect(card.top, cards.first.top);
        expect(card.width, closeTo(cards.first.width, .01));
      }
      expect(tester.takeException(), isNull);
      if (width == 768) {
        final reactionImage = find.descendant(
          of: find.byKey(const ValueKey('match-react')),
          matching: find.byType(Image),
        );
        await tester.runAsync(
          () => precacheImage(
            tester.widget<Image>(reactionImage).image,
            tester.element(reactionImage),
          ),
        );
        await tester.pump();
      }
    });
  }

  testWidgets('six landscape players can scroll when space is insufficient', (
    tester,
  ) async {
    await portraitSetup(tester);
    tester.view.physicalSize = const Size(640, 320);
    await renderMatch(
      tester,
      state: MatchEngine.newGame(['A', 'B', 'C', 'D', 'E', 'F'], 804),
    );
    final scroll = find.byKey(const ValueKey('player-bar-scroll'));
    expect(scroll, findsOneWidget);
    final last = find.byKey(const ValueKey('player-tile-5'));
    final before = tester.getRect(last);
    await tester.drag(scroll, const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(tester.getRect(last).left, lessThan(before.left));
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile landscape Trade tray and composer stay usable', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: MatchView(state: tableWithSupplies(), onEvent: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('match-tab-trade')));
    await tester.pumpAndSettle();

    final tile = find.byKey(const ValueKey('resource-tile-wood'));
    expect(tile, findsOneWidget);
    expect(tester.getBottomLeft(tile).dy, lessThanOrEqualTo(390));
    expect(find.byKey(const ValueKey('create-player-offer')), findsOneWidget);
    tester
        .widget<FilledButton>(find.byKey(const ValueKey('create-player-offer')))
        .onPressed!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey('mobile-minimize-trade')), findsNothing);
    expect(resourceLabel('Offer ', contains: true), findsOneWidget);
    expect(
      tester.getBottomLeft(find.byKey(const ValueKey('trade-submit'))).dy,
      lessThan(390),
    );
    await tester.tap(find.byKey(const ValueKey('trade-kind-bank')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey('bank-bundle-count')), findsOneWidget);
    expect(resourceLabel('Exchange', contains: true), findsOneWidget);
    expect(
      tester.getBottomLeft(find.byKey(const ValueKey('trade-submit'))).dy,
      lessThan(390),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('landscape raid HUD shows raid progress and defence ratios', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = tableWithSupplies();
    await tester.pumpWidget(
      MaterialApp(
        home: MatchView(state: state, onEvent: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    final hud = find.byKey(const ValueKey('mobile-raid-defense-hud'));
    expect(hud, findsOneWidget);
    expect(find.text('Raid Defense'), findsNothing);
    expect(tester.getSize(hud).height, lessThan(100));
    expect(tester.getSize(hud).width, lessThanOrEqualTo(145));
    expect(
      find.text(
        'Raid ${state.reaverPressure.clamp(0, state.raidInterval)} / ${state.raidInterval} rounds',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Defence '), findsOneWidget);
    expect(find.textContaining('ROUND'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
