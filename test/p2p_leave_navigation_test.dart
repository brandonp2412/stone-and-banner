import 'dart:convert';

import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/network/p2p_room.dart';
import 'package:stone_and_banner/network/room_host.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/ui/p2p_room_page.dart';

void main() {
  testWidgets('host player count is restored when multiplayer reopens', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: P2pRoomPage()));
    await tester.pumpAndSettle();
    bool selected(int count) => tester
        .widget<ChoiceChip>(find.byKey(ValueKey('p2p-seats-$count')))
        .selected;
    expect(selected(3), isTrue);

    await tester.tap(find.byKey(const ValueKey('p2p-seats-5')));
    await tester.pumpAndSettle();
    expect(selected(5), isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const MaterialApp(home: P2pRoomPage()));
    await tester.pumpAndSettle();
    expect(selected(5), isTrue);
  });

  testWidgets(
    'multiplayer opens on the saved player count in its first frame',
    (tester) async {
      SharedPreferences.setMockInitialValues({'multiplayer_host_seats': 4});
      await P2pRoomPage.restoreHostSeats();
      await tester.pumpWidget(const MaterialApp(home: P2pRoomPage()));
      bool selected(int count) => tester
          .widget<ChoiceChip>(find.byKey(ValueKey('p2p-seats-$count')))
          .selected;
      // No settling: the very first frame must already show 4, not 3.
      expect(selected(4), isTrue);
      expect(selected(3), isFalse);
      await tester.pumpAndSettle();
      expect(selected(4), isTrue);
    },
  );

  testWidgets(
    'disconnect confirmation replaces overlay and never covers results',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const MaterialApp(home: P2pRoomPage()));
      await tester.pumpAndSettle();
      final dynamic page = tester.state(find.byType(P2pRoomPage));
      final P2pRoom room = page.room;
      final hosted = HostedRoom('ABCD1234', 3, 123);
      hosted.join('Host').connected = true;
      hosted.join('Ben').connected = true;
      hosted.join('Cora').connected = true;
      hosted.start(0);
      room.restoreHost(jsonEncode(hosted.toPrivateJson()));
      await tester.pump();
      expect(room.paused, isTrue);
      expect(find.text('Player disconnected'), findsOneWidget);
      final before = find.byType(ModalBarrier).evaluate().length;
      await tester.tap(find.byKey(const ValueKey('p2p-request-leave')));
      await tester.pumpAndSettle();
      expect(find.text('Player disconnected'), findsNothing);
      expect(find.text('Leave multiplayer?'), findsOneWidget);
      expect(find.byType(ModalBarrier).evaluate().length, before);
      await tester.tap(find.byKey(const ValueKey('p2p-stay')));
      await tester.pumpAndSettle();
      expect(find.text('Player disconnected'), findsOneWidget);
      room.replaceHostStateForTest(
        (s) => s.copyWith(phase: MatchPhase.finished),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Player disconnected'), findsNothing);
      expect(find.text('Leave multiplayer?'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('back navigation cannot silently terminate an active host room', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              key: const ValueKey('fixture-open-multiplayer'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const P2pRoomPage()),
              ),
              child: const Text('Open multiplayer'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('fixture-open-multiplayer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('p2p-host')));
    await tester.pumpAndSettle();
    expect(find.textContaining('P2P room'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Leave multiplayer?'), findsOneWidget);
    expect(find.textContaining('P2P room'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('p2p-stay')));
    await tester.pumpAndSettle();
    expect(find.text('Leave multiplayer?'), findsNothing);
    expect(find.textContaining('P2P room'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('p2p-confirm-leave')));
    await tester.pumpAndSettle();
    expect(find.text('Open multiplayer'), findsOneWidget);
  });
}
