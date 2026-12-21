import 'board_target_helpers.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/main.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'gameplay_hints_enabled': false,
    }),
  );

  testWidgets('handoff builds the next board hidden and reveals it intact', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const StoneBannerApp(randomizeTurnOrder: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-new-match')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('setup-start')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('setup-start')));
    await tester.pumpAndSettle();

    // The handoff screen covers a suspended board that nothing can reach.
    final hidden = find.byType(MatchView, skipOffstage: false);
    expect(find.text('Pass the device'), findsOneWidget);
    expect(find.byType(MatchView), findsNothing);
    expect(hidden, findsOneWidget);
    expect(tester.widget<MatchView>(hidden).suspended, isTrue);
    expect(find.byKey(const ValueKey('realm-map')), findsNothing);
    final prebuilt = tester.state(hidden);

    await tester.tap(find.byKey(const ValueKey('match-ready')));
    await tester.pumpAndSettle();
    final shown = find.byType(MatchView);
    expect(tester.widget<MatchView>(shown).suspended, isFalse);
    expect(tester.state(shown), same(prebuilt));

    // Finish the first player's placement; the next player gets a new board.
    final prefs = await SharedPreferences.getInstance();
    var state = MatchEngine.importReplay(
      prefs.getString('stone_banner_local_replay_v1')!,
    );
    final player = state.actingSeat;
    while (state.actingSeat == player) {
      await tapBoardTarget(tester, state);
      state = MatchEngine.importReplay(
        prefs.getString('stone_banner_local_replay_v1')!,
      );
    }
    await tester.pumpAndSettle();
    expect(find.text('Pass the device'), findsOneWidget);
    expect(tester.widget<MatchView>(hidden).suspended, isTrue);
    expect(tester.state(hidden), isNot(same(prebuilt)));
  });
}
