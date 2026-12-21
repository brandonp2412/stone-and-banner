import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/main.dart';
import 'package:stone_and_banner/network/friends.dart';

void main() {
  final mira = FriendContact('a' * 64, 'Mira');

  setUp(
    () => SharedPreferences.setMockInitialValues({
      'gameplay_hints_enabled': false,
      playerNameKey: 'Ari',
    }),
  );

  Future<FriendsController> openApp(WidgetTester tester) async {
    final friends = FriendsController(networkEnabled: false);
    await friends.add(mira);
    await tester.pumpWidget(StoneBannerApp(friends: friends));
    await tester.pumpAndSettle();
    addTearDown(() async {
      // Close the app and let its notices and timers run out.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
    return friends;
  }

  // What the friends server sends when Mira invites this player.
  void miraInvites(FriendsController friends, String room) =>
      friends.receiveInvite({
        'from': mira.id,
        'name': 'Mira',
        'roomKey': room,
        'expires': DateTime.now()
            .add(const Duration(minutes: 5))
            .millisecondsSinceEpoch,
      });

  Future<void> leaveLobby(WidgetTester tester) async {
    await tester.pageBack();
    await tester.pumpAndSettle();
    final confirm = find.bySemanticsIdentifier('p2p-confirm-leave');
    if (confirm.evaluate().isNotEmpty) {
      await tester.tap(confirm);
      await tester.pumpAndSettle();
    }
  }

  Finder join() => find.bySemanticsIdentifier('friend-invite-join');

  testWidgets('a host can invite a player straight back after they leave', (
    tester,
  ) async {
    final friends = await openApp(tester);
    final room = 'b' * 32;

    miraInvites(friends, room);
    await tester.pumpAndSettle();
    await tester.tap(join());
    await tester.pumpAndSettle();
    expect(join(), findsNothing);

    await leaveLobby(tester);
    miraInvites(friends, room);
    await tester.pumpAndSettle();
    expect(join(), findsOneWidget);
  });

  testWidgets('an invitation that comes while in a lobby is offered after', (
    tester,
  ) async {
    final friends = await openApp(tester);

    miraInvites(friends, 'b' * 32);
    await tester.pumpAndSettle();
    await tester.tap(join());
    await tester.pumpAndSettle();

    miraInvites(friends, 'c' * 32);
    await tester.pumpAndSettle();
    expect(join(), findsNothing);

    await leaveLobby(tester);
    expect(join(), findsOneWidget);
  });
}
