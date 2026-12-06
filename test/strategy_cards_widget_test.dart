import 'dart:ui' show SemanticsAction;

import 'action_helpers.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/cards.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

MatchState withCard(String id) {
  var s = MatchEngine.newGame(['Ada', 'Ben', 'Cora'], 46);
  for (var i = 0; i < 6; i++) {
    s = MatchEngine.apply(s, PlaceVillage(MatchEngine.legalVertices(s).first));
    s = MatchEngine.apply(s, PlaceRoad(MatchEngine.legalEdges(s).first));
  }
  final track = StrategyCards.definitions.firstWhere((c) => c.id == id).track;
  final index = StrategyCards.deck(track).indexWhere((c) => c.id == id);
  final pile = List<int>.of(s.drawPiles[track]!)..remove(index);
  final players = s.players.toList();
  players[0] = players[0].copyWith(cards: [HeldCard(track, index)]);
  return s.copyWith(
    players: players,
    drawPiles: {...s.drawPiles, track: pile},
    phase: MatchPhase.actions,
  );
}

void main() {
  for (final size in [const Size(844, 390), const Size(1280, 800)]) {
    testWidgets(
      'held cards remain visible but cannot be played before rolling at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final events = <MatchEvent>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MatchView(
                state: withCard('forecast').copyWith(phase: MatchPhase.roll),
                onEvent: events.add,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (size.width < 900) {
          await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
          await tester.pumpAndSettle();
          await scrollToAction(tester, 'strategy-hand');
        } else {
          await tester.tap(find.byKey(const ValueKey('match-tab-cards')));
          await tester.pumpAndSettle();
        }
        expect(find.text('Forecast'), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const ValueKey('hand-card-forecast-0')),
        );
        await tester.tap(find.byKey(const ValueKey('hand-card-forecast-0')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('inline-card-panel')), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(find.byKey(const ValueKey('card-play')))
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<TextButton>(find.byKey(const ValueKey('card-discard')))
              .onPressed,
          isNull,
        );
        expect(events, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('card row is one named accessible button', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MatchView(state: withCard('forecast'), onEvent: (_) {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('match-tab-cards')));
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('hand-card-forecast-0'));
    expect(card, findsOneWidget);
    final node = tester.getSemantics(card);
    expect(node.label, contains('Forecast'));
    expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(
      find.descendant(of: card, matching: find.byType(IconButton)),
      findsNothing,
    );
    await tester.tap(card);
    await tester.pumpAndSettle();
    final wood = tester.getSemantics(
      find.byKey(const ValueKey('card-receive-wood')),
    );
    expect(wood.label, contains('Receive wood'));
    expect(wood.getSemanticsData().flagsCollection.isButton, isTrue);
    semantics.dispose();
  });

  testWidgets('card detail exposes accessible legal targets and plays card', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var state = withCard('forecast');
    final before = state.current.stores[Resource.wood] ?? 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, refresh) => MatchView(
              state: state,
              onEvent: (event) => refresh(() {
                state = MatchEngine.apply(state, event);
              }),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
    await tester.pumpAndSettle();
    await scrollToAction(tester, 'strategy-hand');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('strategy-hand')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('hand-card-forecast-0')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('hand-card-forecast-0')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('inline-card-panel')),
        matching: find.textContaining('Study the next harvest'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('card-receive-wood')));
    await tester.pumpAndSettle();
    // The tray previews the card's result before it is played.
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('resource-preview-wood')))
          .data,
      '${before + 1}',
    );
    expect(state.current.cards, hasLength(1), reason: 'Selection is not play');
    await tester.tap(find.byKey(const ValueKey('card-play')));
    await tester.pumpAndSettle();
    expect(state.current.cards, isEmpty);
    expect(state.current.stores[Resource.wood], before + 1);
  });

  testWidgets('unplayable card remains dismissible and discardable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final base = withCard('fortification-plans');
    var state = base.copyWith(fortified: base.sites.keys.toSet());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, refresh) => MatchView(
              state: state,
              onEvent: (event) => refresh(() {
                state = MatchEngine.apply(state, event);
              }),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
    await tester.pumpAndSettle();
    await scrollToAction(tester, 'strategy-hand');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('strategy-hand')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('hand-card-fortification-plans-0')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('hand-card-fortification-plans-0')),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('card-play')))
          .onPressed,
      isNull,
    );
    await tester.tap(find.byKey(const ValueKey('card-discard')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('card-confirm-discard')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('card-keep')));
    await tester.pumpAndSettle();
    expect(state.current.cards, hasLength(1));
    await tester.tap(find.byKey(const ValueKey('card-discard')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('card-confirm-discard')));
    await tester.pumpAndSettle();
    expect(state.current.cards, isEmpty);
  });

  testWidgets('exchange cards group choices and require confirmation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var state = withCard('open-routes');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, refresh) => MatchView(
              state: state,
              onEvent: (event) => refresh(() {
                state = MatchEngine.apply(state, event);
              }),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
    await tester.pumpAndSettle();
    await scrollToAction(tester, 'strategy-hand');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('strategy-hand')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('hand-card-open-routes-0')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('hand-card-open-routes-0')));
    await tester.pumpAndSettle();
    final play = find.byKey(const ValueKey('card-play'));
    expect(tester.widget<FilledButton>(play).onPressed, isNull);
    // What to give is chosen on the resource tray, like a trade.
    await tester.tap(find.byKey(const ValueKey('resource-tile-wood')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('card-remove-give-wood')), findsOneWidget);
    expect(tester.widget<FilledButton>(play).onPressed, isNull);
    final ore = find.byKey(const ValueKey('card-receive-ore'));
    await tester.ensureVisible(ore);
    await tester.tap(ore);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(play).onPressed, isNotNull);
    expect(state.current.cards, hasLength(1));
    final wood = state.current.stores[Resource.wood] ?? 0;
    final oreHeld = state.current.stores[Resource.ore] ?? 0;
    await tester.tap(play);
    await tester.pumpAndSettle();
    expect(state.current.cards, isEmpty);
    expect(state.current.stores[Resource.wood], wood - 1);
    expect(state.current.stores[Resource.ore], oreHeld + 1);
    expect(tester.takeException(), isNull);
  });
}
