import 'dart:convert';
import 'dart:math';

import '../engine/cards.dart';
import '../engine/heuristic_ai.dart';
import '../engine/match.dart';
import '../engine/turn_undo.dart';
import 'room_protocol.dart';

String _secret(int bytes) {
  final random = Random.secure();
  return [
    for (var i = 0; i < bytes; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

String multiplayerPauseMessage({
  required bool connected,
  required List<String> players,
  required List<bool> connectedPlayers,
}) {
  if (!connected || connectedPlayers.firstOrNull == false) {
    return 'Host disconnected. Match paused.';
  }
  final missing = [
    for (var i = 0; i < players.length && i < connectedPlayers.length; i++)
      if (!connectedPlayers[i]) players[i],
  ];
  return missing.isEmpty
      ? ''
      : '${missing.join(', ')} disconnected. Match paused.';
}

class RoomSeat {
  RoomSeat(this.name, this.token);
  final String name, token;
  bool connected = false;
}

/// One single-isolate, authoritative room. No client is allowed to mutate state.
class HostedRoom {
  HostedRoom(
    this.id,
    this.capacity,
    this.boardSeed, {
    this.shuffleTurns = false,
  }) : assert(capacity >= 3 && capacity <= 6),
       // 52 random bits: safe as a JS integer on Flutter web as well as native.
       // JavaScript bit shifts truncate to 32 bits, so do not use << 32.
       secretSeed =
           Random.secure().nextInt(1 << 30) +
           Random.secure().nextInt(1 << 22) * (1 << 30);

  HostedRoom.restored(
    this.id,
    this.capacity,
    this.boardSeed,
    this.secretSeed, {
    this.shuffleTurns = false,
  }) : assert(capacity >= 3 && capacity <= 6);

  final String id;
  final int capacity;
  int boardSeed, secretSeed;
  int generation = 0;
  final bool shuffleTurns;
  final seats = <RoomSeat>[];
  MatchState? state;
  final computerSeats = <int>{};
  bool get waitingForPlayers => seats.any((seat) => !seat.connected);
  BotDifficulty _botDifficulty = BotDifficulty.hard;
  BotDifficulty get botDifficulty => _botDifficulty;

  void setBotDifficulty(int seat, BotDifficulty difficulty) {
    if (seat != 0 || state != null) {
      throw StateError(
        'Only the host can change bot difficulty before starting.',
      );
    }
    _botDifficulty = difficulty;
  }

  final _responses = <int, Map<String, (String, Map<String, Object?>)>>{};
  final _audit = <Map<String, Object?>>[];
  final _undo = TurnUndo();
  int? _undoActor;

  int get version => state?.events.length ?? 0;

  RoomSeat join(String name) {
    if (state != null) throw StateError('Match already started.');
    final clean = name.trim();
    if (clean.isEmpty || clean.length > 32) {
      throw StateError('Name must be 1–32 characters.');
    }
    if (seats.any((s) => s.name.toLowerCase() == clean.toLowerCase())) {
      throw StateError('Choose a distinct player name.');
    }
    if (seats.length >= capacity) throw StateError('Room is full.');
    final seat = RoomSeat(clean, _secret(32));
    seats.add(seat);
    return seat;
  }

  int seatFor(String token) => seats.indexWhere((seat) => seat.token == token);

  Map<String, Object?> lobby() => {
    'op': 'lobby',
    'room': id,
    'capacity': capacity,
    'players': [for (final s in seats) s.name],
    'connected': [for (final s in seats) s.connected],
    'started': state != null,
    'botDifficulty': botDifficulty.name,
  };

  void start(int seat) {
    if (seat != 0) throw StateError('Only the room creator can start.');
    if (state != null) return;
    if (seats.length != capacity) {
      throw StateError('Wait for all $capacity players.');
    }
    state = MatchEngine.newGame(
      [for (final s in seats) s.name],
      secretSeed,
      boardSeed: boardSeed,
      cardDeckVersion: StrategyCards.currentVersion,
      turnOrder: shuffleTurns
          ? (List.generate(capacity, (i) => i)..shuffle(Random.secure()))
          : null,
    );
  }

  void playAgain(int seat) {
    if (seat != 0) throw StateError('Only the host can start a rematch.');
    if (state?.phase != MatchPhase.finished) {
      throw StateError('Finish the current match first.');
    }
    final random = Random.secure();
    final old = state!;
    final nextBoardSeed = random.nextInt(1 << 30);
    final nextSecretSeed =
        random.nextInt(1 << 30) + random.nextInt(1 << 22) * (1 << 30);
    final next = MatchEngine.newGame(
      [for (final s in seats) s.name],
      nextSecretSeed,
      boardSeed: nextBoardSeed,
      cardDeckVersion: old.cardDeckVersion,
      balance: old.balance,
      raidInterval: old.raidInterval,
      turnOrder: shuffleTurns
          ? (List.generate(capacity, (i) => i)..shuffle(random))
          : null,
    );
    boardSeed = nextBoardSeed;
    secretSeed = nextSecretSeed;
    generation++;
    _responses.clear();
    _audit.clear();
    _undo.reset();
    _undoActor = null;
    state = next;
  }

  Map<String, Object?> move(
    int seat,
    String id,
    int base,
    Map<String, dynamic> wire,
  ) {
    if (id.isEmpty || id.length > 128) {
      return {
        'op': 'ack',
        'id': id,
        'ok': false,
        'error': 'Invalid request ID.',
      };
    }
    final canonical = jsonEncode({'base': base, 'event': wire});
    final cached = _responses.putIfAbsent(seat, () => {})[id];
    if (cached != null) {
      return cached.$1 == canonical
          ? cached.$2
          : {'op': 'ack', 'id': id, 'ok': false, 'error': 'Reused request ID.'};
    }
    Map<String, Object?> reply;
    try {
      final current = state;
      if (current == null) throw StateError('Match not started.');
      final input = RoomProtocol.eventFromJson(wire);
      // Concurrent discards commute with each other on the same turn.
      final intervening = base >= 0 && base <= version
          ? current.events.skip(base).toList()
          : null;
      final concurrent =
          current.parallelDiscards &&
          intervening != null &&
          (intervening.every((e) => e is DiscardResources) ||
              (input is DiscardResources &&
                  intervening.every((e) => e is! RollDice && e is! EndTurn)));
      if (base != version && !concurrent) {
        throw StateError('Stale view; resynchronise.');
      }
      // The host owns the rules each event is recorded under.
      final event = switch (input) {
        RollDice() => RollDice(
          MatchEngine.expectedDice(current).$1,
          MatchEngine.expectedDice(current).$2,
          parallelDiscards: true,
        ),
        EndTurn() => const EndTurn(),
        _ => input,
      };
      if (event is ProposeTrade &&
          event.counterOf != null &&
          !current.offers.any(
            (o) =>
                o.id == event.counterOf &&
                o.canRespond(seat) &&
                o.proposer == event.target,
          )) {
        throw StateError('Only the recipient can counter an offer.');
      }
      if (event is TimeoutTactical) {
        throw StateError('Only the server schedules timeouts.');
      }
      if (event is DiscardResources) {
        if (event.player != seat || !current.canDiscard(seat)) {
          throw StateError('Not waiting for your discard.');
        }
      } else if (current.blocksTurnForDiscard ||
          current.pendingDiscards.containsKey(seat)) {
        throw StateError('Choose resources to discard first.');
      } else if (current.tactical case final TacticalWindow window) {
        if (event is! RespondTactical ||
            window.responder != seat ||
            event.player != seat) {
          throw StateError('Waiting for the named tactical responder.');
        }
      } else if ((seat != current.active &&
              !(event is ProposeTrade &&
                  event.counterOf != null &&
                  current.offers.any(
                    (o) =>
                        o.id == event.counterOf &&
                        o.canRespond(seat) &&
                        o.proposer == event.target,
                  )) &&
              !(event is RespondTrade &&
                  event.player == seat &&
                  current.offers.any(
                    (o) =>
                        o.canRespond(seat) &&
                        o.proposer == current.active &&
                        (event.offerId == null || o.id == event.offerId),
                  ))) ||
          (event is RespondTactical) ||
          (event is RespondTrade && event.player != seat)) {
        throw StateError('This is another player’s turn.');
      }
      // Standing trades do not reserve goods. An otherwise valid acceptance
      // must not fail the whole multiplayer turn if either player spent the
      // goods since the offer was posted. Record a decline instead, so both
      // peers replay the same authoritative event without inventing stock.
      var offerUnavailable = false;
      MatchEvent committedEvent = event;
      if (event is RespondTrade && event.accept) {
        final response = event;
        final matching = current.offers
            .where(
              (o) =>
                  o.canRespond(seat) &&
                  (response.offerId == null || o.id == response.offerId),
            )
            .firstOrNull;
        if (matching != null &&
            (!canPayTrade(
                  current.players[matching.proposer].stores,
                  matching.gives,
                ) ||
                !canPayTrade(current.players[seat].stores, matching.wants))) {
          committedEvent = RespondTrade(seat, false, offerId: matching.id);
          offerUnavailable = true;
        }
      }
      final applied = MatchEngine.apply(
        current,
        committedEvent,
      ); // Final legality authority.
      state = applied;
      _record(committedEvent, seat);
      _checkpointUndo(current, applied, committedEvent, seat);
      reply = {
        'op': 'ack',
        'id': id,
        'ok': true,
        'version': version,
        if (offerUnavailable) 'offerUnavailable': true,
      };
    } on Object catch (error) {
      reply = {
        'op': 'ack',
        'id': id,
        'ok': false,
        'version': version,
        'error': error is StateError ? error.message : 'Invalid move.',
      };
    }
    _responses[seat]![id] = (canonical, reply);
    return reply;
  }

  bool timeout(int windowId, int responder) {
    final current = state;
    if (current?.tactical?.id != windowId ||
        current?.tactical?.responder != responder) {
      return false;
    }
    final event = TimeoutTactical(windowId, responder);
    state = MatchEngine.apply(current!, event);
    _record(event, responder);
    _checkpointUndo(current, state!, event, responder);
    return true;
  }

  /// Bounded inactivity policy for all turns, including disconnected seats.
  bool advanceIdle(int expectedVersion) {
    final current = state;
    if (current == null ||
        version != expectedVersion ||
        current.phase == MatchPhase.finished ||
        current.tactical != null) {
      return false;
    }
    final event = MatchEngine.idleEvent(current)!;
    state = MatchEngine.apply(current, event);
    _record(event, event is DiscardResources ? event.player : current.active);
    _checkpointUndo(current, state!, event, current.active);
    return true;
  }

  /// Whether [seat] may rewind its own last deterministic action. Anyone
  /// else moving the match on, or a tactical window, voids the checkpoint.
  bool canUndoFor(int seat) =>
      state != null && _undo.canUndo(state!) && _undoActor == seat;

  Map<String, Object?> undo(int seat, String id, int base) {
    if (id.isEmpty || id.length > 128) {
      return {
        'op': 'ack',
        'id': id,
        'ok': false,
        'error': 'Invalid request ID.',
      };
    }
    final current = state;
    if (current == null) {
      return {
        'op': 'ack',
        'id': id,
        'ok': false,
        'error': 'Match not started.',
      };
    }
    if (base != version) {
      return {
        'op': 'ack',
        'id': id,
        'ok': false,
        'error': 'Stale view; resynchronise.',
      };
    }
    if (!canUndoFor(seat)) {
      return {'op': 'ack', 'id': id, 'ok': false, 'error': 'Nothing to undo.'};
    }
    final previous = _undo.take(current)!;
    _undoActor = null;
    state = previous;
    return {'op': 'ack', 'id': id, 'ok': true, 'version': version};
  }

  void _checkpointUndo(
    MatchState before,
    MatchState after,
    MatchEvent event,
    int actor,
  ) {
    _undo.record(before, after, event);
    _undoActor = _undo.canUndo(after) ? actor : null;
  }

  void _record(MatchEvent event, int actor) {
    _audit.add({
      'seq': version,
      'actor': actor,
      'kind': event.toJson()['type'],
      if (event is RollDice) 'total': event.first + event.second,
      if (event is ProposeTrade) 'offer': event.toJson(),
      if (event is RespondTrade) 'offerId': event.offerId,
    });
  }

  List<Map<String, Object?>> historyAfter(int sequence) => [
    for (final entry in _audit)
      if ((entry['seq'] as int) > sequence) entry,
  ];

  /// Host-only room checkpoint. Never include this in a client response or log.
  Map<String, Object?> toPrivateJson() => {
    'format': 'stone-and-banner-room-v1',
    'id': id,
    'capacity': capacity,
    'boardSeed': boardSeed,
    'secretSeed': secretSeed,
    'generation': generation,
    'shuffleTurns': shuffleTurns,
    'botDifficulty': botDifficulty.name,
    'version': version,
    'seats': [
      for (final seat in seats) {'name': seat.name, 'token': seat.token},
    ],
    'bots': computerSeats.toList(),
    'replay': state == null ? null : privateReplay(),
    'audit': _audit,
    'responses': {
      for (final entry in _responses.entries)
        '${entry.key}': [
          for (final response in entry.value.entries)
            {
              'id': response.key,
              'canonical': response.value.$1,
              'reply': response.value.$2,
            },
        ],
    },
  };

  /// Fail closed on a damaged checkpoint instead of silently replacing a room.
  static HostedRoom fromPrivateJson(Map<String, dynamic> data) {
    if (data['format'] != 'stone-and-banner-room-v1') {
      throw const FormatException('Unknown LAN room checkpoint format.');
    }
    final id = data['id'] as String;
    final capacity = data['capacity'] as int;
    final boardSeed = data['boardSeed'] as int;
    final secretSeed = data['secretSeed'] as int;
    if (!RegExp(r'^[0-9A-F]{8}$').hasMatch(id) ||
        (capacity < 3 || capacity > 6)) {
      throw const FormatException('Invalid LAN room identity.');
    }
    final room =
        HostedRoom.restored(
            id,
            capacity,
            boardSeed,
            secretSeed,
            shuffleTurns: (data['shuffleTurns'] as bool?) ?? false,
          )
          ..generation = (data['generation'] as int?) ?? 0
          .._botDifficulty = BotDifficulty.parse(data['botDifficulty']);
    for (final raw in data['seats'] as List) {
      final seat = Map<String, dynamic>.from(raw as Map);
      final name = seat['name'] as String;
      final token = seat['token'] as String;
      if (name.trim() != name ||
          name.isEmpty ||
          name.length > 32 ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(token) ||
          room.seats.any(
            (other) =>
                other.name.toLowerCase() == name.toLowerCase() ||
                other.token == token,
          ) ||
          room.seats.length >= capacity) {
        throw const FormatException('Invalid LAN room seat.');
      }
      room.seats.add(RoomSeat(name, token)); // All offline on host restart.
    }
    for (final bot in (data['bots'] as List? ?? const []).cast<int>()) {
      if (bot <= 0 ||
          bot >= room.seats.length ||
          !room.computerSeats.add(bot)) {
        throw const FormatException('Invalid computer seat.');
      }
      room.seats[bot].connected = true;
    }
    final replay = data['replay'] as String?;
    if (replay != null) {
      if (room.seats.length != capacity) {
        throw const FormatException('Started room has incomplete seats.');
      }
      room.state = MatchEngine.importReplay(replay);
      if (room.state!.seed != secretSeed ||
          room.state!.board.seed != boardSeed ||
          room.state!.players.length != capacity ||
          [for (final p in room.state!.players) p.id].join('\u0000') !=
              [for (final s in room.seats) s.name].join('\u0000')) {
        throw const FormatException('LAN room replay identity mismatch.');
      }
    }
    if (room.version != data['version']) {
      throw const FormatException('LAN room version mismatch.');
    }
    for (final raw in data['audit'] as List) {
      final entry = Map<String, Object?>.from(raw as Map);
      if (entry['seq'] != room._audit.length + 1) {
        throw const FormatException('LAN room audit sequence mismatch.');
      }
      room._audit.add(entry);
    }
    if (room._audit.length != room.version) {
      throw const FormatException('LAN room audit length mismatch.');
    }
    final responseData = Map<String, dynamic>.from(data['responses'] as Map);
    for (final entry in responseData.entries) {
      final seat = int.tryParse(entry.key);
      if (seat == null || seat < 0 || seat >= room.seats.length) {
        throw const FormatException('Invalid LAN room response seat.');
      }
      final cache = <String, (String, Map<String, Object?>)>{};
      for (final raw in entry.value as List) {
        final response = Map<String, dynamic>.from(raw as Map);
        final key = response['id'] as String;
        if (key.isEmpty || key.length > 128 || cache.containsKey(key)) {
          throw const FormatException('Invalid LAN request cache.');
        }
        cache[key] = (
          response['canonical'] as String,
          Map<String, Object?>.from(response['reply'] as Map),
        );
      }
      room._responses[seat] = cache;
    }
    return room;
  }

  /// For host-only audit/backup, never transmit or log this to clients.
  String privateReplay() => MatchEngine.exportReplay(state!);

  MatchState replayOnHost() => MatchEngine.importReplay(privateReplay());
}

class LanRoomRegistry {
  final rooms = <String, HostedRoom>{};

  void restore(HostedRoom room) {
    if (rooms.length >= 64 || rooms.containsKey(room.id)) {
      throw StateError('Duplicate room or host capacity exceeded.');
    }
    rooms[room.id] = room;
  }

  HostedRoom create(
    int capacity,
    int boardSeed,
    String name, {
    bool shuffleTurns = false,
  }) {
    if (capacity < 3 || capacity > 6) throw StateError('Use 3–6 seats.');
    if (rooms.length >= 64) throw StateError('Host is at room capacity.');
    String code;
    do {
      code = _secret(5).substring(0, 8).toUpperCase();
    } while (rooms.containsKey(code));
    final room = HostedRoom(
      code,
      capacity,
      boardSeed,
      shuffleTurns: shuffleTurns,
    );
    room.join(name);
    rooms[code] = room;
    return room;
  }

  HostedRoom find(String code) {
    final room = rooms[code.toUpperCase()];
    if (room == null) throw StateError('Room not found.');
    return room;
  }
}
