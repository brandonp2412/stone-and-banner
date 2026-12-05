import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;
import 'portrait_visual_audit_test.dart' show portraitSetup;

void main() {
  testWidgets('tray chooses player trade below the actual bank rate', (
    tester,
  ) async {
    await portraitSetup(tester);
    tester.view.physicalSize = const Size(360, 568);
    await tester.runAsync(loadTabletopArt);
    final fresh = tableWithSupplies();
    final rate = MatchEngine.tradeRate(fresh, fresh.active, Resource.wood);
    final players = fresh.players.toList();
    players[fresh.active] = fresh.current.copyWith(
      stores: {
        for (final good in Resource.values) good: 0,
        Resource.wood: rate - 1,
        Resource.brick: MatchEngine.tradeRate(
          fresh,
          fresh.active,
          Resource.brick,
        ),
      },
    );
    final state = fresh.copyWith(players: players);
    final events = <MatchEvent>[];
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          fontFamily: 'NotoSans',
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xffe7bf7b),
            brightness: Brightness.dark,
            surface: const Color(0xff192529),
          ),
        ),
        home: Scaffold(
          body: MatchView(state: state, onEvent: events.add),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final wood = find.byKey(const ValueKey('resource-tile-wood'));
    final close = find.byKey(const ValueKey('trade-close'));
    await tester.tap(wood);
    await tester.pumpAndSettle();
    expect(find.text('Standing offer'), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('resource-preview-wood')))
          .data,
      '${rate - 2}',
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('trade-submit')))
          .onPressed,
      isNotNull,
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/inline_trade_player_fallback.png'),
    );
    await tester.tap(close);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('resource-tile-brick')));
    await tester.pumpAndSettle();
    expect(find.text('Bank exchange'), findsOneWidget);
    await tester.tap(close);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('resource-tile-wool')));
    await tester.pumpAndSettle();
    expect(find.text('Standing offer'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('trade-submit')))
          .onPressed,
      isNull,
    );
    expect(events, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bank to player keeps wheat and sheep and allows click removal', (
    tester,
  ) async {
    await portraitSetup(tester);
    tester.view.physicalSize = const Size(1100, 800);
    await tester.runAsync(loadTabletopArt);
    final fresh = tableWithSupplies();
    final players = fresh.players.toList();
    final rate = MatchEngine.tradeRate(fresh, fresh.active, Resource.wheat);
    players[fresh.active] = fresh.current.copyWith(
      stores: {
        for (final good in Resource.values) good: 0,
        Resource.wood: 1,
        Resource.brick: 1,
        Resource.wheat: rate,
      },
    );
    final state = fresh.copyWith(players: players);
    final events = <MatchEvent>[];
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          fontFamily: 'NotoSans',
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xffe7bf7b),
            brightness: Brightness.dark,
            surface: const Color(0xff192529),
          ),
        ),
        home: Scaffold(
          body: MatchView(state: state, onEvent: events.add),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder tile(String resource) =>
        find.byKey(ValueKey('resource-tile-$resource'));
    Finder get(String resource) => find.byKey(ValueKey('trade-get-$resource'));
    String count(String resource) => tester
        .widget<Text>(find.byKey(ValueKey('resource-preview-$resource')))
        .data!;
    Future<void> tap(Finder target) async {
      expect(target.hitTestable(), findsOneWidget);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(tile('wheat'));
    await tap(get('wool'));
    expect(count('wheat'), '0');
    await tap(find.byKey(const ValueKey('trade-kind-player')));
    expect(find.text('Standing offer'), findsOneWidget);
    expect(count('wheat'), '${rate - 1}');
    expect(count('wood'), '1');
    expect(count('wool'), '1');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/inline_trade_switch.png'),
    );
    await tap(find.byKey(const ValueKey('trade-remove-give-wheat')));
    expect(count('wheat'), '$rate');
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('trade-submit')))
          .onPressed,
      isNull,
    );
    await tap(tile('wood'));
    expect(count('wood'), '0');
    await tap(
      tile('wood'),
    ); // Fully selected goods can be removed by tapping again.
    expect(count('wood'), '1');
    await tap(tile('wheat'));
    await tap(get('wool'));
    expect(count('wool'), '2');
    await tap(find.byKey(const ValueKey('trade-remove-get-wool')));
    expect(count('wool'), '1');
    await tap(find.byKey(const ValueKey('trade-kind-bank')));
    expect(count('wheat'), '0');
    expect(count('wool'), '1');
    expect(count('wood'), '1');
    expect(events, isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final size in [
    const Size(360, 568),
    const Size(640, 320),
    const Size(1100, 800),
  ]) {
    testWidgets('inline trade previews and stays interactive at $size', (
      tester,
    ) async {
      await portraitSetup(tester);
      tester.view.physicalSize = size;
      await tester.runAsync(loadTabletopArt);
      final fresh = tableWithSupplies();
      final players = fresh.players.toList();
      players[fresh.active] = fresh.current.copyWith(
        stores: {
          for (final good in Resource.values) good: 0,
          Resource.wood: 12,
          Resource.wheat: 3,
          Resource.brick: 3,
          Resource.wool: 2,
        },
      );
      final state = fresh.copyWith(players: players);
      final rate = MatchEngine.tradeRate(state, state.active, Resource.wood);
      final events = <MatchEvent>[];
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xffe7bf7b),
              brightness: Brightness.dark,
              surface: const Color(0xff192529),
            ),
            fontFamily: 'NotoSans',
          ),
          home: Scaffold(
            body: MatchView(state: state, onEvent: events.add),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final wood = find.byKey(const ValueKey('resource-tile-wood'));
      final wheat = find.byKey(const ValueKey('trade-get-wheat'));
      final sheep = find.byKey(const ValueKey('trade-get-wool'));
      final submit = find.byKey(const ValueKey('trade-submit'));
      String count(String good) => tester
          .widget<Text>(find.byKey(ValueKey('resource-preview-$good')))
          .data!;
      final before = tester.getRect(wood);
      await tester.tap(wood);
      await tester.pump();
      final panel = find.byKey(const ValueKey('inline-trade-panel'));
      final initialTop = tester.getTopLeft(panel).dy;
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(panel).dy, lessThan(initialTop));
      expect(tester.getRect(wood), before);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(tester.getRect(wood), before);
      expect(wood.hitTestable(), findsOneWidget);
      expect(count('wood'), '${12 - rate}');
      await tester.tap(wheat);
      await tester.pumpAndSettle();
      await tester.tap(wood);
      await tester.pumpAndSettle();
      expect(count('wood'), '${12 - rate * 2}');
      expect(
        count('wheat'),
        '${3 + 2 * MatchEngine.bankTradeReceipt(state, Resource.wheat)}',
      );
      await tester.tap(sheep);
      await tester.pumpAndSettle();
      expect(count('wheat'), '3');
      expect(
        count('wool'),
        '${2 + 2 * MatchEngine.bankTradeReceipt(state, Resource.wool)}',
      );
      await tester.tap(find.byKey(const ValueKey('trade-undo')));
      await tester.pumpAndSettle();
      expect(
        count('wheat'),
        '${3 + 2 * MatchEngine.bankTradeReceipt(state, Resource.wheat)}',
      );
      expect(events, isEmpty);
      expect(
        tester.getRect(find.byKey(const ValueKey('inline-trade-panel'))).bottom,
        lessThanOrEqualTo(before.top),
      );
      expect(
        before.top -
            tester
                .getRect(find.byKey(const ValueKey('inline-trade-panel')))
                .bottom,
        inInclusiveRange(0, 16),
      );
      // Repeated main-tile taps must stop at the maximum, never subtract.
      final maxBundles = 12 ~/ rate;
      for (var i = 2; i < maxBundles; i++) {
        await tester.tap(wood);
        await tester.pumpAndSettle();
      }
      final minimumWood = count('wood');
      await tester.tap(wood, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(count('wood'), minimumWood);
      for (var i = 2; i < maxBundles; i++) {
        await tester.tap(find.byKey(const ValueKey('trade-remove-give-wood')));
        await tester.pumpAndSettle();
      }
      expect(submit.hitTestable(), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/inline_trade_${size.width.toInt()}.png'),
      );
      await tester.tap(find.byKey(const ValueKey('trade-close')));
      await tester.pumpAndSettle();
      expect(count('wood'), '12');
      expect(count('wheat'), '3');
      expect(events, isEmpty);
      await tester.tap(wood);
      await tester.pumpAndSettle();
      await tester.tap(wheat);
      await tester.pumpAndSettle();
      await tester.tap(wood);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      final trade = events.whereType<BankExchange>().single;
      expect(trade.times, 2);
      expect(state.current.stores[Resource.wood], 12);
      expect(tester.takeException(), isNull);
    });
  }
}
