import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/main.dart';

void main() {
  testWidgets('local game and LAN room remain separate entry paths', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const StoneBannerApp());
    await tester.pumpAndSettle();
    expect(find.text('New local match'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('home-multiplayer')));
    await tester.tap(find.byKey(const ValueKey('home-multiplayer')));
    await tester.pumpAndSettle();
    expect(find.text('Host or join'), findsOneWidget);
    expect(find.text('Join from invitation'), findsOneWidget);
    expect(find.textContaining('Host game'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('p2p-back')));
    await tester.pumpAndSettle();
    expect(find.text('New local match'), findsOneWidget);
  });
}
