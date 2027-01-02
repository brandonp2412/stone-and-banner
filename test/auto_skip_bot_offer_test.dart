import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/ai.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/main.dart';
import 'package:stone_and_banner/ui/resource_icon.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

/// A bot's turn in the action phase, before it makes any offer.
MatchState botTurn() {
  final original = tableWithSupplies();
  final players = original.players.toList();
  players[1] = players[1].copyWith(
    stores: {Resource.wheat: 4, Resource.ore: 3, Resource.wood: 2},
  );
  return original.copyWith(
    phase: MatchPhase.actions,
    active: 1,
    players: players,
    offers: const [],
  );
}

/// The first offer the bot may make to the person while bot turns are
/// skipped, or an idle move once it has made one.
MatchEvent? offerOnce(MatchState s) {
  final offered = s.events.any((e) => e is ProposeTrade);
  if (!offered && s.phase == MatchPhase.actions && s.active == 1) {
    final view = AiActionAdapter.observe(
      s,
      s.active,
      trades: false,
      partners: {0},
    );
    int count(Map<Resource, int> goods) =>
        goods.values.fold(0, (a, b) => a + b);
    // Offers made while skipping always give more than they ask.
    final offer = view.legalActions
        .whereType<ProposeTrade>()
        .where((o) => count(o.gives) > count(o.wants))
        .firstOrNull;
    if (offer != null) return offer;
  }
  return MatchEngine.idleEvent(s);
}

Future<dynamic> startSkipping(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.runAsync(loadResourceIcons);
  await tester.runAsync(loadTabletopArt);
  SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
  await tester.pumpWidget(
    StoneBannerApp(randomizeTurnOrder: false, aiDecisionForTest: offerOnce),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('home-new-match')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('setup-bots')));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const ValueKey('setup-start')));
  await tester.tap(find.byKey(const ValueKey('setup-start')));
  await tester.pumpAndSettle();
  final dynamic app = tester.state(find.byType(StoneBannerApp));
  app.ai.pause();
  app.setState(() {
    final table = botTurn();
    app.match = table;
    app.aiSeats = <int>{
      for (var seat = 1; seat < table.players.length; seat++) seat,
    };
    app.autoSkipBots = const bool.fromEnvironment('SKIP', defaultValue: true);
  });
  await tester.pump();
  app.didChangeAppLifecycleState(AppLifecycleState.resumed);
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if ((app.match as MatchState).offers.isNotEmpty) break;
  }
  // Let the board settle, as a person would see it.
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return app;
}

void main() {
  testWidgets("skipping bot turns stops to show a bot's offer to you", (
    tester,
  ) async {
    final app = await startSkipping(tester);
    final offer = (app.match as MatchState).offers.single;
    expect(offer.target, 0);
    expect(offer.gives.values.fold(0, (a, b) => a + b), greaterThan(1));
    expect(find.byKey(const ValueKey('incoming-trade-dialog')), findsOneWidget);
    // The bot waits for the answer instead of skipping on.
    final count = (app.match as MatchState).events.length;
    await tester.pump(const Duration(seconds: 5));
    expect((app.match as MatchState).events.length, count);
    await tester.tap(find.byKey(ValueKey('accept-offer-${offer.id}')));
    await tester.pump();
    final after = app.match as MatchState;
    expect(after.events.whereType<RespondTrade>().single.accept, isTrue);
    expect(after.offers, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
