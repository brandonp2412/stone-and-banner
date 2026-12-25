import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/ui/p2p_room_page.dart';

void main() {
  for (final size in [
    const Size(393, 1100),
    const Size(844, 390),
    const Size(1440, 1000),
  ]) {
    Future<dynamic> open(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(home: P2pRoomPage(enableSignalling: false)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('p2p-host')));
      await tester.pumpAndSettle();
      final dynamic page = tester.state(find.byType(P2pRoomPage));
      return page.room;
    }

    Map<String, Rect> anchors(WidgetTester tester) => {
      for (final id in [
        'p2p-fill-bots',
        'bot-difficulty-easy',
        'lobby-player-0',
        'lobby-player-1',
        'lobby-player-2',
      ])
        // The banner can shorten a list until its last items are not built.
        if (find.byKey(ValueKey(id)).evaluate().isNotEmpty)
          id: tester.getRect(find.byKey(ValueKey(id))),
    };

    testWidgets('host lobby holds still while it fills at $size', (
      tester,
    ) async {
      final room = await open(tester);
      final before = anchors(tester);
      expect(before, hasLength(5));
      final start = tester.getRect(find.byKey(const ValueKey('p2p-start')));

      Future<void> check(String step) async {
        room.notifyListeners();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final now = anchors(tester);
        expect(now, contains('lobby-player-0'), reason: step);
        for (final MapEntry(:key, :value) in now.entries) {
          expect(value, before[key], reason: '$step: $key');
        }
        if (room.message == null) expect(now, hasLength(5), reason: step);
      }

      room.signallingPreparing = true;
      await check('preparing invitation');
      room.signallingPreparing = false;
      room.roomLink = 'https://example.com/#room';
      await check('invitation ready');
      expect(find.byKey(const ValueKey('p2p-copy-invite')), findsOneWidget);
      room.signallingError = 'Invitation service reconnecting automatically…';
      await check('signalling error');
      room.players = <String>['Host', 'Mira'];
      room.connectedPlayers = <bool>[true, true];
      await check('player joined');
      room.players = <String>['Host'];
      room.connectedPlayers = <bool>[true];
      room.setBotCount(2);
      await check('bots added');
      expect(tester.getRect(find.byKey(const ValueKey('p2p-start'))), start);
      room.message = 'Could not connect invited guest';
      await check('status banner');
      expect(find.text('Could not connect invited guest'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
    });
  }
}
