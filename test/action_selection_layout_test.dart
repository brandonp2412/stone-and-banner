import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/advanced.dart';
import 'package:stone_and_banner/engine/cards.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'board_target_helpers.dart';
import 'landscape_tabletop_test.dart' show tableWithSupplies;
import 'new_gameplay_widget_test.dart' show capture;
import 'portrait_visual_audit_test.dart' show portraitSetup;

void main() {
  final base = MatchEngine.newGame([
    'Ada',
    'Benjamin the Builder',
    'Cora',
  ], 76).copyWith(phase: MatchPhase.actions);
  final edge = base.topology.edges.first;
  final state = base.copyWith(
    roads: {edge.id: 0},
    guards: {edge.a: const GuardPiece(0, GuardRank.warden, true, -1)},
  );
  final move = find.byKey(const ValueKey('build-guardMove'));
  final cancel = find.byKey(const ValueKey('cancel-action-selection'));
  final events = <MatchEvent>[];

  Future<void> render(
    WidgetTester tester,
    Size size, {
    bool input = false,
    MatchState? fixture,
  }) async {
    await portraitSetup(tester);
    tester.view.physicalSize = size;
    await tester.runAsync(loadTabletopArt);
    events.clear();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark, fontFamily: 'NotoSans'),
        home: Scaffold(
          body: RepaintBoundary(
            key: const ValueKey('capture'),
            child: Column(
              children: [
                if (input) const TextField(key: ValueKey('test-input')),
                Expanded(
                  child: MatchView(
                    state: fixture ?? state,
                    onEvent: events.add,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, {bool mobile = false}) async {
    if (mobile) {
      await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(move);
    await tester.tap(move);
    await tester.pumpAndSettle();
  }

  Future<void> screenshot(WidgetTester tester, String name) async {
    if (const bool.fromEnvironment('STONE_VISUAL_CAPTURE')) {
      await tester.runAsync(
        () => capture(tester, '/tmp/stone-action-layout/$name.png'),
      );
    }
  }

  testWidgets('desktop action toggles and Escape clears guard destination', (
    tester,
  ) async {
    await render(tester, const Size(1440, 900));
    final short = tester
        .getSize(find.byKey(const ValueKey('player-tile-0')))
        .width;
    final long = tester
        .getSize(find.byKey(const ValueKey('player-tile-1')))
        .width;
    expect(short, lessThan(220));
    expect(long, greaterThan(short));
    expect(long, lessThanOrEqualTo(260));
    await choose(tester);
    expect(cancel, findsOneWidget);
    await tapBoardTarget(tester, state, vertex: edge.a);
    expect(find.text('Choose a destination'), findsOneWidget);
    await screenshot(tester, 'desktop-selected');
    await choose(tester);
    expect(cancel, findsNothing);
    expect(events, isEmpty);
    await choose(tester);
    expect(find.text('Select a Guard'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(cancel, findsNothing);
    expect(events, isEmpty);
    await screenshot(tester, 'desktop-cancelled');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Escape leaves text input and modal routes alone', (
    tester,
  ) async {
    await render(tester, const Size(1440, 900), input: true);
    await choose(tester);
    await tester.tap(find.byKey(const ValueKey('test-input')));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(cancel, findsOneWidget);
    final context = tester.element(
      find.byKey(const ValueKey('own-player-tile')),
    );
    showDialog<void>(
      context: context,
      builder: (_) => const AlertDialog(title: Text('Test modal')),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Test modal'), findsNothing);
    expect(cancel, findsOneWidget);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(cancel, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('map card target cancels by re-click and Escape', (tester) async {
    final table = tableWithSupplies().copyWith(cardDeckVersion: 2);
    final deck = StrategyCards.expandedDeck(StrategyDeck.innovation);
    final index = deck.indexWhere((card) => card.id == 'surveyor');
    final players = table.players.toList();
    players[0] = players[0].copyWith(
      cards: [HeldCard(StrategyDeck.innovation, index)],
    );
    await render(
      tester,
      const Size(1440, 900),
      fixture: table.copyWith(players: players),
    );
    await tester.tap(find.byKey(const ValueKey('match-tab-cards')));
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('hand-card-surveyor-0'));
    final cardCancel = find.byKey(const ValueKey('cancel-card-map-target'));
    Future<void> select() async {
      await tester.tap(card);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('card-choose-map')));
      await tester.pumpAndSettle();
      expect(cardCancel, findsOneWidget);
    }

    await select();
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(cardCancel, findsNothing);
    await select();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(cardCancel, findsNothing);
    expect(events, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('portrait player widths stay equal and action can be toggled', (
    tester,
  ) async {
    await render(tester, const Size(393, 852));
    expect(
      tester.getSize(find.byKey(const ValueKey('player-tile-0'))).width,
      tester.getSize(find.byKey(const ValueKey('player-tile-1'))).width,
    );
    await choose(tester, mobile: true);
    expect(cancel, findsOneWidget);
    await screenshot(tester, 'mobile-selected');
    await choose(tester, mobile: true);
    expect(cancel, findsNothing);
    expect(events, isEmpty);
    await screenshot(tester, 'mobile-cancelled');
    expect(tester.takeException(), isNull);
  });
}
