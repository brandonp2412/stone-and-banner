import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/main.dart' as app;
import 'package:stone_and_banner/ui/match_activity.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'gameplay_hints_enabled': false,
    }),
  );

  testWidgets('new board scales in once and respects reduced motion', (
    tester,
  ) async {
    final state = MatchEngine.newGame(['You', 'One', 'Two', 'Three'], 4613);
    Widget game({bool reduced = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData.fromView(tester.view)
            .copyWith(disableAnimations: reduced),
        child: MatchView(state: state, visibleSeat: 0, onEvent: (_) {}),
      ),
    );
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final entrance = find.byKey(const ValueKey('board-entrance'));
    double scale() => tester.widget<ScaleTransition>(entrance).scale.value;
    await tester.pumpWidget(game());
    expect(scale(), lessThan(1));
    await tester.pump(const Duration(milliseconds: 180));
    expect(scale(), inExclusiveRange(.12, 1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(scale(), 1);
    await tester.pumpWidget(game());
    expect(scale(), 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(game(reduced: true));
    expect(scale(), 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('bot response to human trade is visible after skipping', (
    tester,
  ) async {
    final initial = MatchEngine.newGame([
      'You',
      'Bot',
      'Other',
    ], 271).copyWith(phase: MatchPhase.actions);
    final players = initial.players.toList();
    players[0] = players[0].copyWith(stores: {Resource.wood: 2});
    final ready = initial.copyWith(players: players);
    final offered = MatchEngine.apply(
      ready,
      const ProposeTrade(1, Resource.wood, 1, Resource.wheat, 1),
    );
    final declined = MatchEngine.apply(
      offered,
      RespondTrade(1, false, offerId: offered.offers.single.id),
    );
    Widget activity(MatchState state, bool skipping) => MaterialApp(
      home: Scaffold(
        body: MatchActivity(
          state: state,
          viewerSeat: 0,
          computerSeats: const {1, 2},
          fastForwardingBots: skipping,
        ),
      ),
    );
    await tester.pumpWidget(activity(offered, true));
    await tester.pumpWidget(activity(declined, false));
    await tester.pump(const Duration(milliseconds: 650));
    expect(find.text('Offer declined'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Offer declined'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('auto-skip does not hide the actual human-to-bot trade', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const app.StoneBannerApp(randomizeTurnOrder: false),
    );
    await tester.pumpAndSettle();
    var state = MatchEngine.newGame(['You', 'One', 'Two', 'Three'], 4613);
    for (var i = 0; i < 8; i++) {
      state = MatchEngine.apply(
        state,
        PlaceVillage(MatchEngine.legalVertices(state).first),
      );
      state = MatchEngine.apply(
        state,
        PlaceRoad(MatchEngine.legalEdges(state).first),
      );
    }
    final (a, b) = MatchEngine.expectedDice(state);
    state = MatchEngine.apply(state, RollDice(a, b));
    expect(state.phase, MatchPhase.actions);
    final players = state.players.toList();
    players[0] = players[0].copyWith(stores: {Resource.wood: 2});
    players[1] = players[1].copyWith(stores: const {});
    state = state.copyWith(players: players);
    final dynamic controller = tester.state(find.byType(app.StoneBannerApp));
    controller.setState(() {
      controller.page = app.Page.board;
      controller.match = state;
      controller.aiSeats = <int>{1, 2, 3};
      controller.autoSkipBots = true;
    });
    await tester.pumpAndSettle();
    controller.ai.delay = const Duration(milliseconds: 200);
    controller.dispatch(
      const ProposeTrade(1, Resource.wood, 1, Resource.wheat, 1),
    );
    await tester.pump();
    expect(
      tester.widget<MatchView>(find.byType(MatchView)).fastForwardingBots,
      isFalse,
    );
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.textContaining('sends an offer'), findsOneWidget);
    expect((controller.match as MatchState).events.last, isA<ProposeTrade>());
    await tester.pump(const Duration(milliseconds: 500));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if ((controller.match as MatchState).events.last is RespondTrade) break;
    }
    expect((controller.match as MatchState).events.last, isA<RespondTrade>());
    expect(find.text('Offer declined'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });
}
