import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;
import 'new_gameplay_widget_test.dart' show capture;

MatchState offerFrom(int seat, {int? id}) {
  final original = tableWithSupplies();
  final players = original.players.toList();
  players[0] = players[0].copyWith(
    stores: {...players[0].stores, Resource.wool: 3},
  );
  players[seat] = players[seat].copyWith(
    stores: {...players[seat].stores, Resource.wood: 3},
  );
  final prepared = original.copyWith(
    phase: MatchPhase.actions,
    active: seat,
    players: players,
  );
  if (id != null) {
    return prepared.copyWith(
      offers: [TradeProposal(id, seat, 0, Resource.wood, 1, Resource.wool, 1)],
    );
  }
  return MatchEngine.apply(
    prepared,
    const ProposeTrade(0, Resource.wood, 1, Resource.wool, 1),
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final loader = FontLoader('NotoSans')
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    await loader.load();
  });

  testWidgets('dismissed offer remains in Trade and new offer pops once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var state = offerFrom(1);
    late StateSetter refresh;
    final actions = <MatchEvent>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) {
              refresh = update;
              return MatchView(
                state: state,
                online: true,
                viewingSeat: 0,
                observing: true,
                tradeReplyAllowed: true,
                onEvent: actions.add,
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('incoming-trade-dialog')), findsOneWidget);
    expect(find.text('Trade offer'), findsOneWidget);
    final offerId = state.offers.single.id;
    expect(find.byKey(ValueKey('decline-offer-$offerId')), findsOneWidget);
    expect(find.byKey(const ValueKey('create-player-offer')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('dismiss-incoming-trade')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('incoming-trade-dialog')), findsNothing);
    expect(find.byKey(const ValueKey('restore-bot-trade')), findsNothing);
    expect(actions, isEmpty, reason: 'Dismiss does not decline the offer');
    refresh(() => state = state.copyWith(round: state.round + 1));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('incoming-trade-dialog')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('match-tab-trade')));
    await tester.pumpAndSettle();
    final decline = find.byKey(ValueKey('decline-offer-$offerId'));
    expect(decline, findsOneWidget);
    expect(tester.widget<OutlinedButton>(decline).onPressed, isNotNull);
    final newId = offerId + 30;
    refresh(() => state = offerFrom(2, id: newId));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('incoming-trade-dialog')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('incoming-trade-dialog')),
        matching: find.byKey(ValueKey('decline-offer-$newId')),
      ),
      findsOneWidget,
    );
    expect(find.byKey(ValueKey('decline-offer-$offerId')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('dismiss-incoming-trade')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('incoming-trade-dialog')), findsNothing);
    expect(find.byKey(ValueKey('decline-offer-$newId')), findsOneWidget);
    expect(actions, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('standing offer opens after the recipient’s dice animation', (
    tester,
  ) async {
    final state = offerFrom(1).copyWith(active: 0);
    final actions = <MatchEvent>[];
    Widget view(MatchState match) => MaterialApp(
      home: Scaffold(
        body: MatchView(
          state: match,
          online: true,
          viewingSeat: 0,
          observing: false,
          onEvent: actions.add,
        ),
      ),
    );
    final dialog = find.byKey(const ValueKey('incoming-trade-dialog'));
    await tester.pumpWidget(view(state.copyWith(phase: MatchPhase.roll)));
    await tester.pumpWidget(
      view(
        state.copyWith(
          dice: 5,
          events: [...state.events, const RollDice(2, 3)],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(dialog, findsNothing);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    final decline = find.byKey(
      ValueKey('decline-offer-${state.offers.single.id}'),
    );
    expect(tester.widget<OutlinedButton>(decline).onPressed, isNotNull);
    await tester.tap(decline);
    expect(actions.single, isA<RespondTrade>());
  });

  testWidgets('barrier dismissal is silent, pending offer remains actionable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = offerFrom(1);
    final actions = <MatchEvent>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MatchView(
            state: state,
            online: true,
            viewingSeat: 0,
            observing: true,
            tradeReplyAllowed: true,
            onEvent: actions.add,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('incoming-trade-dialog')), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('incoming-trade-dialog')), findsNothing);
    expect(find.byKey(const ValueKey('restore-bot-trade')), findsNothing);
    expect(actions, isEmpty);
    await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('match-tab-trade')));
    await tester.pumpAndSettle();
    final decline = find.byKey(
      ValueKey('decline-offer-${state.offers.single.id}'),
    );
    expect(decline, findsOneWidget);
    await tester.ensureVisible(decline);
    await tester.pumpAndSettle();
    expect(decline.hitTestable(), findsOneWidget);
    await tester.tap(decline);
    expect(actions.single, isA<RespondTrade>());
  });

  testWidgets('incoming offer closes when a tactical phase blocks trading', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var state = offerFrom(1);
    final actions = <MatchEvent>[];
    Widget view() => MaterialApp(
      theme: ThemeData(brightness: Brightness.dark, fontFamily: 'NotoSans'),
      builder: (_, child) =>
          RepaintBoundary(key: const ValueKey('capture'), child: child!),
      home: MatchView(
        state: state,
        online: true,
        visibleSeat: 0,
        observing: true,
        tradeReplyAllowed: state.phase == MatchPhase.actions,
        onEvent: actions.add,
      ),
    );
    await tester.pumpWidget(view());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('incoming-trade-dialog')), findsOneWidget);
    if (const bool.fromEnvironment('STONE_VISUAL_CAPTURE')) {
      await tester.runAsync(
        () => capture(
          tester,
          '/tmp/stone-bughunt-1909/trade-before-phase-change.png',
        ),
      );
    }
    state = state.copyWith(phase: MatchPhase.bandit);
    await tester.pumpWidget(view());
    await tester.pumpAndSettle();
    expect(state.offers, isNotEmpty);
    expect(find.byKey(const ValueKey('incoming-trade-dialog')), findsNothing);
    expect(actions, isEmpty);
    if (const bool.fromEnvironment('STONE_VISUAL_CAPTURE')) {
      await tester.runAsync(
        () => capture(
          tester,
          '/tmp/stone-bughunt-1909/trade-after-phase-change.png',
        ),
      );
    }
    await tester.pumpWidget(const SizedBox());
  });
}
