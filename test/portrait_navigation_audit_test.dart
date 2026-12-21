import 'package:material_ui/material_ui.dart';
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
