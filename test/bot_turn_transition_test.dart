import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/main.dart' as app;
import 'package:stone_and_banner/ui/dice_roll.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

const transition = ValueKey('bot-turn-transition');

Future<void> capture(WidgetTester tester, String name) async {
  final directory = Platform.environment['BOT_TRANSITION_EVIDENCE'];
  if (directory == null) return;
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('transition-capture')),
    );
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$directory/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'gameplay_hints_enabled': false,
    }),
  );

  for (final (name, size) in [
    ('desktop', const Size(1280, 800)),
    ('portrait', const Size(393, 852)),
  ]) {
    testWidgets('$name: actual app skips real computer decisions after Done', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(loadTabletopArt);
      await tester.pumpWidget(
        const RepaintBoundary(
          key: ValueKey('transition-capture'),
          child: app.StoneBannerApp(randomizeTurnOrder: false),
        ),
      );
      await tester.pumpAndSettle();
      var state = MatchEngine.newGame(['Ada', 'Ben', 'Cora'], 4613);
      for (var i = 0; i < 6; i++) {
        state = MatchEngine.apply(
          state,
          PlaceVillage(MatchEngine.legalVertices(state).first),
        );
        state = MatchEngine.apply(
          state,
          PlaceRoad(MatchEngine.legalEdges(state).first),
        );
      }
      expect(state.active, 0);
      final (a, b) = MatchEngine.expectedDice(state);
      state = MatchEngine.apply(state, RollDice(a, b));
      expect(state.phase, MatchPhase.actions);
      final dynamic controller = tester.state(find.byType(app.StoneBannerApp));
      controller.setState(() {
        controller.page = app.Page.board;
        controller.match = state;
        controller.aiSeats = <int>{1, 2};
        controller.autoSkipBots = true;
      });
      await tester.pumpAndSettle();
      await capture(tester, '$name-live-before');
      await tester.tap(find.byKey(const ValueKey('turn-actions')));
      await tester.pump();
      expect(find.byKey(transition), findsOneWidget);
      await capture(tester, '$name-live-progress');
      for (var i = 0; i < 500; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 10));
        final MatchState current = controller.match;
        if (current.active == 0 && current.turnSerial == state.turnSerial + 3) {
          break;
        }
      }
      final MatchState after = controller.match;
      expect(after.active, 0);
      expect(after.turnSerial, state.turnSerial + 3);
      expect(
        after.events.skip(state.events.length).whereType<EndTurn>(),
        hasLength(3),
      );
      expect(
        after.events.skip(state.events.length).whereType<RollDice>(),
        hasLength(2),
      );
      expect(after.phase, MatchPhase.roll);
      expect(find.byKey(transition), findsOneWidget);
      expect(
        find.text('2 bot turns completed · Round ${after.round}'),
        findsOneWidget,
      );
      await capture(tester, '$name-live-return');
      final roll = find.byKey(const ValueKey('turn-roll'));
      expect(tester.widget<FilledButton>(roll).onPressed, isNotNull);
      await tester.tap(roll);
      await tester.pump();
      expect(find.byKey(transition), findsNothing);
      expect(find.byType(DiceRoll), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 31));
    });
  }

  for (final (name, size) in [
    ('desktop', const Size(1280, 800)),
    ('portrait', const Size(393, 852)),
    ('landscape', const Size(844, 390)),
  ]) {
    testWidgets('$name: bot handoff survives coalesced turns and fades', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(loadTabletopArt);
      final human = tableWithSupplies();
      final firstBot = MatchEngine.apply(human, const EndTurn());
      // Use authoritative EndTurn boundaries; suppress intervening rolls
      // only in this fixture to keep the handoff deterministic.
      final secondBot = MatchEngine.apply(
        firstBot.copyWith(phase: MatchPhase.actions),
        const EndTurn(),
      );
      final thirdBot = MatchEngine.apply(
        secondBot.copyWith(phase: MatchPhase.actions),
        const EndTurn(),
      );
      final returned = MatchEngine.apply(
        thirdBot.copyWith(phase: MatchPhase.actions),
        const EndTurn(),
      );
      expect(returned.active, human.active);
      var state = human;
      var skipping = false;
      var enabled = true;
      var reduced = false;
      late StateSetter refresh;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, update) {
              refresh = update;
              return MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: reduced),
                child: RepaintBoundary(
                  key: const ValueKey('transition-capture'),
                  child: MatchView(
                    state: state,
                    visibleSeat: human.active,
                    computerSeats: {
                      firstBot.active,
                      secondBot.active,
                      thirdBot.active,
                    },
                    autoSkipBots: enabled,
                    fastForwardingBots: skipping,
                    observing: skipping,
                    onEvent: (_) {},
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(transition), findsNothing);
      await capture(tester, '$name-before');
      refresh(() {
        state = firstBot;
        skipping = true;
      });
      await tester.pump();
      expect(find.byKey(transition), findsOneWidget);
      expect(find.text('Bot turns'), findsOneWidget);
      await capture(tester, '$name-progress');
      refresh(() {
        state = returned;
        skipping = false;
      });
      await tester.pump();
      expect(
        find.text('3 bot turns completed · Round ${returned.round}'),
        findsOneWidget,
      );
      expect(find.text('Your turn'), findsWidgets);
      await capture(tester, '$name-return');
      await tester.pump(const Duration(milliseconds: 800));
      await capture(tester, '$name-fade');
      expect(find.byKey(transition), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(transition), findsNothing);
      await capture(tester, '$name-after');

      // A full batch can arrive in one frame with skipping false at both ends.
      refresh(() => state = human);
      await tester.pump();
      refresh(() => state = returned);
      await tester.pump();
      expect(find.byKey(transition), findsOneWidget);
      expect(
        find.text('3 bot turns completed · Round ${returned.round}'),
        findsOneWidget,
      );
      await tester.pump(const Duration(milliseconds: 1300));
      expect(find.byKey(transition), findsNothing);

      refresh(() {
        state = human;
        enabled = false;
      });
      await tester.pump();
      refresh(() => state = returned);
      await tester.pump();
      expect(find.byKey(transition), findsNothing);
      refresh(() {
        state = human;
        enabled = true;
        reduced = true;
      });
      await tester.pump();
      refresh(() => state = returned);
      await tester.pump();
      expect(find.byKey(transition), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
