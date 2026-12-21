import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/main.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final size in [const Size(393, 852), const Size(844, 390)]) {
    testWidgets('mode icons stay visible without overlapping at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const StoneBannerApp());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-new-match')));
      await tester.pumpAndSettle();

      for (final selected in ['setup-hot-seat', 'setup-bots']) {
        await tester.tap(find.byKey(ValueKey(selected)));
        await tester.pumpAndSettle();
        for (final (id, icon) in [
          ('setup-hot-seat', Icons.people_outline),
          ('setup-bots', Icons.smart_toy_outlined),
        ]) {
          final finder = find.byKey(ValueKey(id));
          final chip = tester.widget<ChoiceChip>(finder);
          expect(chip.selected, id == selected);
          expect(chip.showCheckmark, isFalse);
          final avatar = find.descendant(
            of: finder,
            matching: find.byIcon(icon),
          );
          expect(avatar, findsOneWidget);
          expect(
            tester.getRect(finder).contains(tester.getCenter(avatar)),
            isTrue,
          );
        }
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('three seats allow exactly one AI and preserve hot-seat', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const StoneBannerApp(randomizeTurnOrder: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-new-match')));
    await tester.pumpAndSettle();

    expect(find.text('Hot-seat'), findsOneWidget);
    expect(find.text('Vs bots'), findsOneWidget);
    expect(find.text('Computer opponents'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('setup-bots')));
    await tester.pumpAndSettle();
    expect(find.text('1 bot'), findsOneWidget);
    expect(find.text('2 bots'), findsOneWidget);
    expect(find.text('3 bots'), findsNothing);
    expect(find.textContaining('1 human · 2 computers'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('setup-bot-count-1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 humans · 1 computer'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const ValueKey('setup-player-names')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(2)); // two human names

    await tester.ensureVisible(find.byKey(const ValueKey('setup-start')));
    await tester.tap(find.byKey(const ValueKey('setup-start')));
    await tester.pumpAndSettle();
    expect(find.text('Pass the device'), findsOneWidget);

    final prefs = await SharedPreferences.getInstance();
    final session = jsonDecode(
      prefs.getString('stone_banner_local_session_v2')!,
    ) as Map<String, dynamic>;
    expect(session['computerSeats'], [2]);
    final match = MatchEngine.importReplay(session['replay'] as String);
    expect(match.players.take(2).map((p) => p.id), ['Player 1', 'Player 2']);
    expect(match.players.last.id, isNot(startsWith('Computer')));
  });

  testWidgets(
    'four seats permit three AI and named solo human goes straight to board',
    (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const StoneBannerApp(randomizeTurnOrder: false));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-new-match')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('setup-bots')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('setup-seats-4')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('setup-seats-4')));
      await tester.pumpAndSettle();
      expect(find.text('3 bots'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('setup-bot-count-3')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('setup-bot-count-3')));
      await tester.pumpAndSettle();
      expect(find.textContaining('1 human · 3 computer'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('setup-player-names')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget); // one human name
      await tester.enterText(
        find.byKey(const ValueKey('setup-player-0')),
        'Presley',
      );
      tester.testTextInput.hide();
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('setup-start')));
      await tester.tap(find.byKey(const ValueKey('setup-start')));
      await tester.pumpAndSettle();
      expect(find.text('Pass the device'), findsNothing);
      expect(find.byType(MatchView), findsOneWidget);

      final prefs = await SharedPreferences.getInstance();
      final session = jsonDecode(
        prefs.getString('stone_banner_local_session_v2')!,
      ) as Map<String, dynamic>;
      expect(session['computerSeats'], [1, 2, 3]);
      final match = MatchEngine.importReplay(session['replay'] as String);
      expect(match.players.first.id, 'Presley');
      expect(match.players.map((p) => p.id).toSet(), hasLength(4));
      expect(
        match.players.skip(1).every((p) => !p.id.startsWith('Computer')),
        isTrue,
      );
    },
  );

  testWidgets('saved-match start action fits one line on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final replay = MatchEngine.exportReplay(
      MatchEngine.newGame(['Ada', 'Ben', 'Cora'], 20261027),
    );
    SharedPreferences.setMockInitialValues({
      'stone_banner_local_replay_v1': replay,
    });
    await tester.pumpWidget(const StoneBannerApp(randomizeTurnOrder: false));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-new-match')));
    await tester.pumpAndSettle();
    expect(find.text('Start new match'), findsOneWidget);
    expect(find.text('Replaces your saved match'), findsOneWidget);
    final button = find.byKey(const ValueKey('setup-start'));
    expect(tester.getSize(button).height, lessThan(60));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Replace saved match?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('setup-keep-saved')));
    await tester.pumpAndSettle();
    expect(find.text('Match setup'), findsOneWidget);
    expect(find.text('Pass the device'), findsNothing);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('setup-confirm-replace')));
    await tester.pumpAndSettle();
    expect(find.text('Pass the device'), findsOneWidget);
  });

  testWidgets('hot-seat remains all human with private first turn', (
    tester,
  ) async {
    await tester.pumpWidget(const StoneBannerApp(randomizeTurnOrder: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-new-match')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('setup-start')));
    await tester.tap(find.byKey(const ValueKey('setup-start')));
    await tester.pumpAndSettle();
    expect(find.text('Pass the device'), findsOneWidget);

    final prefs = await SharedPreferences.getInstance();
    final session = jsonDecode(
      prefs.getString('stone_banner_local_session_v2')!,
    ) as Map<String, dynamic>;
    expect(session['computerSeats'], isEmpty);
  });

  testWidgets('home keeps rules, glossary, setup and back navigation focused', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const StoneBannerApp(randomizeTurnOrder: false));
    await tester.pumpAndSettle();
    expect(find.text('Play offline'), findsOneWidget);
    expect(find.text('Hot-seat'), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('home-rules')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-rules')));
    await tester.pumpAndSettle();
    expect(find.text('Setup and turn order'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('rules-section-setup')));
    await tester.pumpAndSettle();
    expect(find.text('Your first two placements'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('rules-search')),
      'ore aid',
    );
    await tester.pumpAndSettle();
    expect(find.text('Pledging emergency aid'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('rules-clear-search')));
    await tester.pumpAndSettle();
    expect(find.text('Setup and turn order'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('page-back')));
    await tester.pumpAndSettle();
    expect(find.text('Play offline'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home-new-match')));
    await tester.pumpAndSettle();
    expect(find.text('Match setup'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('page-back')));
    await tester.pumpAndSettle();
    expect(find.text('Play offline'), findsOneWidget);
  });

  testWidgets('blank name never leaves automatically seeded setup', (
    tester,
  ) async {
    await tester.pumpWidget(const StoneBannerApp(randomizeTurnOrder: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-new-match')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('setup-player-names')),
    );
    await tester.pumpAndSettle();
    expect(find.text('World seed'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('setup-player-0')), ' ');
    await tester.tap(find.byKey(const ValueKey('setup-start')));
    await tester.pumpAndSettle();
    expect(find.text('Enter a name for each human player.'), findsOneWidget);
    expect(find.text('Start match'), findsOneWidget);
    expect(find.text('Pass the device'), findsNothing);
  });
}
