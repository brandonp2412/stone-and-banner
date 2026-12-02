import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/balance.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/network/room_protocol.dart';

import 'package:stone_and_banner/ui/rules_page.dart';

import 'advanced_test.dart' show draft;
import 'new_gameplay_widget_test.dart' show capture;

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final loader = FontLoader('NotoSans')
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    await loader.load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  test('new matches protect eight goods; old saves keep seven', () {
    final state = draft(55);
    final players = state.players.toList();
    players[1] = players[1].copyWith(stores: {Resource.wood: 8});
    final eight = state.copyWith(players: players);
    expect(MatchEngine.handCapacity(eight, 1), 8);
    expect(MatchEngine.discardCountOnSeven(eight, 1), 0);
    players[1] = players[1].copyWith(stores: {Resource.wood: 9});
    expect(
      MatchEngine.discardCountOnSeven(state.copyWith(players: players), 1),
      4,
    );
    players[1] = players[1].copyWith(stores: {Resource.wood: 10});
    expect(
      MatchEngine.discardCountOnSeven(state.copyWith(players: players), 1),
      5,
    );
    final legacy = MatchBalance.fromJson(
      MatchBalance.previousBaseline.toJson(),
    );
    expect(legacy.baseHandCapacity, 7);
    expect(legacy.renownTarget, 15);
    expect(state.balance.renownTarget, 17);
    expect(legacy.discardConsecutiveSevenProtection, isFalse);
    expect(MatchBalance.fromJson(state.balance.toJson()).baseHandCapacity, 8);
  });

  test('a discard protects against exactly the next seven, including automatic discard', () {
    var state = draft(55, 4);
    MatchState seven(MatchState s, {bool choose = true}) {
      var next = s.copyWith(phase: MatchPhase.roll, clearTactical: true);
      while (true) {
        final (a, b) = MatchEngine.expectedDice(next);
        if (a + b == 7) {
          return MatchEngine.apply(
            next,
            RollDice(a, b, chooseDiscards: choose),
          );
        }
        next = next.copyWith(rollCount: next.rollCount + 1);
      }
    }

    MatchState stocked(MatchState s) {
      final players = s.players.toList();
      for (var i = 0; i < players.length; i++) {
        players[i] = players[i].copyWith(
          stores: {Resource.wood: i < 2 ? 10 : 0},
        );
      }
      return s.copyWith(players: players);
    }

    state = seven(stocked(state));
    expect(state.pendingDiscards, {0: 5, 1: 5});
    expect(state.lastSevenDiscarders, {0, 1});
    state = MatchEngine.apply(state, DiscardResources(0, {Resource.wood: 5}));
    state = MatchEngine.apply(state, DiscardResources(1, {Resource.wood: 5}));
    final projected = RoomProtocol.readView(RoomProtocol.view(state, 0));
    expect(projected.lastSevenDiscarders, {0, 1});
    state = seven(stocked(state));
    expect(state.pendingDiscards, isEmpty);
    expect(state.lastSevenDiscarders, isEmpty);
    state = seven(stocked(state), choose: false);
    expect(MatchEngine.resourceHandSize(state, 0), 5);
    expect(state.lastSevenDiscarders, {0, 1});
    state = seven(stocked(state), choose: false);
    expect(MatchEngine.resourceHandSize(state, 0), 10);
    expect(state.lastSevenDiscarders, isEmpty);
  });

  testWidgets('rulebook shows new robbery and hand protection', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark, fontFamily: 'NotoSans'),
        home: RepaintBoundary(
          key: const ValueKey('capture'),
          child: Scaffold(body: RulesPage(onBack: () {})),
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('rules-search')),
      'rolling seven bandit',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('is 8 in new matches'), findsOneWidget);
    expect(find.textContaining('very next seven'), findsOneWidget);
    if (const bool.fromEnvironment('STONE_VISUAL_CAPTURE')) {
      await tester.runAsync(
        () => capture(tester, '/tmp/stone-robbery-rules.png'),
      );
    }
  });
}
