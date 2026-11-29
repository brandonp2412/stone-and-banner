import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/network/friends.dart';
import 'package:stone_and_banner/ui/friends_page.dart';
import 'package:flutter/services.dart';

class _PresenceController extends FriendsController {
  _PresenceController() : super(networkEnabled: false);
  final statuses = <String, FriendPresence>{};

  @override
  FriendPresence presenceOf(String id) =>
      statuses[id] ?? FriendPresence.unknown;

  void change(String id, FriendPresence status) {
    statuses[id] = status;
    notifyListeners();
  }
}

void main() {
  testWidgets('friend presence updates without reopening the page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await (FontLoader(
      'NotoSans',
    )..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final friends = _PresenceController();
    addTearDown(friends.dispose);
    final a = FriendContact('a' * 64, 'Mira');
    final b = FriendContact('b' * 64, 'Rowan');
    final c = FriendContact('c' * 64, 'Tyla');
    await friends.add(a);
    await friends.add(b);
    await friends.add(c);
    friends.change(a.id, FriendPresence.online);
    friends.change(b.id, FriendPresence.offline);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          brightness: Brightness.dark,
          fontFamily: 'NotoSans',
          useMaterial3: true,
        ),
        debugShowCheckedModeBanner: false,
        home: FriendsPage(controller: friends, roomKey: 'd' * 32),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('Unknown'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/friend_presence.png'),
    );
    friends.change(a.id, FriendPresence.offline);
    friends.change(b.id, FriendPresence.online);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('Mira'),
          matching: find.byType(ListTile),
        ),
        matching: find.text('Offline'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('Rowan'),
          matching: find.byType(ListTile),
        ),
        matching: find.text('Online'),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });
}
