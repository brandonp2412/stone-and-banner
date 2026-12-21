import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/main.dart';

void main() {
  testWidgets(
    'Home imports a real pending reaction and hides seat until ready',
    (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final json = File('test/fixtures/stage5_invasion_reaction.json')
          .readAsStringSync();
      final expected = MatchEngine.importReplay(json);
      expect(expected.tactical?.kind, TacticalKind.invasion);

      await tester.pumpWidget(const StoneBannerApp());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('home-import')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-import')));
      await tester.pumpAndSettle();
      expect(find.text('Paste replay JSON'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('replay-input')), json);
      await tester.tap(find.byKey(const ValueKey('replay-load')));
      await tester.pumpAndSettle();
      expect(find.text('Pass the device'), findsOneWidget);
      expect(find.text('Private tactical response'), findsOneWidget);
      expect(
        find.text(expected.players[expected.tactical!.responder].id),
        findsOneWidget,
      );
      expect(find.text('Invasion emergency aid'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('match-ready')));
      await tester.pumpAndSettle();
      expect(find.text('Invasion emergency aid'), findsOneWidget);
      expect(find.byKey(const ValueKey('strategy-hand')), findsNothing);
    },
  );

  testWidgets('new match starts without a world seed input', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const StoneBannerApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-new-match')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('setup-player-names')),
    );
    await tester.pumpAndSettle();
    expect(find.text('World seed'), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('setup-start')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('setup-start')));
    await tester.pumpAndSettle();
    expect(find.text('Pass the device'), findsOneWidget);
  });

  testWidgets('invalid replay never echoes pasted code or parser internals', (
    tester,
  ) async {
    await tester.pumpWidget(const StoneBannerApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-import')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('replay-input')),
      'not_a_replay',
    );
    await tester.tap(find.byKey(const ValueKey('replay-load')));
    await tester.pumpAndSettle();
    expect(
      find.text('Invalid replay code. Check the text and try again.'),
      findsOneWidget,
    );
    expect(find.textContaining('FormatException'), findsNothing);
    expect(find.textContaining('not_a_replay'), findsNothing);
  });
}
