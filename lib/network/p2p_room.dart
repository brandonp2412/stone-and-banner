import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../engine/ai_turn_coordinator.dart';
import '../engine/heuristic_ai.dart';

import '../engine/match.dart';
import 'p2p_links.dart';
import 'friends.dart';
import 'p2p_signalling.dart';
import 'p2p_transport.dart';
import 'room_host.dart';
import 'room_protocol.dart';

MatchEvent? _chooseMultiplayerBotEvent((MatchState, BotDifficulty) input) =>
    HeuristicAi(difficulty: input.$2).choose(input.$1);

String _randomId(int bytes) {
  final rng = Random.secure();
  return [
    for (var i = 0; i < bytes; i++)
      rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// One authoritative host device, with private views sent over WebRTC.
class P2pRoom extends ChangeNotifier {
  P2pRoom({
    Duration botMoveDelay = const Duration(milliseconds: 2400),
    this._humanTradeGrace = const Duration(seconds: 12),
    this.shuffleTurns = false,
    @visibleForTesting AiDecision? botDecisionForTest,
  }) {
    _ai = AiTurnCoordinator(
      read: () => _room?.state,
      commit: _commitBotMove,
      isComputerSeat: botSeats.contains,
      difficulty: () => botDifficulty,
      delay: botMoveDelay,
      decide:
          botDecisionForTest ??
          (state) =>
              compute(_chooseMultiplayerBotEvent, (state, botDifficulty)),
      onError: _handleBotFailure,
    );
    _rtc = P2pTransport(_onEvent);
    _rtc.listenAnswers((link, receiptId) async {
      if (_disposed || !isHost) return;
      try {
        final reply = P2pLinks.parse(link);
        if (reply['type'] != 'answer' || reply['room'] != roomId) return;
        await acceptAnswer(link);
        P2pTransport.acknowledgeAnswer(receiptId, true);
      } on Object catch (error) {
        P2pTransport.acknowledgeAnswer(receiptId, false);
        if (_disposed) return;
        message = 'Cannot accept response: $error';
        notifyListeners();
      }
    });
  }

  late final P2pTransport _rtc;
  late final AiTurnCoordinator _ai;
  final Duration _humanTradeGrace;
  final bool shuffleTurns;

  /// Bot seats run exclusively on the host with the local-game AI strategy.
  final Set<int> botSeats = {};
  int botCount = 0;
  BotDifficulty _guestBotDifficulty = BotDifficulty.hard;
  BotDifficulty get botDifficulty =>
      _room?.botDifficulty ?? _guestBotDifficulty;
  int aiMoveCount = 0;
  String? aiError;
  Timer? _botRecoveryTimer;
  Timer? _botTradeGraceTimer;
  int? _botTradeGraceOfferId;
  int? _botTradeGraceExpiredId;
  bool _fastForwardingBots = false;
  int? _fastForwardRequester;
  int _botFailures = 0;
  int _botFailedAtVersion = -1;
  Future<void> get aiSettled => _ai.settled;
  HostedRoom? _room;
  final Map<String, int> _peerSeats = {};
  final Map<int, String> friendIds = {};
  String? _friendId;
  String? get onlineRoomKey => _signalling != null ? _signallingKey : null;

  void setFriendIdentity(String? id) {
    if (!validFriendId(id) || _friendId == id) return;
    _friendId = id;
    if (isHost && _room != null) {
      friendIds[0] = id!;
      _broadcast();
    } else if (guestPeer != null) {
      _send(guestPeer!, {'op': 'friend_identity', 'id': id});
    }
  }

  void _recordFriend(int seat, Object? id) {
    if (validFriendId(id) &&
        !friendIds.entries.any((e) => e.key != seat && e.value == id)) {
      friendIds[seat] = id as String;
    }
  }

  final Set<String> _invited = {};
  final Set<String> _answered = {};
  final Map<String, Future<void>> _acceptingAnswers = {};
  P2pSignalling? _signalling;
  String? _signallingKey;
  Timer? _signallingRetry;
  int _signallingFailures = 0;
  String? roomLink, signallingError, joinStatus;
  bool signallingPreparing = false;
  bool joiningOneLink = false;
  bool oneLinkGuest = false;

  final Set<String> _open = {};
  Timer? _clock;
  String? _clockKey;
  String _guestName = 'Player';
  String? _guestRoomKey, _guestToken;
  bool _disposed = false;

  bool isHost = false, connected = false, pending = false, preparing = false;
  String? message, roomId, invitationLink, answerLink, guestPeer;
  String? networkDiagnostic, connectionPath;
  final Map<String, String> peerPaths = {};
  final List<String> _diagnosticEvents = [];
  final List<Map<String, Object?>> _signallingTrace = [];

  void _recordSignalling(Map<String, Object?> event) {
    _signallingTrace.add(event);
    if (_signallingTrace.length > 100) _signallingTrace.removeAt(0);
  }

  void _recordDiagnostic(String value) {
    final timestamp = DateTime.now().toUtc().toIso8601String();
    _diagnosticEvents.add('$timestamp $value');
    if (_diagnosticEvents.length > 50) _diagnosticEvents.removeAt(0);
  }

  Future<String> diagnosticReport({String? uiError}) async {
    final ids = isHost ? _invited.toList() : <String>[?guestPeer];
    final peerReports = <Map<String, dynamic>>[];
    for (final id in ids) {
      try {
        final details = jsonDecode(await _rtc.diagnostics(id));
        peerReports.add({'peerIndex': ids.indexOf(id) + 1, 'report': details});
      } on Object catch (error) {
        peerReports.add({
          'peerIndex': ids.indexOf(id) + 1,
          'diagnosticsError': error.runtimeType.toString(),
        });
      }
    }
    // Avoid disclosing full IP addresses, peer IDs, SDP and ICE secrets.
    final report = <String, Object?>{
      'app': 'Stone & Banner',
      'protocol': 'WebRTC',
      'timestampUtc': DateTime.now().toUtc().toIso8601String(),
      'platform': kIsWeb ? 'web' : 'native',
      'role': isHost ? 'host' : 'guest',
      'status': {
        'roomCreated': roomId != null,
        'connected': connected,
        'preparing': preparing,
        'started': started,
        'waitingForResponse':
            isHost && _invited.any((id) => !_answered.contains(id)),
        'guestAnswerGenerated': answerLink != null,
        'activePeerConnections': ids.length,
        'successfulPeerChannels': _open.length,
        'seatsConnected': connectedPlayers.where((value) => value).length,
      },
      'uiError': _redact(uiError),
      'signalling': {
        'hasInviteLink': roomLink != null,
        'hostOnline': isHost && _signalling != null,
        'reconnecting':
            signallingPreparing || _signallingRetry?.isActive == true,
        'guestWaiting': joiningOneLink && joinStatus != null,
        'error': _redact(signallingError),
      },
      'roomMessage': _redact(message),
      'networkDiagnostic': _redact(networkDiagnostic),
      'connectionPath': _redact(connectionPath),
      'timeline': _diagnosticEvents,
      'signallingTrace': _signallingTrace,
      'computer': {
        'moveCount': aiMoveCount,
        'seats': botSeats.toList()..sort(),
        'running': _ai.isRunning,
        'paused': _ai.isPaused,
        'recoveryAttempts': _botFailures,
        'lastError': _redact(aiError),
        'waitingForTrade': _botTradeGraceTimer?.isActive == true,
      },
      'peers': peerReports,
    };
    return const JsonEncoder.withIndent('  ').convert(report);
  }

  static String? _redact(String? value) => value
      ?.replaceAll(RegExp(r'(?:\d{1,3}\.){3}\d{1,3}'), '[IPv4 redacted]')
      .replaceAll(
        RegExp(r'[a-f0-9]{8}-[a-f0-9-]{8,}\.local'),
        '[mDNS redacted]',
      );
  int capacity = 3, version = 0, generation = 0;
  int? seat;
  bool started = false;
  List<String> players = [];
  List<bool> connectedPlayers = [];
  MatchState? game;
  Map<String, dynamic>? view;

  // Ephemeral reactions: never affect turn order, dice, resource accounting or replay.
  int emoteSerial = 0;
  String? emote;
  int? emoteSeat;
  static const supportedEmotes = {'👋', '😄', '😤', '😏', '👏', '🤝'};

  void sendEmote(String emoji) {
    if (!started || !connected || !supportedEmotes.contains(emoji)) return;
    if (isHost) {
      _publishEmote(0, emoji);
    } else if (seat != null && guestPeer != null) {
      _send(guestPeer!, {'op': 'emote', 'emoji': emoji});
    }
  }

  void _publishEmote(int player, String emoji) {
    if (!started ||
        !supportedEmotes.contains(emoji) ||
        player < 0 ||
        player >= players.length) {
      return;
    }
    emote = emoji;
    emoteSeat = player;
    emoteSerial++;
    if (isHost) {
      for (final peer in _peerSeats.keys) {
        _send(peer, {'op': 'emote', 'seat': player, 'emoji': emoji});
      }
    }
    notifyListeners();
  }

  void host(String name, int seats, int seed) {
    if (_room != null || guestPeer != null) {
      throw StateError('Already in a room.');
    }
    _room = LanRoomRegistry().create(
      seats,
      seed,
      name,
      shuffleTurns: shuffleTurns,
    );
    _room!.seats[0].connected = true;
    isHost = true;
    _recordDiagnostic('host lobby created');
    P2pTransport.setHosting(true);
    connected = true;
    roomId = _room!.id;
    seat = 0;
    if (_friendId != null) friendIds[0] = _friendId!;
    _refreshHost();
    // The normal path uses one reusable room link. If the free Worker is
    // unreachable, existing manual SDP offers remain available as fallback.
    if (P2pSignalling.enabled) unawaited(_activateOneLink());
    notifyListeners();
  }

  /// Reuse one room key across mobile suspension or signalling network loss.
  void ensureInvitesConnected() {
    if (!_disposed &&
        isHost &&
        _signalling == null &&
        !signallingPreparing &&
        P2pSignalling.enabled) {
      _signallingRetry?.cancel();
      unawaited(_activateOneLink());
    }
  }

  void _retrySignalling() {
    if (_disposed || !isHost || _signallingRetry?.isActive == true) return;
    final seconds = (2 << _signallingFailures.clamp(0, 6)).clamp(2, 32);
    _signallingFailures++;
    _signallingRetry = Timer(Duration(seconds: seconds), () {
      _signallingRetry = null;
      ensureInvitesConnected();
    });
  }

  Future<void> _activateOneLink() async {
    if (!isHost ||
        _disposed ||
        roomId == null ||
        _signalling != null ||
        signallingPreparing) {
      return;
    }
    signallingPreparing = true;
    signallingError = roomLink == null ? null : 'Reconnecting invitations…';
    notifyListeners();
    _signallingKey ??= _randomId(16);
    final key = _signallingKey!;
    var lostDuringConnect = false;
    try {
      final client = await P2pSignalling.connect(
        key,
        host: true,
        onDiagnostic: _recordSignalling,
        onMessage: (message) {
          if (_disposed) return;
          final op = message['op'];
          final peer = message['peer'];
          if (peer is! String || peer.length > 64) return;
          if (op == 'join') {
            unawaited(_offerSignalledPeer(peer));
          } else if (op == 'answer' && message['sdp'] is String) {
            unawaited(_applySignalledAnswer(peer, message['sdp'] as String));
          } else if (op == 'left') {
            if (!_peerSeats.containsKey(peer)) {
              _rtc.close(peer);
              _invited.remove(peer);
              _answered.remove(peer);
              notifyListeners();
            }
          }
        },
        onError: (error) {
          if (_disposed || !isHost) return;
          _recordDiagnostic('host signalling connection interrupted');
          final previous = _signalling;
          if (previous == null) lostDuringConnect = true;
          _signalling = null;
          if (previous != null) unawaited(previous.dispose());
          signallingError = 'Invitation service disconnected; reconnecting…';
          _retrySignalling();
          notifyListeners();
        },
      );
      if (_disposed) {
        await client.dispose();
        return;
      }
      if (lostDuringConnect) {
        await client.dispose();
        throw StateError('Signalling closed during initial connection.');
      }
      _signalling = client;
      roomLink ??= P2pLinks.roomLink(
        kIsWeb
            ? Uri.base
            : Uri.parse('https://brandonp2412.github.io/stone-and-banner/'),
        key,
      );
      _signallingFailures = 0;
      _signallingRetry?.cancel();
      _signallingRetry = null;
      signallingError = null;
      client.send({'op': 'host_ready'});
      _recordDiagnostic('host invitation signalling ready');
    } on Object catch (error) {
      _recordDiagnostic('host signalling failed: ${error.runtimeType}');
      signallingError = roomLink == null
          ? 'Online invitations unavailable. Retrying; manual pairing still works.'
          : 'Invitation service reconnecting automatically…';
      _retrySignalling();
    } finally {
      signallingPreparing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _offerSignalledPeer(String peer) async {
    final room = _room;
    final signalling = _signalling;
    if (_disposed || room == null || signalling == null) return;
    // Full/started rooms still negotiate a bounded number of channels so
    // a returning guest can authenticate with their original seat token.
    if (_invited.contains(peer) || pendingInvites >= 5) {
      signalling.send({'op': 'reject', 'peer': peer});
      return;
    }
    _invited.add(peer); // Reserve before asynchronously gathering candidates.
    notifyListeners();
    try {
      final sdp = await _rtc.offer(peer);
      if (_disposed || !_invited.contains(peer)) {
        _rtc.close(peer);
        return;
      }
      _recordDiagnostic('host signalled offer generated');
      signalling.send({
        'op': 'offer',
        'peer': peer,
        'room': room.id,
        'sdp': sdp,
      });
    } on Object catch (error) {
      _rtc.close(peer);
      _invited.remove(peer);
      signalling.send({'op': 'reject', 'peer': peer});
      _recordDiagnostic('signalled offer failed: ${error.runtimeType}');
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _applySignalledAnswer(String peer, String sdp) async {
    if (!isHost || roomId == null || !_invited.contains(peer)) return;
    try {
      await acceptAnswer(
        P2pLinks.link(
          Uri.parse('https://brandonp2412.github.io/stone-and-banner/'),
          {'type': 'answer', 'room': roomId, 'peer': peer, 'sdp': sdp},
        ),
      );
    } on Object catch (error) {
      _recordDiagnostic('signalled answer rejected: ${error.runtimeType}');
      if (!_disposed) {
        message = 'Could not connect invited guest: $error';
        notifyListeners();
      }
    }
  }

  /// One shared link for all guests. Offer and answer never leave their apps.
  Future<void> joinByRoomLink(String name, String key) async {
    if (_room != null || guestPeer != null || joiningOneLink) {
      throw StateError('Already joining or in a room.');
    }
    _guestRoomKey = key;
    final saved = P2pTransport.guestSession(key);
    _guestToken = saved != null && saved['key'] == key ? saved['token'] : null;
    if (_guestToken != null) name = saved?['name'] ?? name;
    joiningOneLink = true;
    preparing = true;
    message = null;
    notifyListeners();
    joinStatus = null;
    final offerReady = Completer<Map<String, dynamic>>();
    P2pSignalling? client;
    try {
      client = await P2pSignalling.connect(
        key,
        host: false,
        onDiagnostic: _recordSignalling,
        onMessage: (data) {
          if (offerReady.isCompleted) return;
          if (data['op'] == 'waiting') {
            joinStatus = 'Waiting for the host signalling session…';
            _recordDiagnostic('guest waiting for host signalling');
            notifyListeners();
          } else if (data['op'] == 'host_online') {
            joinStatus = 'Host connected. Establishing WebRTC…';
            notifyListeners();
          } else if (data['op'] == 'offer' &&
              data['peer'] is String &&
              data['room'] is String &&
              data['sdp'] is String) {
            joinStatus = null;
            offerReady.complete(data);
          } else if (data['op'] == 'error') {
            offerReady.completeError(
              StateError(
                data['message'] as String? ?? 'Host cannot accept this guest.',
              ),
            );
          }
        },
        onError: (error) {
          if (_disposed ||
              (client != null && !identical(_signalling, client))) {
            return;
          }
          if (!offerReady.isCompleted) {
            offerReady.completeError(StateError(error));
          } else if (!_disposed && !connected) {
            message = error;
            notifyListeners();
          }
        },
      );
      _signalling = client;
      final offer = await offerReady.future.timeout(
        const Duration(seconds: 35),
        onTimeout: () => throw StateError(
          'No offer arrived from the host signalling socket. '
          'Copy diagnostics to see the server state, or retry joining.',
        ),
      );
      await join(name, {
        'type': 'offer',
        'room': offer['room'],
        'peer': offer['peer'],
        'sdp': offer['sdp'],
      });
      if (guestPeer == null || answerLink == null) {
        throw StateError(message ?? 'Could not answer host invitation.');
      }
      final response = P2pLinks.parse(answerLink!);
      client.send({'op': 'answer', 'sdp': response['sdp']});
      oneLinkGuest = true;
      joinStatus = null;
      answerLink = null; // One-link guests never need a manual response screen.
      _recordDiagnostic('guest answer sent through signalling Worker');
    } on Object catch (error) {
      _recordDiagnostic('guest join failed: ${error.runtimeType}');
      // If WebSocket opened but no offer arrived, the status probe records
      // whether the Worker still sees the host before returning the error.
      if (client != null && guestPeer == null) {
        await P2pSignalling.probeRoom(key, onDiagnostic: _recordSignalling);
      }
      await client?.dispose();
      if (identical(_signalling, client)) _signalling = null;
      rethrow;
    } finally {
      joinStatus = null;
      joiningOneLink = false;
      preparing = false;
      if (!_disposed) notifyListeners();
    }
  }

  int get pendingInvites =>
      _invited.where((id) => !_peerSeats.containsKey(id)).length;

  int get availableBotSeats =>
      (capacity - players.length - pendingInvites).clamp(0, 6);

  bool get canStart =>
      isHost &&
      !started &&
      _room != null &&
      _room!.seats.length + botCount == capacity &&
      _room!.seats.every((player) => player.connected);

  void _planBotSeats() {
    if (started) return;
    botSeats
      ..clear()
      ..addAll([
        for (
          var i = _room!.seats.length;
          i < _room!.seats.length + botCount;
          i++
        )
          i,
      ]);
  }

  @visibleForTesting
  MatchState? get authoritativeStateForTest => _room?.state;

  /// Controlled authoritative fixture for multiplayer regression tests.
  /// Never call from a production game: the host remains the only state owner.
  @visibleForTesting
  void replaceHostStateForTest(MatchState Function(MatchState) transform) {
    final room = _room;
    if (!isHost || room?.state == null) {
      throw StateError('A started host room is required for this fixture.');
    }
    _ai.pause();
    room!.state = transform(room.state!);
    _broadcast();
    _schedule();
  }

  /// Bots are reserved in the lobby and assigned only when the match starts.
  void setBotCount(int requested) {
    if (!isHost || started || _room == null) {
      throw StateError('Only the host can change bots before starting.');
    }
    if (requested < 0 ||
        requested > capacity - _room!.seats.length - pendingInvites) {
      throw StateError('Not enough unreserved seats for that many bots.');
    }
    botCount = requested;
    _planBotSeats();
    _broadcast();
  }

  void setBotDifficulty(BotDifficulty difficulty) {
    if (!isHost || _room == null) {
      throw StateError(
        'Only the host can change bot difficulty before starting.',
      );
    }
    _room!.setBotDifficulty(0, difficulty);
    _broadcast();
  }

  /// Give human recipients time to answer a computer's trade without
  /// suspending the bot until the 90-second turn timeout.
  bool _waitingOnBotOffer(MatchState state) {
    final offer =
        state.phase == MatchPhase.actions &&
            state.tactical == null &&
            botSeats.contains(state.active)
        ? state.offers
              .where(
                (o) =>
                    o.proposer == state.active &&
                    List.generate(state.players.length, (seat) => seat).any(
                      (seat) => !botSeats.contains(seat) && o.canRespond(seat),
                    ),
              )
              .firstOrNull
        : null;
    if (offer == null || _fastForwardingBots) {
      _botTradeGraceTimer?.cancel();
      _botTradeGraceTimer = null;
      _botTradeGraceOfferId = null;
      return false;
    }
    if (_botTradeGraceExpiredId == offer.id) return false;
    if (_botTradeGraceOfferId != offer.id) {
      _botTradeGraceTimer?.cancel();
      _botTradeGraceOfferId = offer.id;
      _recordDiagnostic('bot offered trade; bounded human response window');
      _botTradeGraceTimer = Timer(_humanTradeGrace, () {
        if (_disposed) return;
        _botTradeGraceExpiredId = offer.id;
        _recordDiagnostic('bot trade response window elapsed; bot continues');
        _syncAi();
      });
    }
    return true;
  }

  void _handleBotFailure(Object error) {
    if (_disposed || !isHost) return;
    final currentVersion = _room?.version ?? -1;
    if (currentVersion != _botFailedAtVersion) {
      _botFailedAtVersion = currentVersion;
      _botFailures = 0;
    }
    _botFailures++;
    aiError = '$error';
    final detail = _redact('$error') ?? '${error.runtimeType}';
    _recordDiagnostic(
      'bot decision failed (attempt $_botFailures): '
      '${detail.substring(0, min(detail.length, 240))}',
    );
    _botRecoveryTimer?.cancel();
    _botRecoveryTimer = Timer(const Duration(milliseconds: 400), () {
      _botRecoveryTimer = null;
      if (_disposed || !started || !isHost) return;
      final room = _room;
      final state = room?.state;
      if (room == null || state == null || state.phase == MatchPhase.finished) {
        return;
      }
      final seat = AiTurnCoordinator.actingSeat(state, botSeats.contains);
      if (!botSeats.contains(seat)) return;
      if (_botFailures <= 2) {
        _recordDiagnostic('restarting bot decision automatically');
        _syncAi();
        return;
      }
      MatchEvent? fallback;
      if (seat != state.actingSeat) {
        final offer = state.offers
            .where((o) => o.proposer == state.active && o.canRespond(seat))
            .firstOrNull;
        if (offer != null) {
          fallback = RespondTrade(seat, false, offerId: offer.id);
        }
      } else {
        fallback = MatchEngine.idleEvent(state);
      }
      if (fallback != null) {
        final result = room.move(
          seat,
          _randomId(16),
          room.version,
          fallback.toJson(),
        );
        if (result['ok'] == true) {
          _recordDiagnostic('bot recovered with validated idle move');
          aiError = null;
          _botFailures = 0;
          _broadcast();
          _schedule();
          return;
        }
        _recordDiagnostic('bot fallback rejected: ${result['error']}');
      }
      notifyListeners();
    });
    notifyListeners();
  }

  bool _commitBotMove(MatchState expected, MatchState next) {
    final room = _room;
    if (_disposed ||
        !isHost ||
        room?.state != expected ||
        !started ||
        next.events.length != expected.events.length + 1) {
      return false;
    }
    final event = next.events.last;
    // Broadcast responses are evaluated in one batch: declines are committed
    // before a possible acceptance. Their order may differ from the first
    // eligible bot in actingSeat(), so authorize the actual responder seat.
    final bot = event is RespondTrade
        ? event.player
        : AiTurnCoordinator.actingSeat(expected, botSeats.contains);
    if (!botSeats.contains(bot)) return false;
    final result = room!.move(bot, _randomId(16), room.version, event.toJson());
    if (result['ok'] != true) {
      _handleBotFailure(
        StateError(
          '${result['error'] ?? 'Computer move rejected.'}; '
          'seat=$bot active=${expected.active} acting=${expected.actingSeat} '
          'phase=${expected.phase.name} event=${next.events.last.toJson()['type']} '
          'offers=${expected.offers.map((o) => '${o.id}:${o.proposer}->${o.target}').join(',')}',
        ),
      );
      return false;
    }
    aiError = null;
    _botFailures = 0;
    _botRecoveryTimer?.cancel();
    aiMoveCount++;
    final after = room.state!;
    final requester = _fastForwardRequester;
    final rollAfterSkip =
        _fastForwardingBots &&
        requester != null &&
        after.phase == MatchPhase.roll &&
        after.tactical == null &&
        after.actingSeat == requester;
    _broadcast();
    _schedule();
    if (rollAfterSkip && !_disposed && room.state == after) {
      final result = room.move(
        requester,
        _randomId(16),
        room.version,
        const RollDice(0, 0).toJson(),
      );
      if (result['ok'] == true) {
        _broadcast();
        _schedule();
      }
    }
    return true;
  }

  void _syncAi() {
    if (!botsActing) {
      _fastForwardingBots = false;
      _fastForwardRequester = null;
    }
    final state = _room?.state;
    if (_disposed ||
        !isHost ||
        state == null ||
        state.phase == MatchPhase.finished) {
      _botTradeGraceTimer?.cancel();
      _ai.pause();
      return;
    }
    if (_waitingOnBotOffer(state)) {
      _ai.pause();
      return;
    }
    if (botSeats.contains(
      AiTurnCoordinator.actingSeat(state, botSeats.contains),
    )) {
      _ai.resume();
    } else {
      _ai.pause();
    }
  }

  /// One unique invitation per remote participant. Host device must stay online.
  Future<void> invite() async {
    final room = _room;
    if (!isHost || room == null || started) {
      throw StateError('Open a host lobby first.');
    }
    if (_invited.length + 1 + botCount >= capacity) {
      throw StateError('All remote seats are reserved by players or bots.');
    }
    preparing = true;
    message = null;
    notifyListeners();
    final id = _randomId(12);
    try {
      final sdp = await _rtc.offer(id);
      _recordDiagnostic('host local offer generated');
      if (_disposed) return;
      _invited.add(id);
      invitationLink = P2pLinks.link(
        kIsWeb
            ? Uri.base
            : Uri.parse('https://brandonp2412.github.io/stone-and-banner/'),
        {'type': 'offer', 'room': room.id, 'peer': id, 'sdp': sdp},
      );
    } on Object catch (e) {
      _rtc.close(id);
      message = 'Cannot create invitation: $e';
    } finally {
      preparing = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Release unused invitations so a timed-out or rejected offer can be
  /// replaced without consuming a room seat permanently.
  void clearUnusedInvites() {
    if (!isHost || started || preparing) return;
    for (final id in _invited.toList()) {
      if (_peerSeats.containsKey(id)) continue;
      _rtc.close(id);
      _invited.remove(id);
      _answered.remove(id);
      _open.remove(id);
      peerPaths.remove(id);
    }
    invitationLink = null;
    networkDiagnostic = null;
    message = null;
    notifyListeners();
  }

  Future<void> join(String name, Map<String, dynamic> offer) async {
    if (_room != null || guestPeer != null) {
      throw StateError('Already in a room.');
    }
    final cleanName = name.trim();
    if (cleanName.isEmpty || cleanName.length > 32) {
      throw StateError('Name must be 1–32 characters.');
    }
    if (offer['type'] != 'offer') {
      throw const FormatException('Expected a host invitation.');
    }
    _guestName = cleanName;
    roomId = offer['room'] as String;
    guestPeer = offer['peer'] as String;
    preparing = true;
    message = null;
    notifyListeners();
    try {
      final sdp = await _rtc.answer(guestPeer!, offer['sdp'] as String);
      _recordDiagnostic(
        'guest remote offer applied and local answer generated',
      );
      if (_disposed) return;
      answerLink = P2pLinks.link(
        kIsWeb
            ? Uri.base
            : Uri.parse('https://brandonp2412.github.io/stone-and-banner/'),
        {'type': 'answer', 'room': roomId, 'peer': guestPeer, 'sdp': sdp},
      );
    } on Object catch (e) {
      _rtc.close(guestPeer!);
      guestPeer = null;
      message = 'Cannot respond to invitation: $e';
    } finally {
      preparing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> acceptAnswer(String response) async {
    final data = P2pLinks.parse(response);
    final id = data['peer'] as String;
    if (!isHost ||
        data['type'] != 'answer' ||
        data['room'] != roomId ||
        !_invited.contains(id)) {
      throw StateError('Response does not match a pending invitation.');
    }
    if (_answered.contains(id)) return;
    // Retries must await the same actual operation; don't acknowledge an
    // in-flight answer before setRemoteDescription has succeeded.
    final accept = _acceptingAnswers.putIfAbsent(
      id,
      () => _rtc.accept(id, data['sdp'] as String),
    );
    try {
      await accept;
      if (_disposed) return;
      _answered.add(id);
      _recordDiagnostic('host remote answer applied');
      message = null;
      notifyListeners();
    } finally {
      if (identical(_acceptingAnswers[id], accept)) {
        _acceptingAnswers.remove(id);
      }
    }
  }

  void _onEvent(String peer, String type, String raw) {
    if (_disposed) return;
    if (type != 'message') {
      _recordDiagnostic(
        'transport event $type: ${type == 'ice' || type == 'diagnostic' || type == 'error' ? _redact(raw) : ''}',
      );
    }
    switch (type) {
      case 'open':
        _open.add(peer);
        if (!isHost && peer == guestPeer) {
          _send(peer, {
            'op': 'hello',
            'name': _guestName,
            if (_friendId != null) 'friendId': _friendId,
            if (_guestToken != null) 'token': _guestToken,
          });
        }
      case 'close':
        _open.remove(peer);
        if (isHost && _peerSeats.containsKey(peer)) {
          final seat = _peerSeats.remove(peer)!;
          _invited.remove(peer);
          _answered.remove(peer);
          peerPaths.remove(peer);
          _room!.seats[seat].connected = false;
          _broadcast();
        } else if (isHost) {
          _invited.remove(peer);
          _answered.remove(peer);
          peerPaths.remove(peer);
        } else if (!isHost && peer == guestPeer) {
          final wasConnected = connected;
          connected = false;
          pending = false;
          if (wasConnected) {
            message = 'Connection lost. Keep the host and guest sessions open.';
          }
        }
      case 'error':
        // A retired channel may report errors after its replacement is open.
        if (isHost && !_invited.contains(peer)) return;
        if (!isHost && peer != guestPeer) return;
        message ??= raw;
      case 'ice':
        networkDiagnostic = 'ICE: $raw';
      case 'diagnostic':
        networkDiagnostic = raw;
      case 'path':
        connectionPath = raw;
        peerPaths[peer] = raw;
      case 'message':
        try {
          if (raw.length > 131072) {
            throw const FormatException('Oversized peer message.');
          }
          final msg = Map<String, dynamic>.from(jsonDecode(raw) as Map);
          if (isHost) {
            _hostMessage(peer, msg);
          } else if (peer == guestPeer) {
            _guestMessage(msg);
          }
        } on Object catch (e) {
          message = 'Peer message rejected: $e';
        }
    }
    notifyListeners();
  }

  void _send(String peer, Map<String, Object?> msg) {
    if (_open.contains(peer)) _rtc.send(peer, jsonEncode(msg));
  }

  void _rejectGuest(String peer, String reason) {
    _send(peer, {'op': 'error', 'message': reason});
    _invited.remove(peer);
    _answered.remove(peer);
    // Let the reliable channel flush the rejection before tearing it down.
    Timer(const Duration(seconds: 1), () {
      if (!_disposed && !_peerSeats.containsKey(peer)) _rtc.close(peer);
    });
  }

  void _hostMessage(String peer, Map<String, dynamic> msg) {
    final room = _room!;
    if (msg['op'] == 'hello') {
      // The channel can open before setRemoteDescription's Future completes.
      // That first hello must not be discarded: it is the only greeting the
      // guest sends until an explicit name retry.
      if (!_invited.contains(peer) ||
          !_open.contains(peer) ||
          _peerSeats.containsKey(peer)) {
        return;
      }
      if (msg['name'] is! String) {
        throw const FormatException('Invalid player name.');
      }
      final token = msg['token'];
      final int number;
      if (token != null) {
        number = token is String ? room.seatFor(token) : -1;
        if (number <= 0 || botSeats.contains(number)) {
          _rejectGuest(peer, 'Invalid seat credential.');
          return;
        }
        // Invalidate the previous channel before closing it: a late close
        // must not mark the newly authenticated seat disconnected.
        for (final old
            in _peerSeats.keys.where((p) => _peerSeats[p] == number).toList()) {
          _peerSeats.remove(old);
          _open.remove(old);
          _invited.remove(old);
          _answered.remove(old);
          peerPaths.remove(old);
          _rtc.close(old);
        }
      } else {
        if (started || room.seats.length + botCount >= capacity) {
          _rejectGuest(peer, 'Room has no available player seats.');
          return;
        }
        number = room.seats.length;
        try {
          room.join(msg['name'] as String);
        } on StateError catch (error) {
          _send(peer, {'op': 'error', 'message': error.message});
          return;
        }
      }
      room.seats[number].connected = true;
      // Mark this invitation as fulfilled before counting unused invitations,
      // or the newly connected guest incorrectly evicts a reserved bot.
      _peerSeats[peer] = number;
      _recordFriend(number, msg['friendId']);
      if (!started) _planBotSeats();
      message = null;
      _send(peer, {
        'op': 'welcome',
        'room': room.id,
        'seat': number,
        'token': room.seats[number].token,
      });
      _broadcast();
      return;
    }
    final seat = _peerSeats[peer];
    if (seat == null) return;
    switch (msg['op']) {
      case 'friend_identity':
        _recordFriend(seat, msg['id']);
        _broadcast();
      case 'move':
        if (msg['id'] is! String ||
            msg['base'] is! int ||
            msg['event'] is! Map) {
          return;
        }
        if ((msg['generation'] ?? 0) != room.generation) {
          _send(peer, {
            'op': 'ack',
            'id': msg['id'],
            'ok': false,
            'error': 'Match changed; resynchronise.',
          });
          _stateFor(peer, seat);
          return;
        }
        final before = room.version;
        final reply = room.move(
          seat,
          msg['id'] as String,
          msg['base'] as int,
          Map<String, dynamic>.from(msg['event'] as Map),
        );
        _send(peer, reply);
        if (room.version != before) {
          _broadcast();
          _schedule();
        } else {
          _stateFor(peer, seat);
        }
      case 'fastForwardBots':
        _fastForwardFor(seat);
      case 'emote':
        if (msg['emoji'] is String) {
          // Identify the sender from the authenticated peer, never the payload.
          _publishEmote(seat, msg['emoji'] as String);
        }
      case 'sync':
        _stateFor(peer, seat);
      default:
        message = 'Unknown peer operation.';
    }
  }

  void _guestMessage(Map<String, dynamic> msg) {
    switch (msg['op']) {
      case 'emote':
        final from = msg['seat'];
        final emoji = msg['emoji'];
        if (from is int && emoji is String) _publishEmote(from, emoji);
      case 'welcome':
        if (msg['room'] != roomId || msg['seat'] is! int) return;
        seat = msg['seat'] as int;
        connected = true;
        message = null;
        if (msg['token'] is String && _guestRoomKey != null) {
          _guestToken = msg['token'] as String;
          P2pTransport.rememberGuestSession(
            _guestRoomKey!,
            _guestName,
            _guestToken!,
          );
        }
        // SDP exchange is finished. Release the signalling socket; gameplay
        // remains on the data channel and other guests can join/reconnect.
        final signalling = _signalling;
        _signalling = null;
        unawaited(signalling?.dispose());
      case 'lobby':
        capacity = msg['capacity'] as int;
        players = (msg['players'] as List).cast<String>();
        connectedPlayers = (msg['connected'] as List).cast<bool>();
        friendIds.clear();
        final ids = msg['friendIds'];
        if (ids is Map) {
          for (final entry in ids.entries) {
            final index = int.tryParse(entry.key.toString());
            if (index != null && index >= 0 && index < players.length) {
              _recordFriend(index, entry.value);
            }
          }
        }

        started = msg['started'] as bool;
        botSeats
          ..clear()
          ..addAll((msg['bots'] as List? ?? const []).cast<int>());
        botCount = botSeats.length;
        _guestBotDifficulty = BotDifficulty.parse(msg['botDifficulty']);
      case 'state':
        version = msg['version'] as int;
        generation = (msg['generation'] as int?) ?? 0;
        view = Map<String, dynamic>.from(msg['view'] as Map);
        game = RoomProtocol.readView(view!);
        pending = false;
      case 'ack':
        pending = false;
        if (msg['ok'] != true) {
          message = msg['error'] as String? ?? 'Move rejected.';
        }
      case 'error':
        message = msg['message'] as String? ?? 'Peer error.';
        if (!connected &&
            (message == 'Invalid seat credential.' ||
                message == 'Room has no available player seats.')) {
          final signalling = _signalling;
          _signalling = null;
          unawaited(signalling?.dispose());
        }
    }
  }

  void _stateFor(String peer, int seat) {
    final state = _room?.state;
    if (state != null) {
      _send(peer, {
        'op': 'state',
        'version': _room!.version,
        'generation': _room!.generation,
        'view': RoomProtocol.view(state, seat),
      });
    }
  }

  void _refreshHost() {
    final room = _room!;
    started = room.state != null;
    players = [for (final s in room.seats) s.name];
    connectedPlayers = [for (final s in room.seats) s.connected];
    capacity = room.capacity;
    version = room.version;
    generation = room.generation;
    view = room.state == null ? null : RoomProtocol.view(room.state!, 0);
    game = view == null ? null : RoomProtocol.readView(view!);
  }

  void _broadcast() {
    _refreshHost();
    for (final peer in _peerSeats.keys) {
      _send(peer, {
        ..._room!.lobby(),
        'bots': botSeats.toList()..sort(),
        'friendIds': {for (final e in friendIds.entries) '${e.key}': e.value},
      });
      _stateFor(peer, _peerSeats[peer]!);
    }
    notifyListeners();
  }

  /// Retry joining with a different unique name over the existing data channel.
  void retryName(String name) {
    final clean = name.trim();
    if (isHost || guestPeer == null || clean.isEmpty || clean.length > 32) {
      return;
    }
    _guestName = clean;
    message = null;
    _send(guestPeer!, {
      'op': 'hello',
      'name': _guestName,
      if (_friendId != null) 'friendId': _friendId,
    });
    notifyListeners();
  }

  void start() {
    final room = _room;
    if (!canStart || room == null) {
      throw StateError(
        'Connect friends or fill the remaining seats with bots.',
      );
    }
    const botNames = ['Mira', 'Oswin', 'Tamsin', 'Alden', 'Briar'];
    for (final index in botSeats.toList()..sort()) {
      if (index != room.seats.length) {
        throw StateError('A guest joined while assigning bot seats.');
      }
      final selected = botNames.firstWhere(
        (name) =>
            !room.seats.any((s) => s.name.toLowerCase() == name.toLowerCase()),
        orElse: () => 'Bot ${index + 1}',
      );
      room.join(selected).connected = true;
    }
    room.start(0);
    message = null;
    _broadcast();
    _schedule();
  }

  void playAgain() {
    if (!isHost || _room?.state?.phase != MatchPhase.finished) return;
    _room!.playAgain(0);
    _botFailedAtVersion = -1;
    _botFailures = 0;
    message = null;
    _broadcast();
    _schedule();
  }

  bool get botsActing {
    final state = game;
    return state != null &&
        state.phase != MatchPhase.finished &&
        botSeats.contains(
          AiTurnCoordinator.actingSeat(state, botSeats.contains),
        );
  }

  void fastForwardBots() {
    if (!connected || !botsActing) return;
    if (isHost) {
      _fastForwardFor(0);
    } else if (guestPeer != null) {
      _send(guestPeer!, {'op': 'fastForwardBots'});
    }
  }

  void _fastForwardFor(int seat) {
    if (!connected || !isHost || !botsActing || botSeats.contains(seat)) return;
    _fastForwardRequester = seat;
    _fastForwardingBots = true;
    _syncAi();
    _ai.fastForward();
  }

  void dispatch(MatchEvent event) {
    if (!connected || pending || game == null) return;
    final id = _randomId(16);
    if (isHost) {
      final room = _room!;
      final reply = room.move(0, id, room.version, event.toJson());
      if (reply['ok'] == true) {
        _broadcast();
        _schedule();
      } else {
        message = reply['error'] as String?;
        notifyListeners();
      }
    } else if (guestPeer != null) {
      pending = true;
      _send(guestPeer!, {
        'op': 'move',
        'id': id,
        'base': version,
        'generation': generation,
        'event': event.toJson(),
      });
      notifyListeners();
    }
  }

  void _schedule() {
    final room = _room;
    final state = room?.state;
    if (state == null || state.phase == MatchPhase.finished) {
      _clock?.cancel();
      _syncAi();
      return;
    }
    final key = [
      state.turnSerial,
      state.active,
      state.pendingDiscards.keys.join(','),
      state.tactical?.id,
      state.tactical?.responder,
    ].join(':');
    if (_clockKey == key && _clock?.isActive == true) {
      _syncAi();
      return;
    }
    _clock?.cancel();
    _clockKey = key;
    // A human needs enough time to inspect offers and compose a reply before
    // the host automatically advances the match. AI actions do not use this
    // allowance; they run on their own bounded cadence.
    _clock = Timer(const Duration(seconds: 150), () {
      final current = room!.state;
      if (current == null) return;
      final tactical = current.tactical;
      final advanced = tactical != null
          ? room.timeout(tactical.id, tactical.responder)
          : room.advanceIdle(room.version);
      if (advanced) _broadcast();
      _schedule();
    });
    _syncAi();
  }

  @override
  void dispose() {
    _disposed = true;
    _ai.pause();
    _clock?.cancel();
    _botRecoveryTimer?.cancel();
    _botTradeGraceTimer?.cancel();
    _signallingRetry?.cancel();
    if (isHost) P2pTransport.setHosting(false);
    unawaited(_signalling?.dispose());
    _rtc.dispose();
    super.dispose();
  }
}
