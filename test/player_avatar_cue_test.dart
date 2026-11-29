import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';
import 'package:stone_and_banner/ui/resource_icon.dart';

void main() {
  testWidgets(
    'opponent activity identifies the actor in the central feedback',
    (tester) async {
      await tester.runAsync(loadResourceIcons);
      await (FontLoader(
        'NotoSans',
      )..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))).load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final before = MatchEngine.newGame([
        'Alex',
        'Mira',
        'Sam',
      ], 651).copyWith(active: 1, phase: MatchPhase.actions);
      final after = before.copyWith(
        events: [
          ...before.events,
          const BankExchange(Resource.wood, Resource.ore),
        ],
      );
      Widget frame(MatchState state) => MaterialApp(
        theme: ThemeData(brightness: Brightness.dark, fontFamily: 'NotoSans'),
        home: Scaffold(
          body: MatchView(
            state: state,
            visibleSeat: 0,
            observing: true,
            onEvent: (_) {},
            computerSeats: const {1, 2},
          ),
        ),
      );
      await tester.runAsync(loadTabletopArt);
      await tester.pumpWidget(frame(before));
      await tester.runAsync(loadTabletopArt);
      await tester.pumpWidget(frame(after));
      await tester.pump(const Duration(milliseconds: 400));
      final feedback = find.byKey(const ValueKey('top-reaction-toast'));
      expect(
        find.descendant(
          of: feedback,
          matching: find.text('Mira visits the market'),
        ),
        findsOneWidget,
        reason: 'Central activity feedback identifies the actor',
      );
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/player_avatar_action.png'),
      );
      await tester.runAsync(loadTabletopArt);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
