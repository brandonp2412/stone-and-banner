import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> scrollToAction(WidgetTester tester, String id) async {
  final list = find.byKey(const ValueKey('mobile-action-hub'));
  final category = switch (id) {
    'create-player-offer' || 'create-bank-trade' => 'trade',
    'realm-developments' => 'realm',
    'strategy-hand' => 'cards',
    _ => 'build',
  };
  final tab = find.byKey(ValueKey('match-tab-$category'));
  if (tab.evaluate().isNotEmpty) {
    await tester.tap(tab);
    await tester.pumpAndSettle();
    final close = find.byKey(const ValueKey('trade-close'));
    if (close.evaluate().isNotEmpty) {
      await tester.tap(close);
      await tester.pumpAndSettle();
    }
  }
  if (id == 'strategy-hand' || id == 'realm-developments') return;
  final controller = tester.widget<ListView>(list).controller!;
  controller.jumpTo(0);
  await tester.pump();
  await tester.scrollUntilVisible(
    find.byKey(ValueKey(id)),
    100,
    scrollable: find.descendant(of: list, matching: find.byType(Scrollable)),
  );
  await tester.pumpAndSettle();
}
