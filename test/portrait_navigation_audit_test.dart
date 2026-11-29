import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/main.dart' show StoneBannerApp;

import 'portrait_visual_audit_test.dart' show portraitSetup, golden;

Future<void> home(WidgetTester tester) async {
  await portraitSetup(tester);
  await tester.pumpWidget(const StoneBannerApp(randomizeTurnOrder: false));
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('stone-home-page')), findsOneWidget);
}

void main() {
  testWidgets('portrait settings and rules remain scrollable', (tester) async {
    await home(tester);
    await tester.tap(find.byKey(const ValueKey('home-settings')));
    await tester.pumpAndSettle();
    expect(find.text('Gameplay hints'), findsOneWidget);
    await golden(tester, 'settings');
    await tester.tap(find.byKey(const ValueKey('page-back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-rules')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stone-rules-page')), findsOneWidget);
    await golden(tester, 'rules');
    final back = find.byKey(const ValueKey('page-back'));
    expect(back, findsOneWidget);
    expect(tester.getCenter(back).dx, lessThan(48));
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stone-home-page')), findsOneWidget);
  });

  testWidgets('portrait multiplayer and LAN setup are accessible', (
    tester,
  ) async {
    await home(tester);
    await tester.tap(find.byKey(const ValueKey('home-multiplayer')));
    await tester.pumpAndSettle();
    final multiplayerBack = find.byKey(const ValueKey('p2p-back'));
    expect(tester.getCenter(multiplayerBack).dx, lessThan(48));
    expect(find.text('Host game'), findsOneWidget);
    final selector = find.byType(SegmentedButton<int>);
    expect(selector, findsOneWidget);
    expect(tester.widget<SegmentedButton<int>>(selector).selected, {3});
    await tester.tap(find.byKey(const ValueKey('p2p-seats-4')));
    await tester.pumpAndSettle();
    expect(tester.widget<SegmentedButton<int>>(selector).selected, {4});
    await tester.tap(find.byKey(const ValueKey('p2p-seats-3')));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byType(TextField).last).dy -
          tester
              .getBottomLeft(
                find.widgetWithText(OutlinedButton, 'Join from invitation'),
              )
              .dy,
      greaterThanOrEqualTo(16),
    );
    await golden(tester, 'p2p_setup');
    expect(find.text('Host or join'), findsOneWidget);
    final advanced = find.byKey(const ValueKey('p2p-lan-mode'));
    expect(advanced, findsOneWidget);
    await tester.ensureVisible(advanced);
    await tester.tap(advanced);
    await tester.pumpAndSettle();
    expect(find.text('Play together on Wi-Fi'), findsOneWidget);
    await golden(tester, 'lan_setup');
    final lanBack = find.byKey(const ValueKey('lan-back'));
    expect(tester.getCenter(lanBack).dx, lessThan(48));
    await tester.tap(lanBack);
    await tester.pumpAndSettle();
    await tester.tap(multiplayerBack);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stone-home-page')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    // LAN discovery uses a 400ms deferred completion; drain it after disposal.
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('portrait history and replay import dialogs fit', (tester) async {
    await home(tester);
    await tester.tap(find.byKey(const ValueKey('home-history')));
    await tester.pumpAndSettle();
    expect(find.text('Match history'), findsOneWidget);
    await golden(tester, 'history');
    await tester.tap(find.byKey(const ValueKey('page-back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-import')));
    await tester.pumpAndSettle();
    expect(find.text('Paste replay JSON'), findsOneWidget);
    await golden(tester, 'import');
  });
}
