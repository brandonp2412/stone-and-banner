import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/advanced.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/engine/bot_emotes.dart';
import 'package:stone_and_banner/ui/emote_icon.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'portrait_visual_audit_test.dart' show portraitSetup;
import 'stage5_reactions_test.dart' show draft, grant, equip;

MatchState banditAttack() {
  var s = grant(
    draft(77).copyWith(phase: MatchPhase.bandit),
    1,
    Resource.ore,
    2,
  );
  final site = s.sites.entries.firstWhere((e) => e.value.owner == 1).key;
  final tile = s.topology.vertices[site].tiles.firstWhere(
    (v) => v != s.banditTile,
  );
  final near = s.topology.tileVertices[tile].firstWhere(
    (v) => !s.sites.containsKey(v),
  );
  s = s.copyWith(
    builders: {...s.builders, 1},
    guards: {near: const GuardPiece(1, GuardRank.sentinel, true, -1)},
  );
  return MatchEngine.apply(s, MoveBandit(tile, victim: 1));
}

MatchState cardAttack() {
  var s = grant(
    draft(109).copyWith(phase: MatchPhase.actions),
    1,
    Resource.ore,
    2,
  );
  s = equip(equip(s, 0, 'political-pressure'), 1, 'boundary-dispute');
  final attack = MatchEngine.legalCardPlays(
    s,
    0,
  ).firstWhere((e) => e.target == 1 && e.receive == Resource.ore);
  return MatchEngine.apply(s, attack);
}

void main() {
  for (final size in [const Size(1280, 800), const Size(844, 390)]) {
    for (final kind in [TacticalKind.bandit, TacticalKind.governance]) {
      testWidgets('blocked $kind bot reacts at $size', (tester) async {
        await portraitSetup(tester);
        tester.view.physicalSize = size;
        await tester.runAsync(loadTabletopArt);
        final open = kind == TacticalKind.bandit
            ? banditAttack()
            : cardAttack();
        final response = RespondTactical(
          open.tactical!.id,
          1,
          kind == TacticalKind.bandit
              ? TacticalChoice.intercept
              : TacticalChoice.counter,
          cardIndex: kind == TacticalKind.governance ? 0 : null,
        );
        final blocked = MatchEngine.apply(open, response);
        expect(blocked.tactical, isNull);
        Widget app(MatchState state, Set<int> bots) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(brightness: Brightness.dark, fontFamily: 'NotoSans'),
          home: MatchView(
            state: state,
            visibleSeat: 1,
            observing: true,
            computerSeats: bots,
            onEvent: (_) {},
          ),
        );
        final reaction = BotEmotes.action(open, blocked, {0, 2})!;
        final angry = find.byWidgetPredicate(
          (w) => w is GameEmoteIcon && w.emoji == reaction.emoji,
        );
        final destination = find.byKey(ValueKey('top-reaction-toast'));
        await tester.pumpWidget(app(open, {0, 2}));
        await tester.pumpWidget(app(blocked, {0, 2}));
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(milliseconds: 400));
        expect(
          find.descendant(of: destination, matching: angry),
          findsOneWidget,
        );
        expect(angry, findsOneWidget);
        if (size.width >= 900) {
          expect(find.text('Ada: Foiled again!'), findsNothing);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(app(open, {0, 2}));
        final passed = MatchEngine.apply(
          open,
          RespondTactical(open.tactical!.id, 1, TacticalChoice.pass),
        );
        await tester.pumpWidget(app(passed, {0, 2}));
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(milliseconds: 400));
        expect(angry, findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        for (final bots in [
          <int>{2},
          <int>{0, 1, 2},
        ]) {
          await tester.pumpWidget(app(open, bots));
          await tester.pumpWidget(app(blocked, bots));
          await tester.pump(const Duration(seconds: 2));
          await tester.pump(const Duration(milliseconds: 400));
          expect(angry, findsNothing);
          await tester.pumpWidget(const SizedBox.shrink());
        }
      });
    }
  }
}
