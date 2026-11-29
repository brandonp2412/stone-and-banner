import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/network/friends.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // This transport test uses an actual loopback server.
  HttpOverrides.global = null;

  test(
    'presence uses authenticated lookups and clears on disconnect',
    () async {
      SharedPreferences.setMockInitialValues({});
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final friend = FriendContact('a' * 64, 'Mira');
      var result = true;
      var requests = 0;
      String? secret;
      WebSocket? socket;
      server.listen((request) async {
        if (WebSocketTransformer.isUpgradeRequest(request)) {
          socket = await WebSocketTransformer.upgrade(request);
          socket!.listen((event) {
            final message = jsonDecode(event as String);
            if (message['op'] == 'auth') {
              secret = message['secret'] as String;
              socket!.add(jsonEncode({'op': 'ready'}));
            }
          });
        } else {
          requests++;
          final body = jsonDecode(await utf8.decoder.bind(request).join());
          final authenticated =
              request.headers.value('Authorization') == 'Bearer $secret';
          if (!authenticated || !(body['ids'] as List).contains(friend.id)) {
            request.response.statusCode = 403;
          } else {
            request.response.write(
              jsonEncode({
                'presence': {friend.id: result},
              }),
            );
          }
          await request.response.close();
        }
      });
      final controller = FriendsController(
        networkEnabled: true,
        endpoint: 'ws://127.0.0.1:${server.port}/friends/',
      );
      addTearDown(controller.dispose);
      addTearDown(() async {
        await socket?.close();
      });
      Future<void> until(bool Function() predicate) async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (!predicate()) {
          if (DateTime.now().isAfter(deadline)) {
            fail('Timed out waiting for presence; requests=$requests');
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }

      await controller.add(friend);
      expect(controller.presenceOf(friend.id), FriendPresence.unknown);
      controller.startPresence();
      await until(
        () => controller.presenceOf(friend.id) == FriendPresence.online,
      );
      result = false;
      await controller.add(friend);
      await until(
        () => controller.presenceOf(friend.id) == FriendPresence.offline,
      );
      controller.setForeground(false);
      expect(controller.presenceOf(friend.id), FriendPresence.unknown);
      controller.stopPresence();
      controller.setForeground(true);
      await until(() => controller.online);
      final previousRequests = requests;
      await controller.add(friend);
      expect(requests, previousRequests);
      controller.setForeground(false);
    },
  );
}
