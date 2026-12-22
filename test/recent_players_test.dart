import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/network/friends.dart';
import 'package:stone_and_banner/network/p2p_room.dart';
import 'package:stone_and_banner/ui/friends_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('recent opponents persist, deduplicate and move to the front', () async {
    final friends = FriendsController(networkEnabled: false);
    await friends.initialize();
    final a = FriendContact('a' * 64, 'Mira');
    final b = FriendContact('b' * 64, 'Rowan');
    await friends.recordRecentPlayers([
      a,
      b,
      a,
      FriendContact(friends.id!, 'Me'),
      const FriendContact('bad', 'Invalid'),
    ]);
    await friends.recordRecentPlayers([FriendContact(b.id, 'Rowan renamed')]);
    expect(friends.recentPlayers.map((p) => p.id), [b.id, a.id]);
    friends.dispose();
    final restored = FriendsController(networkEnabled: false);
    addTearDown(restored.dispose);
    await restored.initialize();
    expect(restored.recentPlayers.map((p) => p.name), [
      'Rowan renamed',
      'Mira',
    ]);
    await restored.recordRecentPlayers([
      for (var i = 0; i < 55; i++)
        FriendContact(i.toRadixString(16).padLeft(64, '0'), 'Player $i'),
    ]);
    expect(restored.recentPlayers, hasLength(50));
  });

  test(
    'removing a friend also removes them from recently played with',
    () async {
      final friends = FriendsController(networkEnabled: false);
      await friends.initialize();
      final a = FriendContact('a' * 64, 'Mira');
      final b = FriendContact('b' * 64, 'Rowan');
      await friends.recordRecentPlayers([a, b]);
      await friends.add(a);
      expect(friends.contacts.map((c) => c.id), [a.id]);
      await friends.remove(a.id);
      expect(friends.contacts, isEmpty);
      expect(friends.recentPlayers.map((p) => p.id), [b.id]);
      // The removal is persisted too.
      friends.dispose();
      final restored = FriendsController(networkEnabled: false);
      addTearDown(restored.dispose);
      await restored.initialize();
      expect(restored.recentPlayers.map((p) => p.id), [b.id]);
      // Playing together again re-adds Mira to the front.
      await restored.recordRecentPlayers([a]);
      expect(restored.recentPlayers.map((p) => p.id), [a.id, b.id]);
    },
  );

  test('room only reports connected human opponents in a started match', () {
    final room = P2pRoom();
    addTearDown(room.dispose);
    room.players = ['Me', 'Mira', 'Bot', 'Disconnected', 'Legacy'];
    room.connectedPlayers = [true, true, true, false, true];
    room.seat = 0;
    room.connected = true;
    room.botSeats.add(2);
    room.friendIds.addAll({0: 'a' * 64, 1: 'b' * 64, 2: 'c' * 64, 3: 'd' * 64});
    expect(room.playedWith, isEmpty);
    room.started = true;
    expect(room.playedWith.single.name, 'Mira');
    room.connected = false;
    expect(room.playedWith, isEmpty);
  });

  testWidgets('recent players can become friends without duplicate entries', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final friends = FriendsController(networkEnabled: false);
    addTearDown(friends.dispose);
    final a = FriendContact('a' * 64, 'Mira');
    final b = FriendContact('b' * 64, 'Rowan');
    final c = FriendContact('c' * 64, 'Alden');
    await friends.recordRecentPlayers([a, b, c]);
    await friends.add(c);
    final boundary = GlobalKey();
    Widget page({List<FriendContact> suggested = const []}) => RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          useMaterial3: true,
          fontFamily: 'NotoSans',
        ),
        home: FriendsPage(controller: friends, suggested: suggested),
      ),
    );
    await tester.pumpWidget(page(suggested: [b]));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('friend-add-${b.id}')), findsOneWidget);
    expect(find.byKey(ValueKey('friend-add-${c.id}')), findsNothing);
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.text('Recently played with'), findsOneWidget);
    expect(tester.takeException(), isNull);
    if (Platform.environment['CAPTURE_RECENT_PLAYERS'] == '1') {
      await tester.runAsync(() async {
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final img = await render.toImage(pixelRatio: 1);
        try {
          final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
          await File('/tmp/stone-recent-players.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          img.dispose();
        }
      });
    }
    await tester.tap(find.byKey(ValueKey('friend-add-${a.id}')));
    await tester.pumpAndSettle();
    expect(friends.contacts.map((p) => p.id), contains(a.id));
    expect(find.byKey(ValueKey('friend-add-${a.id}')), findsNothing);
    expect(find.byKey(ValueKey('friend-add-${b.id}')), findsOneWidget);
  });
}
