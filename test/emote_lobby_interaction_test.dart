import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/ui/match_screen.dart';
import 'package:stone_and_banner/ui/p2p_room_page.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

void main() {
  setUpAll(() async {
    await (FontLoader(
      'NotoSans',
    )..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'gameplay_hints_enabled': false,
    }),
  );
  Widget app(Widget child) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(fontFamily: 'NotoSans', brightness: Brightness.dark),
    home: child,
  );
  testWidgets(
    'expanded menu sends sunglasses and hurry up on compact display',
    (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final sent = <String>[];
      final state = tableWithSupplies();
      await tester.runAsync(loadTabletopArt);
      await tester.pumpWidget(
        app(
          MatchView(
            state: state,
            online: true,
            viewingSeat: 0,
            observing: true,
            onEvent: (_) {},
            onEmote: sent.add,
          ),
        ),
      );
      for (final emoji in ['😎', '👉⌚']) {
        await tester.tap(find.byKey(const ValueKey('match-react')));
        await tester.pumpAndSettle();
        final option = find.byKey(ValueKey('emote-$emoji'));
        await tester.ensureVisible(option);
        await tester.pumpAndSettle();
        await tester.tap(option);
        await tester.pumpAndSettle();
      }
      expect(sent, ['😎', '👉⌚']);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'newly connected lobby player gets a visible, nonblocking alert',
    (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app(const P2pRoomPage()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('p2p-host')));
      await tester.pumpAndSettle();
      final dynamic page = tester.state(find.byType(P2pRoomPage));
      final dynamic room = page.room;
      room.players = <String>['Host', 'Mira'];
      room.connectedPlayers = <bool>[true, true];
      room.notifyListeners();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Mira joined the lobby'), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
      expect(find.byKey(const ValueKey('lobby-player-1')), findsOneWidget);
      expect(
        tester
            .getRect(find.text('Mira joined the lobby'))
            .overlaps(tester.getRect(find.byKey(const ValueKey('p2p-start')))),
        isFalse,
      );
      room.notifyListeners();
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Mira joined the lobby'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
