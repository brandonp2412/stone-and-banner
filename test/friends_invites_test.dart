import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/network/friends.dart';
import 'package:stone_and_banner/network/p2p_room.dart';
import 'package:stone_and_banner/ui/friends_page.dart';

void main() {
  final mira = FriendContact('a' * 64, 'Mira');

  Future<FriendsController> withFriend() async {
    final controller = FriendsController(networkEnabled: false);
    await controller.add(mira);
    return controller;
  }

  Widget app(Widget child) => MaterialApp(home: child);

  setUp(
    () => SharedPreferences.setMockInitialValues({
      'gameplay_hints_enabled': false,
    }),
  );

  test('player name persists and is validated', () async {
    final controller = FriendsController(networkEnabled: false);
    addTearDown(controller.dispose);
    await controller.initialize();
    expect(controller.displayName, isNull);
    await controller.setDisplayName('  Bdog ');
    expect(controller.displayName, 'Bdog');
    expect(() => controller.setDisplayName('   '), throwsArgumentError);
    expect(
      () => controller.setDisplayName('x' * (playerNameMaxLength + 1)),
      throwsArgumentError,
    );
    final restored = FriendsController(networkEnabled: false);
    addTearDown(restored.dispose);
    await restored.initialize();
    expect(restored.displayName, 'Bdog');
  });

  test('invites queued before a lobby is online survive a restart', () async {
    final controller = await withFriend();
    addTearDown(controller.dispose);
    await controller.queueInvite(mira);
    expect(controller.isQueued(mira.id), isTrue);
    // No network: the invite stays queued for a retry.
    await controller.flushInvites('c' * 32, 'Bdog');
    controller.stopFlushing();
    expect(controller.isQueued(mira.id), isTrue);
    final restored = FriendsController(networkEnabled: false);
    addTearDown(restored.dispose);
    await restored.initialize();
    expect(restored.queuedInvites.single.id, mira.id);
    await restored.cancelQueuedInvite(mira.id);
    final cleared = FriendsController(networkEnabled: false);
    addTearDown(cleared.dispose);
    await cleared.initialize();
    expect(cleared.queuedInvites, isEmpty);
  });

  test('an invitation back into a lobby the player left is shown', () async {
    final controller = await withFriend();
    final shown = <String>[];
    controller.onInvite = (invite) => shown.add(invite.roomKey);
    final room = 'b' * 32;
    Map<String, Object> invite() => {
      'from': mira.id,
      'name': 'Mira',
      'roomKey': room,
      'expires': DateTime.now()
          .add(const Duration(minutes: 5))
          .millisecondsSinceEpoch,
    };
    controller.receiveInvite(invite());
    controller.join(controller.inbox.single);
    controller.roomActive = true;
    // Answered: a repeat of the same invitation is not offered again.
    controller.receiveInvite(invite());
    expect(shown, [room]);
    // The player leaves; the host invites them straight back.
    controller.forgetRoom(room);
    controller.receiveInvite(invite());
    expect(shown, [room, room]);
    controller.dispose();
  });

  test('an invitation that came during a match is offered after it', () async {
    final controller = await withFriend();
    final shown = <String>[];
    controller.onInvite = (invite) {
      if (!controller.roomActive) shown.add(invite.roomKey);
    };
    controller.roomActive = true;
    controller.receiveInvite({
      'from': mira.id,
      'name': 'Mira',
      'roomKey': 'c' * 32,
      'expires': DateTime.now()
          .add(const Duration(minutes: 5))
          .millisecondsSinceEpoch,
    });
    expect(shown, isEmpty);
    controller.roomActive = false;
    await Future<void>.delayed(Duration.zero);
    expect(shown, ['c' * 32]);
    controller.dispose();
  });

  test('only friends can be queued', () async {
    final controller = FriendsController(networkEnabled: false);
    addTearDown(controller.dispose);
    await controller.queueInvite(mira);
    expect(controller.queuedInvites, isEmpty);
  });

  testWidgets('home friends list starts a lobby to invite', (tester) async {
    final controller = await tester.runAsync(withFriend);
    addTearDown(controller!.dispose);
    FriendContact? started;
    await tester.pumpWidget(
      app(
        FriendsPage(
          controller: controller,
          onStartLobby: (friend) => started = friend,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('friends-player-name')), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('friend-invite-${mira.id}')));
    await tester.pumpAndSettle();
    expect(started?.id, mira.id);
  });

  testWidgets('a connecting lobby queues the invite instead of blocking', (
    tester,
  ) async {
    final controller = await tester.runAsync(withFriend);
    addTearDown(controller!.dispose);
    // A hosted lobby without signalling never gets an invitation key, like
    // one that is still connecting or a device that is offline.
    final room = P2pRoom()..host('Bdog', 3, 42);
    addTearDown(room.dispose);
    expect(room.onlineRoomKey, isNull);
    await tester.pumpWidget(
      app(FriendsPage(controller: controller, hostName: 'Bdog', room: room)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('friend-invite-${mira.id}')));
    await tester.pumpAndSettle();
    // Preferences load on the real event loop.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(controller.isQueued(mira.id), isTrue);
    expect(find.text('Queued'), findsOneWidget);
  });
}
