import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/main.dart';
import 'package:stone_and_banner/engine/card_destruction.dart';
import 'package:stone_and_banner/engine/cards.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/network/room_protocol.dart';
import 'package:stone_and_banner/network/p2p_room.dart';
import 'package:stone_and_banner/ui/match_screen.dart';
import 'package:stone_and_banner/ui/resource_icon.dart';

import 'portrait_visual_audit_test.dart' show portraitSetup;
import 'strategy_cards_test.dart' as fixtures;

(MatchState, PlayStrategyCard) attack(
  CardPower power,
  Structure structure, {
  int attacker = 0,
  int victim = 1,
}) {
  var s = fixtures
      .prepared(cardDeckVersion: 4)
      .copyWith(round: 20, guards: {}, active: attacker);
  final v = s.topology.vertices.firstWhere(
    (v) =>
        !s.sites.containsKey(v.id) &&
        !s.topology.neighbours(v.id).any(s.sites.containsKey),
  );
  final road = s.topology.edges
      .firstWhere((e) => !s.roads.containsKey(e.id) && e.id != v.edges.first)
      .id;
  s = s.copyWith(
    sites: {...s.sites, v.id: Site(victim, structure)},
    roads: {...s.roads, v.edges.first: attacker, road: victim},
  );
  s = fixtures.holding(
    s,
    StrategyCards.offensiveDefinitions.firstWhere((c) => c.power == power),
  );
  final target = power == CardPower.sabotageRoad ? road : v.id;
  return (
    s,
    MatchEngine.legalCardPlays(
      s,
      0,
    ).firstWhere((e) => e.target == victim && e.vertex == target),
  );
}

void main() {
  for (final (power, structure) in [
    (CardPower.sabotageRoad, Structure.village),
    (CardPower.razeVillage, Structure.village),
    (CardPower.siege, Structure.town),
    (CardPower.siege, Structure.capital),
    (CardPower.annex, Structure.town),
  ]) {
    test(
      'detects ${power.name} ${structure.name} including public wire view',
      () {
        final (before, play) = attack(power, structure);
        final after = MatchEngine.apply(before, play);
        final loss = CardDestruction.between(before, after)!;
        expect(loss.target, play.vertex);
        expect(loss.owner, 1);
        expect(
          loss.site?.structure,
          power == CardPower.sabotageRoad ? null : structure,
        );
        expect(loss.annexed, power == CardPower.annex);
        expect(loss.attacker, 0);
        expect(loss.standsIn(after), isTrue);
        expect(loss.standsIn(before), isFalse);
        expect(CardDestruction.between(after, after), isNull);
        final remoteBefore = RoomProtocol.readView(
          RoomProtocol.view(before, 1),
        );
        final remoteAfter = RoomProtocol.readView(RoomProtocol.view(after, 1));
        expect(
          CardDestruction.between(remoteBefore, remoteAfter)?.target,
          play.vertex,
        );
      },
    );
  }
  test('countered attacks do not animate; passed attacks do', () {
    final (s, play) = attack(CardPower.sabotageRoad, Structure.village);
    final counter = StrategyCards.deckForVersion(
      StrategyDeck.governance,
      4,
    ).firstWhere((c) => c.id == 'defection');
    final before = fixtures
        .holding(s.copyWith(active: 1), counter)
        .copyWith(active: s.active);
    final pending = MatchEngine.apply(before, play);
    expect(CardDestruction.between(before, pending), isNull);
    final blocked = MatchEngine.apply(
      pending,
      RespondTactical(
        pending.tactical!.id,
        1,
        TacticalChoice.counter,
        cardIndex: 0,
      ),
    );
    expect(CardDestruction.between(pending, blocked), isNull);
    final passed = MatchEngine.apply(
      pending,
      RespondTactical(pending.tactical!.id, 1, TacticalChoice.pass),
    );
    expect(CardDestruction.between(pending, passed)?.target, play.vertex);
  });
  for (final auto in [true, false]) {
    test(
      'host ${auto ? 'auto' : 'manual'} skip publishes loss, pauses, then resumes',
      () async {
        final (before, play) = attack(
          CardPower.siege,
          Structure.capital,
          attacker: 1,
          victim: 0,
        );
        final room = P2pRoom(
          botMoveDelay: const Duration(seconds: 10),
          botDecisionForTest: (s) =>
              s.current.cards.isNotEmpty ? play : MatchEngine.idleEvent(s),
        );
        addTearDown(room.dispose);
        room.host('Host', 3, 4613);
        room.setBotCount(2);
        room.start();
        room.replaceHostStateForTest((_) => before);
        if (auto) {
          room.setAutoSkipBots(true);
        } else {
          room.fastForwardBots();
        }
        for (var i = 0; i < 100 && !room.presentingDestruction; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(room.presentingDestruction, isTrue);
        expect(room.game!.sites[play.vertex], isNull);
        final committed = room.authoritativeStateForTest!.events.length;
        await Future<void>.delayed(const Duration(milliseconds: 350));
        expect(room.authoritativeStateForTest!.events.length, committed);
        expect(room.skippingBots, isTrue);
        for (
          var i = 0;
          i < 500 && room.authoritativeStateForTest!.events.length == committed;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(room.presentingDestruction, isFalse);
        expect(
          room.authoritativeStateForTest!.events.length,
          greaterThan(committed),
        );
      },
    );
  }
  testWidgets('capital collapse stays visible during bot fast-forward', (
    tester,
  ) async {
    await portraitSetup(tester);
    tester.view.physicalSize = const Size(1280, 800);
    await tester.runAsync(loadTabletopArt);
    final (before, play) = attack(CardPower.siege, Structure.capital);
    final after = MatchEngine.apply(before, play);
    Widget frame(MatchState s) => MaterialApp(
      theme: ThemeData(brightness: Brightness.dark, fontFamily: 'NotoSans'),
      home: Scaffold(
        body: RepaintBoundary(
          key: const ValueKey('destruction-frame'),
          child: MatchView(
            state: s,
            visibleSeat: 1,
            onEvent: (_) {},
            computerSeats: const {0, 2},
            fastForwardingBots: true,
            autoSkipBots: true,
            observing: true,
          ),
        ),
      ),
    );
    await tester.pumpWidget(frame(before));
    await tester.pumpAndSettle();
    await tester.pumpWidget(frame(after));
    await tester.pump(const Duration(milliseconds: 420));
    expect(
      find.byKey(const ValueKey('card-destruction-effect')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('own-loss-banner')), findsOneWidget);
    expect(find.text('Your capital was destroyed'), findsOneWidget);
    expect(find.byKey(const ValueKey('loss-marks')), findsNothing);
    await tester.pump(CardDestruction.personalDuration);
    expect(find.byKey(const ValueKey('card-destruction-effect')), findsNothing);
    expect(find.byKey(const ValueKey('own-loss-banner')), findsNothing);
    // The mark outlives the bots' turns and goes once the loser ends theirs.
    expect(find.byKey(const ValueKey('loss-marks')), findsOneWidget);
    final mine = after.copyWith(active: 1, turnSerial: after.turnSerial + 1);
    await tester.pumpWidget(frame(mine));
    await tester.pump();
    expect(find.byKey(const ValueKey('loss-marks')), findsOneWidget);
    await tester.pumpWidget(
      frame(mine.copyWith(active: 2, turnSerial: mine.turnSerial + 1)),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('loss-marks')), findsNothing);
    await tester.pumpAndSettle();
  });
  for (final (viewer, reduced) in [(0, false), (1, true)]) {
    testWidgets('capture seen by seat $viewer, reduced motion $reduced', (
      tester,
    ) async {
      await portraitSetup(tester);
      await tester.runAsync(loadTabletopArt);
      final (before, play) = attack(CardPower.annex, Structure.town);
      Widget frame(MatchState s) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(393, 852),
            disableAnimations: reduced,
          ),
          child: Scaffold(
            body: MatchView(state: s, visibleSeat: viewer, onEvent: (_) {}),
          ),
        ),
      );
      await tester.pumpWidget(frame(before));
      await tester.pumpAndSettle();
      await tester.pumpWidget(frame(MatchEngine.apply(before, play)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(
        find.byKey(const ValueKey('card-destruction-effect')),
        reduced ? findsNothing : findsOneWidget,
      );
      expect(
        find.text('Your town was captured'),
        viewer == 1 ? findsOneWidget : findsNothing,
      );
      await tester.pump(CardDestruction.personalDuration);
      expect(find.byKey(const ValueKey('own-loss-banner')), findsNothing);
      expect(
        find.byKey(const ValueKey('loss-marks')),
        viewer == 1 ? findsOneWidget : findsNothing,
      );
      await tester.pumpAndSettle();
    });
  }
  for (final auto in [true, false]) {
    testWidgets(
      'offline ${auto ? 'auto' : 'manual'} skip publishes loss and resumes',
      (tester) async {
        // These behavioral tests do not need golden fonts. Registering them
        // again sends asynchronous system-font notifications that can outlive
        // the widget tree on CI.
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.runAsync(loadResourceIcons);
        await tester.runAsync(loadTabletopArt);
        SharedPreferences.setMockInitialValues({
          'gameplay_hints_enabled': false,
        });
        final (before, play) = attack(
          CardPower.siege,
          Structure.capital,
          attacker: 1,
          victim: 0,
        );
        await tester.pumpWidget(
          StoneBannerApp(
            randomizeTurnOrder: false,
            aiDecisionForTest: (s) =>
                s.current.cards.isNotEmpty ? play : MatchEngine.idleEvent(s),
          ),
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
          app.match = before;
          app.aiSeats = <int>{1, 2};
          app.autoSkipBots = auto;
        });
        await tester.pump();
        if (auto) {
          app.didChangeAppLifecycleState(AppLifecycleState.resumed);
        } else {
          await tester.tap(find.byKey(const ValueKey('fast-forward-bots')));
        }
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (find
              .byKey(const ValueKey('card-destruction-effect'))
              .evaluate()
              .isNotEmpty) {
            break;
          }
        }
        expect(
          find.byKey(const ValueKey('card-destruction-effect')),
          findsOneWidget,
        );
        expect((app.match as MatchState).sites[play.vertex], isNull);
        final count = (app.match as MatchState).events.length;
        await tester.pump(const Duration(milliseconds: 500));
        expect((app.match as MatchState).events.length, count);
        await tester.pump(CardDestruction.duration);
        // The human's own loss holds the computers for longer.
        expect((app.match as MatchState).events.length, count);
        await tester.pump(CardDestruction.personalDuration);
        for (
          var i = 0;
          i < 20 && (app.match as MatchState).events.length == count;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect((app.match as MatchState).events.length, greaterThan(count));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }
  testWidgets('presentation barrier cannot resume early, then releases', (
    tester,
  ) async {
    final pause = DestructionPause();
    addTearDown(pause.cancel);
    var resumes = 0;
    pause.start(() => resumes++);
    await tester.pump(CardDestruction.duration);
    expect(pause.active, isTrue);
    expect(resumes, 0);
    await tester.pump(const Duration(milliseconds: 150));
    expect(pause.active, isFalse);
    expect(resumes, 1);
  });
}
