import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/engine/bot_emotes.dart';
import 'package:stone_and_banner/engine/heuristic_ai.dart';
import 'package:stone_and_banner/network/p2p_room.dart';

void main() {
  test('obsolete text packets cannot replace valid emotes', () {
    final room = P2pRoom(enableSignalling: false);
    addTearDown(room.dispose);
    room.started = true;
    room.players = ['Host', 'Guest'];
    room.receiveGuestMessageForTest({'op': 'emote', 'seat': 0, 'emoji': '😤'});
    expect(room.emote, '😤');
    final serial = room.emoteSerial;
    room.receiveGuestMessageForTest({
      'op': 'chat',
      'seat': 0,
      'text': 'old client',
    });
    room.receiveGuestMessageForTest({
      'op': 'emote',
      'seat': 0,
      'emoji': 'arbitrary text',
    });
    expect(room.emoteSerial, serial);
    expect(room.emote, '😤');
  });

  test('host publishes only the seeded bot reply, if any', () async {
    final room = P2pRoom();
    addTearDown(room.dispose);
    final seed = Iterable<int>.generate(
      100,
    ).firstWhere((seed) => BotEmotes.reply(seed, {1, 2}, 0, '😤', 1) != null);
    room.host('Host', 3, seed);
    room.setBotCount(2);
    room.start();
    final serial = room.emoteSerial;
    final reply = BotEmotes.reply(
      room.authoritativeStateForTest!.board.seed,
      room.botSeats,
      0,
      '😤',
      serial + 1,
    )!;
    room.sendEmote('😤');
    expect(room.emoteSeat, 0);
    expect(room.emoteSerial, serial + 1);
    await Future<void>.delayed(reply.delay + const Duration(milliseconds: 100));
    expect(room.emoteSeat, reply.seat);
    expect(room.emote, reply.emoji);
    expect(room.emoteSerial, serial + 2);
  });

  test('host leaves an emote unanswered when seeded bots abstain', () async {
    final room = P2pRoom();
    addTearDown(room.dispose);
    final seed = Iterable<int>.generate(
      100,
    ).firstWhere((seed) => BotEmotes.reply(seed, {1, 2}, 0, '👋', 1) == null);
    room.host('Host', 3, seed);
    room.setBotCount(2);
    room.start();
    room.sendEmote('👋');
    await Future<void>.delayed(const Duration(seconds: 4));
    expect(room.emoteSerial, 1);
    expect(room.emoteSeat, 0);
  });

  test('P2P recovers the checkpoint and waits for disconnected humans', () {
    String? checkpoint;
    final original = P2pRoom(onCheckpoint: (saved) => checkpoint = saved);
    addTearDown(original.dispose);
    original.host('Host', 3, 42);
    original.setBotCount(2);
    original.start();
    original.dispatch(
      PlaceVillage(MatchEngine.legalVertices(original.game!).first),
    );
    final saved = Map<String, dynamic>.from(jsonDecode(checkpoint!) as Map);
    final restored = P2pRoom();
    addTearDown(restored.dispose);
    restored.restoreHost(checkpoint!);
    expect(restored.roomId, original.roomId);
    expect(restored.version, 1);
    expect(restored.botSeats, {1, 2});
    expect(restored.paused, false);

    final withHuman = P2pRoom();
    addTearDown(withHuman.dispose);
    withHuman.restoreHost(
      jsonEncode({
        ...saved,
        'bots': [2],
      }),
    );
    expect(withHuman.connectedPlayers, [true, false, true]);
    expect(withHuman.paused, true);
    withHuman.dispatch(
      PlaceRoad(MatchEngine.legalEdges(withHuman.game!).first),
    );
    expect(withHuman.version, 1);
  });

  for (final difficulty in [BotDifficulty.easy, BotDifficulty.medium]) {
    test('P2P host actually plays ${difficulty.label} bot moves', () async {
      final room = P2pRoom(botMoveDelay: const Duration(milliseconds: 2));
      addTearDown(room.dispose);
      room.host('Host', 3, 42);
      expect(room.botDifficulty, BotDifficulty.hard);
      room.setBotCount(2);
      room.setBotDifficulty(difficulty);
      room.start();
      expect(() => room.setBotDifficulty(BotDifficulty.hard), throwsStateError);
      room.dispatch(PlaceVillage(MatchEngine.legalVertices(room.game!).first));
      final before = room.authoritativeStateForTest!;
      final road = PlaceRoad(MatchEngine.legalEdges(before).first);
      final next = MatchEngine.apply(before, road);
      final expected = HeuristicAi(difficulty: difficulty).choose(next)!;
      expect(
        expected.toJson(),
        isNot(const HeuristicAi().choose(next)!.toJson()),
      );
      room.dispatch(road);
      await room.aiSettled.timeout(const Duration(seconds: 20));
      expect(
        room.authoritativeStateForTest!.events[next.events.length].toJson(),
        expected.toJson(),
      );
      expect(room.aiError, isNull);
    });
  }

  test(
    'one host can fill remaining three-player lobby with solo-game bots',
    () async {
      final room = P2pRoom(botMoveDelay: const Duration(milliseconds: 2));
      addTearDown(room.dispose);
      room.host('Host', 3, 42);
      expect(room.canStart, false);
      expect(room.availableBotSeats, 2);
      room.setBotCount(2);
      expect(room.botSeats, {1, 2});
      expect(room.canStart, true);
      room.start();
      expect(room.started, true);
      expect(room.botCount, 2);
      expect(room.players.length, 3);
      expect(room.connectedPlayers, [true, true, true]);
      expect(room.game!.players.length, 3);
      expect(room.aiMoveCount, 0);
      expect(room.players[1], isNot('Host'));

      room.dispatch(PlaceVillage(MatchEngine.legalVertices(room.game!).first));
      room.dispatch(PlaceRoad(MatchEngine.legalEdges(room.game!).first));
      await room.aiSettled.timeout(const Duration(seconds: 20));
      expect(
        room.aiError,
        isNull,
        reason: 'Local HeuristicAi must be reusable in P2P',
      );
      expect(room.aiMoveCount, greaterThanOrEqualTo(4));
      expect(room.game!.events.length, greaterThanOrEqualTo(4));
      expect(
        room.game!.events.every((event) => event is! DiscardResources),
        true,
        reason: 'Public network events must not disclose hidden discards',
      );
      expect(
        room.game!.actingSeat,
        0,
        reason: 'AI should return the turn to the human host',
      );
    },
  );

  test(
    'bot reservation can be adjusted and does not create players until start',
    () {
      final room = P2pRoom(botMoveDelay: Duration.zero);
      addTearDown(room.dispose);
      room.host('Host', 4, 100);
      room.setBotCount(2);
      expect(room.botSeats, {1, 2});
      expect(room.players, ['Host']);
      expect(room.canStart, false);
      room.setBotCount(3);
      expect(room.botSeats, {1, 2, 3});
      expect(room.canStart, true);
      room.setBotCount(0);
      expect(room.botSeats, isEmpty);
      expect(room.canStart, false);
      expect(() => room.setBotCount(4), throwsStateError);
      expect(room.players, ['Host']);
    },
  );

  test('only host may manage bot seats', () {
    final guest = P2pRoom();
    addTearDown(guest.dispose);
    expect(() => guest.setBotCount(1), throwsStateError);
    expect(() => guest.setBotDifficulty(BotDifficulty.easy), throwsStateError);
    expect(guest.botSeats, isEmpty);
  });

  test('four-player lobby supports three bots with no network transport', () {
    final room = P2pRoom(botMoveDelay: Duration.zero);
    addTearDown(room.dispose);
    room.host('Host', 4, 50);
    room.setBotCount(3);
    room.start();
    expect(room.botSeats, {1, 2, 3});
    expect(room.players.length, 4);
    expect(room.connectedPlayers.every((v) => v), true);
    expect(room.canStart, false);
    expect(() => room.setBotCount(0), throwsStateError);
  });
}
