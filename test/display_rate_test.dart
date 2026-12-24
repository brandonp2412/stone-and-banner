import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/dice_roll.dart';
import 'package:stone_and_banner/ui/display_rate.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

/// The match in which a bot's roll stuttered on an idle Galaxy S25.
/// `tool/profile_dice_roll.py` replays the same roll on a real display.
void main() {
  late List<Object?> requests;
  late MatchState state;

  setUp(() {
    SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
    state = MatchEngine.importReplay(
      File('test/fixtures/idle_bot_roll.json').readAsStringSync(),
    );
    requests = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DisplayRate.channel, (call) async {
          expect(call.method, 'holdPeakRate');
          requests.add(call.arguments);
          return null;
        });
  });

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DisplayRate.channel, null),
  );

  Future<void> show(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      MaterialApp(
        home: MatchView(
          state: state,
          visibleSeat: 0,
          computerSeats: const {1, 2, 3},
          observing: true,
          onEvent: (_) {},
        ),
      ),
    );
  }

  Future<void> roll(WidgetTester tester) async {
    final (first, second) = MatchEngine.expectedDice(state);
    state = MatchEngine.apply(state, RollDice(first, second));
    await show(tester);
    expect(find.byType(DiceRoll), findsOneWidget);
  }

  final android = TargetPlatformVariant.only(TargetPlatform.android);

  testWidgets('display runs at full speed exactly while the dice fly', (
    tester,
  ) async {
    await show(tester);
    await tester.pump(const Duration(milliseconds: 2400));
    expect(requests, isEmpty, reason: 'a still board may idle');
    await roll(tester);
    expect(requests, [true], reason: 'asked for in the first dice frame');
    await tester.pump(const Duration(milliseconds: 500));
    expect(requests, [true]);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byType(DiceRoll), findsNothing);
    expect(requests, [true, false]);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(requests, [true, false]);
  }, variant: android);

  testWidgets('leaving the match in mid-throw releases the display', (
    tester,
  ) async {
    await show(tester);
    await roll(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(requests, [true, false]);
  }, variant: android);

  testWidgets('other platforms get no request', (tester) async {
    await show(tester);
    await roll(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(requests, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
