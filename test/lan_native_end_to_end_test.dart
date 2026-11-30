import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/network/lan_client.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/engine/heuristic_ai.dart';
import 'package:stone_and_banner/network/lan_host.dart';
import 'package:stone_and_banner/network/room_host.dart';

Future<void> until(bool Function() ready) async {
  for (var i = 0; i < 120; i++) {
    if (ready()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  throw TimeoutException('LAN host/client never reached expected state');
}

void main() {
  test(
    'LAN pauses for a missing player and recovers the same seats after restart',
    () async {
      Map<String, dynamic>? checkpoint;
      var server = await LanHostServer.start(
        bindAddress: '127.0.0.1',
        advertise: false,
        shuffleTurns: false,
        onCheckpoint: (room) => checkpoint = Map<String, dynamic>.from(
          jsonDecode(jsonEncode(room.toPrivateJson())) as Map,
        ),
      );
      final clients = List.generate(3, (_) => LanRoomClient());
      addTearDown(() async {
        for (final client in clients) {
          client.dispose();
        }
        await server.close();
      });
      final port = server.port;
      final url = 'ws://127.0.0.1:$port/room';
      final host = clients[0];
      host.host(url, 'Alice', 3, 42);
      await until(() => host.room != null);
      clients[1].join(url, 'Bob', host.room!);
      clients[2].join(url, 'Carol', host.room!);
      await until(() => host.connectedPlayers.length == 3);
      host.start();
      await until(() => clients.every((client) => client.game != null));
      final first = MatchEngine.legalVertices(host.game!).first;
      host.dispatch(PlaceVillage(first));
      await until(() => clients.every((client) => client.version == 1));

      final code = host.room!;
      final token = clients[2].token!;
      clients[2].dispose();
      clients[2] = LanRoomClient();
      await until(() => host.paused && clients[1].paused);
      await until(() => host.turnSecondsRemaining != null);
      final frozen = host.turnSecondsRemaining;
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(host.turnSecondsRemaining, frozen);
      expect(clients[1].turnSecondsRemaining, frozen);

      clients[2].resume(url, code, token);
      await until(
        () => clients.every((client) => !client.paused && client.connected),
      );
      expect(host.turnSecondsRemaining, closeTo(frozen!, 1));
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(host.turnSecondsRemaining, lessThan(frozen));
      clients[2].dispose();
      clients[2] = LanRoomClient();
      await until(() => host.paused && clients[1].paused);

      final wire = WebSocketChannel.connect(Uri.parse(url));
      addTearDown(() async => wire.sink.close());
      final welcome = Completer<void>();
      final ack = Completer<Map<String, dynamic>>();
      final subscription = wire.stream.listen((raw) {
        final message = Map<String, dynamic>.from(
          jsonDecode(raw as String) as Map,
        );
        if (message['op'] == 'welcome') welcome.complete();
        if (message['op'] == 'ack') ack.complete(message);
      });
      addTearDown(subscription.cancel);
      await wire.ready;
      wire.sink.add(
        jsonEncode({'op': 'resume', 'room': code, 'token': host.token}),
      );
      await welcome.future;
      final edge = MatchEngine.legalEdges(host.game!).first;
      wire.sink.add(
        jsonEncode({
          'op': 'move',
          'id': 'paused-move',
          'base': 1,
          'event': PlaceRoad(edge).toJson(),
        }),
      );
      expect((await ack.future)['ok'], false);
      await wire.sink.close();

      final recoveredHost = HostedRoom.fromPrivateJson(checkpoint!);
      await server.close();
      await until(() => !clients[1].connected);
      server = await LanHostServer.start(
        bindAddress: '127.0.0.1',
        advertise: false,
        port: port,
        restoredRoom: recoveredHost,
      );
      host.resume(url, code, recoveredHost.seats.first.token);
      await until(() => host.connected && host.paused);
      clients[1].reconnect();
      clients[2].resume(url, code, token);
      await until(
        () => clients.every(
          (client) => client.connected && !client.paused && client.version == 1,
        ),
      );
      host.dispatch(PlaceRoad(edge));
      await until(() => clients.every((client) => client.version == 2));
    },
  );

  for (final difficulty in [BotDifficulty.easy, BotDifficulty.medium]) {
    test('LAN synchronizes and plays ${difficulty.label} bots', () async {
      final server = await LanHostServer.start(
        bindAddress: '127.0.0.1',
        advertise: false,
        shuffleTurns: false,
      );
      final host = LanRoomClient(), guest = LanRoomClient();
      addTearDown(() async {
        host.dispose();
        guest.dispose();
        await server.close();
      });
      final url = 'ws://127.0.0.1:${server.port}/room';
      host.host(url, 'Host', 3, 42);
      await until(() => host.room != null);
      guest.join(url, 'Guest', host.room!);
      await until(() => host.players.length == 2 && guest.seat != null);
      expect(guest.botDifficulty, BotDifficulty.hard);
      guest.setBotDifficulty(BotDifficulty.easy);
      await until(() => guest.error != null);
      expect(host.botDifficulty, BotDifficulty.hard);
      host.setBots(1);
      host.setBotDifficulty(difficulty);
      await until(
        () =>
            host.botDifficulty == difficulty &&
            guest.botDifficulty == difficulty &&
            host.botCount == 1,
      );
      host.start();
      await until(() => host.game != null && guest.game != null);
      host.setBotDifficulty(BotDifficulty.hard);
      await until(() => host.error != null);
      expect(guest.botDifficulty, difficulty);
      host.dispatch(PlaceVillage(MatchEngine.legalVertices(host.game!).first));
      await until(() => host.version == 1 && !host.pending);
      host.dispatch(PlaceRoad(MatchEngine.legalEdges(host.game!).first));
      await until(() => guest.version == 2);
      guest.dispatch(
        PlaceVillage(MatchEngine.legalVertices(guest.game!).first),
      );
      await until(() => guest.version == 3 && !guest.pending);
      final before = guest.game!;
      final road = PlaceRoad(MatchEngine.legalEdges(before).first);
      // Public setup geometry contains all inputs used by the bot's draft.
      final next = MatchEngine.apply(before, road);
      final expected =
          HeuristicAi(difficulty: difficulty).choose(next)! as PlaceVillage;
      expect(
        expected.vertex,
        isNot((const HeuristicAi().choose(next)! as PlaceVillage).vertex),
      );
      guest.dispatch(road);
      await until(() => host.version >= 5);
      expect(host.game!.sites[expected.vertex]?.owner, 2);
      expect(host.botDifficulty, difficulty);
    });
  }

  test(
    'in-app LAN host accepts real TCP clients, starts match, syncs state',
    () async {
      final server = await LanHostServer.start(
        bindAddress: '127.0.0.1',
        advertise: false,
      );
      final clients = [LanRoomClient(), LanRoomClient(), LanRoomClient()];
      addTearDown(() async {
        for (final client in clients) {
          client.dispose();
        }
        await server.close();
      });
      final url = 'ws://127.0.0.1:${server.port}/room';
      clients[0].host(url, 'Alice', 3, 42);
      await until(() => clients[0].room != null);
      final code = clients[0].room!;
      clients[1].join(url, 'Bob', code);
      clients[2].join(url, 'Carol', code);
      await until(() => clients.every((client) => client.players.length == 3));
      expect(clients.map((client) => client.seat).toList(), [0, 1, 2]);
      expect(clients[0].connectedPlayers, [true, true, true]);
      clients[0].start();
      await until(() => clients.every((client) => client.game != null));
      expect(clients[0].game!.board.tiles.length, 19);
      expect(clients[1].game!.board.tiles, clients[0].game!.board.tiles);
      expect(clients[2].game!.players.length, 3);
    },
  );

  test('LAN host can fill empty seats with the existing AI and play', () async {
    final server = await LanHostServer.start(
      bindAddress: '127.0.0.1',
      advertise: false,
      shuffleTurns: false,
    );
    final host = LanRoomClient();
    addTearDown(() async {
      host.dispose();
      await server.close();
    });
    host.host('ws://127.0.0.1:${server.port}/room', 'Host', 3, 47);
    await until(() => host.room != null);
    host.setBots(2);
    await until(() => host.botCount == 2);
    host.start();
    await until(() => host.game != null);
    expect(host.players.length, 3);
    expect(host.botSeats, [1, 2]);
    host.dispatch(PlaceVillage(MatchEngine.legalVertices(host.game!).first));
    await until(() => host.version == 1 && !host.pending);
    host.dispatch(PlaceRoad(MatchEngine.legalEdges(host.game!).first));
    await until(() => host.version >= 4);
    expect(host.game!.events.length, greaterThanOrEqualTo(0));
    expect(host.error, isNull);
  });
  test('LAN clock survives same-turn moves and reconnects', () async {
    final server = await LanHostServer.start(
      bindAddress: '127.0.0.1',
      advertise: false,
      shuffleTurns: false,
    );
    final host = LanRoomClient();
    final guest = LanRoomClient();
    final recovered = LanRoomClient();
    addTearDown(() async {
      host.dispose();
      guest.dispose();
      recovered.dispose();
      await server.close();
    });
    final url = 'ws://127.0.0.1:${server.port}/room';
    host.host(url, 'Alice', 3, 42);
    await until(() => host.room != null);
    guest.join(url, 'Bob', host.room!);
    await until(() => host.players.length == 2 && guest.token != null);
    host.setBots(1);
    await until(() => host.botCount == 1);
    host.start();
    await until(() => guest.game != null && host.game != null);
    expect(host.turnSecondsRemaining, inInclusiveRange(88, 90));
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    final before = host.turnSecondsRemaining!;
    expect(before, lessThan(89));
    host.dispatch(PlaceVillage(MatchEngine.legalVertices(host.game!).first));
    await until(() => host.version == 1 && guest.version == 1);
    expect(host.turnSecondsRemaining!, lessThanOrEqualTo(before));
    recovered.resume(url, host.room!, guest.token!);
    await until(() => recovered.game != null && recovered.seat == 1);
    expect(recovered.turnSecondsRemaining!, lessThan(89));
    expect(
      (recovered.turnSecondsRemaining! - host.turnSecondsRemaining!).abs(),
      lessThanOrEqualTo(1),
    );
    expect(recovered.game!.sites.keys, guest.game!.sites.keys);
    for (final key in guest.game!.sites.keys) {
      expect(recovered.game!.sites[key]!.owner, guest.game!.sites[key]!.owner);
      expect(
        recovered.game!.sites[key]!.structure,
        guest.game!.sites[key]!.structure,
      );
    }
    host.dispatch(PlaceRoad(MatchEngine.legalEdges(host.game!).first));
    await until(() => host.version == 2 && recovered.version == 2);
    expect(recovered.turnSecondsRemaining, inInclusiveRange(88, 90));
  });
}
