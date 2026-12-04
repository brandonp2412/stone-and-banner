import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stone_and_banner/ui/resource_icon.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/ui/trade_market.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'package:stone_and_banner/engine/match.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;
import 'portrait_visual_audit_test.dart' show portraitSetup;

void main() {
  for (final size in [
    const Size(393, 640),
    const Size(640, 320),
    const Size(393, 852),
  ]) {
    testWidgets('mobile tabs have no turn timer at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await loadResourceIcons();
        await loadTabletopArt();
        await (FontLoader('NotoSans')
              ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
              ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf')))
            .load();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            fontFamily: 'NotoSans',
          ),
          home: Scaffold(
            body: MatchView(state: tableWithSupplies(), onEvent: (_) {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
      await tester.pumpAndSettle();
      final hub = find.byKey(const ValueKey('mobile-action-hub'));
      for (final (tab, content) in [
        ('build', find.byKey(const ValueKey('build-road'))),
        ('trade', find.byType(TradeMarket)),
        ('realm', find.byKey(const ValueKey('realm-developments'))),
      ]) {
        await tester.tap(find.byKey(ValueKey('match-tab-$tab')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('mobile-turn-timer')), findsNothing);
        expect(
          tester.getTopLeft(content).dy - tester.getTopLeft(hub).dy,
          closeTo(size.height <= 740 ? 0 : 4, 1),
          reason: '$tab must not reserve a timer row',
        );
        if (size == const Size(393, 640)) {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('goldens/short_mobile_$tab.png'),
          );
        }
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('finished mobile tabs start immediately below navigation', (
    tester,
  ) async {
    await portraitSetup(tester);
    await tester.runAsync(loadTabletopArt);
    final initial = tableWithSupplies();
    final players = initial.players.toList();
    players[0] = players[0].copyWith(
      guardianHonour: initial.balance.renownTarget,
    );
    final finished = initial.copyWith(
      players: players,
      phase: MatchPhase.finished,
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          fontFamily: 'NotoSans',
        ),
        home: Scaffold(
          body: MatchView(state: finished, visibleSeat: 0, onEvent: (_) {}),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.tap(find.byKey(const ValueKey('match-finale-review')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
    await tester.pumpAndSettle();
    final hub = find.byKey(const ValueKey('mobile-action-hub'));
    for (final (tab, content) in [
      ('build', find.byKey(const ValueKey('build-road'))),
      ('trade', find.byType(TradeMarket)),
      ('realm', find.byKey(const ValueKey('realm-developments'))),
    ]) {
      await tester.tap(find.byKey(ValueKey('match-tab-$tab')));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(content).dy - tester.getTopLeft(hub).dy,
        closeTo(4, 1),
        reason: '$tab must not reserve a hidden timer row',
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/portrait_review_$tab.png'),
      );
    }
    expect(tester.takeException(), isNull);
  });
}
