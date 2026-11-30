import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/ui/friends_page.dart';
import 'package:stone_and_banner/ui/p2p_room_page.dart';
import 'package:stone_and_banner/ui/match_end_modal.dart';
import 'package:stone_and_banner/ui/match_screen.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/network/p2p_links.dart';
import 'package:stone_and_banner/network/friends.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'gameplay_hints_enabled': false,
    }),
  );
  setUpAll(() async {
    await (FontLoader(
      'NotoSans',
    )..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget app(Widget child) => MaterialApp(
    theme: ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      fontFamily: 'NotoSans',
    ),
    debugShowCheckedModeBanner: false,
    home: child,
  );
  testWidgets('friends persist by identity and can be removed', (tester) async {
    viewport(tester, const Size(393, 852));
    SharedPreferences.setMockInitialValues({
      'multiplayer_friends_v1': ['Mira'],
    });
    final controller = FriendsController(networkEnabled: false);
    addTearDown(controller.dispose);
    final mira = FriendContact('a' * 64, 'Mira');
    final rowan = FriendContact('b' * 64, 'Rowan');
    await tester.pumpWidget(
      app(FriendsPage(controller: controller, suggested: [mira, rowan])),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('friend-add-${mira.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('friend-add-${rowan.id}')));
    await tester.pumpAndSettle();
    expect(controller.contacts.map((f) => f.id), [mira.id, rowan.id]);
    expect(controller.legacy, isEmpty);
    await tester.pumpWidget(
      app(FriendsPage(controller: controller, roomKey: 'c' * 32)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Invite'), findsNWidgets(2));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/friends_page.png'),
    );
    await tester.tap(find.byKey(ValueKey('friend-options-${mira.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('friend-remove')));
    await tester.pumpAndSettle();
    final restored = FriendsController(networkEnabled: false);
    addTearDown(restored.dispose);
    await restored.initialize();
    expect(restored.contacts.single.id, rowan.id);
    expect(restored.id, controller.id);
  });
  testWidgets('first-time invite paste opens join form', (tester) async {
    viewport(tester, const Size(393, 852));
    final link = P2pLinks.roomLink(
      Uri.parse('https://example.com/'),
      '0123456789abcdef0123456789abcdef',
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.getData') return {'text': link};
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(app(const P2pRoomPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('p2p-paste-invite')));
    await tester.pumpAndSettle();
    expect(find.text('Join game'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('p2p-name')))
          .controller!
          .text,
      'Guest',
    );
  });
  testWidgets('saved multiplayer name restored', (tester) async {
    SharedPreferences.setMockInitialValues({'multiplayer_player_name': 'Mira'});
    await tester.pumpWidget(app(const P2pRoomPage()));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('p2p-name')))
          .controller!
          .text,
      'Mira',
    );
  });
  testWidgets('lobby fill and remove bots', (tester) async {
    viewport(tester, const Size(780, 360));
    await tester.pumpWidget(app(const P2pRoomPage()));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/multiplayer_setup_compact.png'),
    );
    await tester.tap(find.byKey(const ValueKey('p2p-host')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('p2p-fill-bots')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Start with 2 bot opponents'), findsOneWidget);
    if (autoUpdateGoldenFiles) {
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/multiplayer_lobby_compact.png'),
      );
    }
    await tester.ensureVisible(find.byKey(const ValueKey('p2p-remove-bots')));
    await tester.tap(find.byKey(const ValueKey('p2p-remove-bots')));
    await tester.pumpAndSettle();
    expect(find.text('Start multiplayer match'), findsOneWidget);
  });
  for (final size in [const Size(393, 852), const Size(780, 360)]) {
    testWidgets('six defeat scores visible at $size', (tester) async {
      viewport(tester, size);
      final state = MatchEngine.newGame([
        'Alice',
        'Bob',
        'Mira',
        'Rowan',
        'Alden',
        'Briar',
      ], 81);
      await tester.pumpWidget(
        app(
          Scaffold(
            body: MatchEndModal(
              state: state,
              winner: 1,
              victory: false,
              onReview: () {},
              onHome: () {},
              onPlayAgain: () {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1200));
      for (final player in state.players) {
        expect(
          find.text(player.id).hitTestable(),
          findsOneWidget,
          reason: player.id,
        );
      }
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/defeat_six_${size.width.toInt()}.png'),
      );
    });
  }
  testWidgets('mobile tabs swipe in both directions', (tester) async {
    viewport(tester, const Size(393, 852));
    await tester.pumpWidget(
      app(
        Scaffold(
          body: MatchView(state: tableWithSupplies(), onEvent: (_) {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final actions = find.byKey(const ValueKey('mobile-action-hub'));
    if (actions.evaluate().isEmpty) {
      await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
      await tester.pumpAndSettle();
    }
    final controller = tester.widget<TabBar>(find.byType(TabBar)).controller!;
    expect(controller.index, 0);

    final gesture = await tester.startGesture(tester.getCenter(actions));
    await gesture.moveBy(const Offset(-25, 0));
    await gesture.moveBy(const Offset(-75, 0));
    await tester.pump();
    expect(controller.offset, allOf(greaterThan(0), lessThan(.5)));
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(controller.index, 0);

    await tester.fling(actions, const Offset(-250, 0), 900);
    await tester.pumpAndSettle();
    expect(controller.index, 1);
    await tester.fling(actions, const Offset(-250, 0), 900);
    await tester.pumpAndSettle();
    expect(controller.index, 2);
    expect(find.byTooltip('Cards'), findsNothing);
    expect(find.text('Town Developments'), findsNothing);
    expect(find.byKey(const ValueKey('realm-developments')), findsOneWidget);
    await tester.fling(actions, const Offset(250, 0), 900);
    await tester.pumpAndSettle();
    expect(controller.index, 1);
    await tester.fling(actions, const Offset(250, 0), 900);
    await tester.pumpAndSettle();
    expect(controller.index, 0);
  });
}
