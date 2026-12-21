import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/main.dart';

void main() {
  testWidgets('setup choices and hidden player names survive app recreation', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> openSetup() async {
      await tester.pumpWidget(const StoneBannerApp());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-new-match')));
      await tester.pumpAndSettle();
    }

    await openSetup();
    await tester.tap(find.byKey(const ValueKey('setup-seats-4')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.enterText(
        find.byKey(ValueKey('setup-player-$i')),
        'Name $i',
      );
    }
    await tester.tap(find.byKey(const ValueKey('setup-bots')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('setup-difficulty-easy')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('setup-bot-count-3')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await openSetup();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Vs bots'))
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '4 players'))
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '3 bots'))
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Easy'))
          .selected,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('setup-hot-seat')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      expect(
        tester
            .widget<TextField>(find.byKey(ValueKey('setup-player-$i')))
            .controller!
            .text,
        'Name $i',
      );
    }
    await tester.pumpWidget(const SizedBox());
    await openSetup();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Hot-seat'))
          .selected,
      isTrue,
    );
  });
}
