import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/main.dart';
import 'package:stone_and_banner/ui/compact_layout.dart';

void main() {
  for (final size in [const Size(780, 360), const Size(640, 320)]) {
    testWidgets('landscape screens preserve visible controls at $size', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'gameplay_hints_seen_v1': ['town'],
      });
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const StoneBannerApp());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('home-settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-settings')));
      await tester.pumpAndSettle();
      final hints = find.byKey(const ValueKey('settings-gameplay-hints'));
      expect(hints, findsOneWidget);
      await tester.tap(hints);
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('gameplay_hints_enabled'), false);
      final resetHints = find.byKey(const ValueKey('settings-reset-hints'));
      await tester.ensureVisible(resetHints);
      await tester.pumpAndSettle();
      await tester.tap(resetHints);
      await tester.pumpAndSettle();
      expect(prefs.getStringList('gameplay_hints_seen_v1'), isNull);
      expect(resetHints, findsNothing);
      final icons = find.byKey(const ValueKey('settings-resource-icons'));
      final iconPack = find.byKey(
        const ValueKey('resource-icon-pack-tabletop'),
      );
      await tester.ensureVisible(icons);
      await tester.tap(icons);
      await tester.pumpAndSettle();
      expect(iconPack.hitTestable(), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('resource-icon-picker-done')));
      await tester.pumpAndSettle();
      expect(iconPack, findsNothing);
      expect(find.text('Computer action delay'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('page-back')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('home-rules')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-rules')));
      await tester.pumpAndSettle();
      expect(find.text('Setup and turn order').hitTestable(), findsOneWidget);
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('page-back')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('home-new-match')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-new-match')));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNWidgets(3));
      final playButton = find.byKey(const ValueKey('setup-start'));
      expect(playButton, findsOneWidget);
      final thirdField = tester.getRect(
        find.byKey(const ValueKey('setup-player-2')),
      );
      final playRect = tester.getRect(playButton);
      expect(thirdField.bottom, lessThanOrEqualTo(playRect.top));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('long alert content scrolls without hiding confirmation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              key: const ValueKey('fixture-open-dialog'),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => CompactAlertDialog(
                  title: const Text('Pick resources'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < 12; i++) Text('Resource $i'),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Confirm'),
                    ),
                  ],
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('fixture-open-dialog')));
    await tester.pumpAndSettle();
    expect(find.text('Confirm'), findsOneWidget);
    final rect = tester.getRect(find.text('Confirm'));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(320));
    expect(tester.takeException(), isNull);
  });
}
