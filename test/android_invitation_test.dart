import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/main.dart';
import 'package:stone_and_banner/network/p2p_links.dart';
import 'package:stone_and_banner/ui/p2p_room_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('stone_and_banner/invitations');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final origin = Uri.parse('https://brandonp2412.github.io/stone-and-banner/');
  final invitation = P2pLinks.link(origin, {
    'type': 'offer',
    'room': '01234567',
    'peer': 'abcdefgh1234',
    'sdp': 'test',
  });
  final queue = <String>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    queue.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'takePending');
      final pending = queue.toList();
      queue.clear();
      return pending;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> warmLink(WidgetTester tester, String link) async {
    queue.add(link);
    // A real incoming Android Intent signals the channel to drain its queue.
    final done = messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('available'),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
    await done;
    await tester.pumpAndSettle();
  }

  testWidgets('cold invite opens the actual join form', (tester) async {
    await tester.pumpWidget(
      StoneBannerApp(initialAndroidInvites: [invitation]),
    );
    await tester.pumpAndSettle();
    expect(find.byType(P2pRoomPage), findsOneWidget);
    expect(find.byKey(const ValueKey('p2p-join')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('p2p-name')))
          .controller!
          .text,
      'Guest',
    );
  });

  testWidgets('warm invite reuses an existing multiplayer setup', (
    tester,
  ) async {
    await tester.pumpWidget(const StoneBannerApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-multiplayer')));
    await tester.pumpAndSettle();
    expect(find.byType(P2pRoomPage), findsOneWidget);
    await warmLink(tester, invitation);
    expect(find.byType(P2pRoomPage, skipOffstage: false), findsOneWidget);
    expect(find.byKey(const ValueKey('p2p-join')), findsOneWidget);
  });

  testWidgets('warm invite opens from home without manual paste', (
    tester,
  ) async {
    await tester.pumpWidget(const StoneBannerApp());
    await tester.pumpAndSettle();
    await warmLink(tester, invitation);
    expect(find.byKey(const ValueKey('p2p-join')), findsOneWidget);
  });
}
