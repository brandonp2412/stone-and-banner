// Shared portrait (393x852, dark theme) fixtures used by several widget tests.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';
import 'package:stone_and_banner/ui/resource_icon.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

Future<void> portraitSetup(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
  await tester.runAsync(loadResourceIcons);
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> renderMatch(WidgetTester tester, {MatchState? state}) async {
  await tester.runAsync(loadTabletopArt);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        fontFamily: 'NotoSans',
      ),
      home: Scaffold(
        body: MatchView(state: state ?? tableWithSupplies(), onEvent: (_) {}),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> preloadCrest(WidgetTester tester) async {
  await tester.runAsync(
    () => precacheImage(
      const AssetImage('assets/art/stone_banner_crest.jpg'),
      tester.element(find.byType(MaterialApp)),
    ),
  );
  await tester.pump();
}

Future<void> golden(WidgetTester tester, String filename) async {
  if (filename == 'home' || filename == 'import') {
    await preloadCrest(tester);
  }
  expect(tester.takeException(), isNull);
}
