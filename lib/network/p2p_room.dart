import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/ai_turn_coordinator.dart';
import '../engine/heuristic_ai.dart';

import '../engine/match.dart';
import '../engine/card_destruction.dart';
import '../engine/emotes.dart';
import '../engine/bot_emotes.dart';
import 'p2p_links.dart';
import 'friends.dart';
import 'p2p_signalling.dart';
import 'p2p_transport.dart';
import 'room_host.dart';
import 'room_protocol.dart';

part 'p2p_room_signalling.dart';
part 'p2p_room_bots.dart';
part 'p2p_room_messages.dart';

MatchEvent? _chooseMultiplayerBotEvent(
  (MatchState, BotDifficulty, bool, Set<int>) input,
) => HeuristicAi(
  difficulty: input.$2,
  trades: input.$3,
  humanSeats: input.$4,
).choose(input.$1);

String _randomId(int bytes) {
  final rng = Random.secure();
  return [
    for (var i = 0; i < bytes; i++)
      rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// One authoritative host device, with private views sent over WebRTC.
class P2pRoom extends ChangeNotifier {
  void _notifyRoomChanged() => notifyListeners();

  P2pRoom({
    Duration botMoveDelay = const Duration(milliseconds: 2400),
    this._humanTradeGrace = const Duration(seconds: 12),
    this.shuffleTurns = false,
    this.turnDuration = const Duration(seconds: 150),
    this.enableSignalling = P2pSignalling.enabled,
    this.onCheckpoint,
    @visibleForTesting AiDecision? botDecisionForTest,
  }) {
    _ai = AiTurnCoordinator(
      read: () => _room?.state,
      commit: _commitBotMove,
      isComputerSeat: botSeats.contains,
      difficulty: () => botDifficulty,
      trades: () => !autoSkipBots,
      delay: botMoveDelay,
      decide:
          botDecisionForTest ??
          (state) => compute(_chooseMultiplayerBotEvent, (
            state,
            botDifficulty,
            !autoSkipBots,
            _ai.humanSeats(state),
          )),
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
  final Duration turnDuration;
  final bool enableSignalling;
  final void Function(String)? onCheckpoint;
  String? _checkpointRevision;

  Future<void> _loadGuestSeat(String key) async {
    if (_guestToken != null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _guestToken ??= prefs.getString('multiplayerSeat.$key');
    } on Object {
      // An in-memory seat remains available when local storage is unavailable.
    }
  }

  Future<void> _saveGuestSeat(String key, String token) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('multiplayerSeat.$key', token);
    } on Object {
      // The live room can still use the in-memory credential.
    }
  }

  bool get paused =>
      started &&
      (!connected ||
          _guestAwaitingSnapshot ||
          connectedPlayers.contains(false));

  void restoreHost(String checkpoint) {
    if (_room != null || guestPeer != null) {
      throw StateError('Already in a room.');
    }
    final data = Map<String, dynamic>.from(jsonDecode(checkpoint) as Map);
    final restored = HostedRoom.fromPrivateJson(data);
    if (restored.state == null) {
      throw StateError('Saved match has not started.');
    }
    final key = data['signallingKey'] as String?;
    if (key != null && !RegExp(r'^[0-9a-f]{32}$').hasMatch(key)) {
      throw const FormatException('Invalid invitation key.');
    }
    _room = restored;
    botSeats.addAll(restored.computerSeats);
    botCount = botSeats.length;
    _signallingKey = key;
    _openHostedRoom();
    _schedule();
  }

  void _saveCheckpoint() {
    final room = _room;
    if (room?.state == null || onCheckpoint == null) return;
    final revision =
        '${room!.id}:${room.generation}:${room.version}:$_signallingKey';
    if (_checkpointRevision == revision) return;
    onCheckpoint!(
      jsonEncode({
        ...room.toPrivateJson(),
        'bots': botSeats.toList(),
        'signallingKey': _signallingKey,
      }),
    );
    _checkpointRevision = revision;
  }

  static const _seatStillConnected =
      'Your seat is still connected. Try reconnecting again.';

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
  final _destructionPause = DestructionPause();
  bool get presentingDestruction => _destructionPause.active;
  bool autoSkipBots = false;

  /// Whether the host is skipping the bots right now, as its last snapshot
  /// said. A guest must present skipped bot turns the way the host does:
  /// without it, every bot roll arrives as an ordinary animated roll.
  bool _hostSkippingBots = false;
  bool _broadcastSkipping = false;
  bool get skippingBots => isHost
      ? _fastForwardingBots ||
            (autoSkipBots &&
                botsActing &&
                botSeats.contains(game?.actingSeat) &&
                !_botOfferForHuman(game))
      : _hostSkippingBots;

  /// A bot's standing offer that a person in the room can answer. Skipping
  /// bot turns stops for it, so the offer is seen and can be answered.
  bool _botOfferForHuman(MatchState? s) =>
      s != null &&
      s.phase == MatchPhase.actions &&
      s.tactical == null &&
      botSeats.contains(s.active) &&
      s.offers.any(
        (o) =>
            o.proposer == s.active &&
            o.id != _botTradeGraceExpiredId &&
            List.generate(
              s.players.length,
              (seat) => seat,
            ).any((seat) => !botSeats.contains(seat) && o.canRespond(seat)),
      );
  void setAutoSkipBots(bool value) {
    // A guest follows the host's setting, which arrives with each snapshot.
    if (!isHost && started) return;
    autoSkipBots = value;
    _syncAi();
    if (isHost && _room?.state != null) {
      for (final peer in _peerSeats.keys) {
        _stateFor(peer, _peerSeats[peer]!);
      }
    }
    notifyListeners();
  }

  int? _fastForwardRequester;
  int _botFailures = 0;
  int _botFailedAtVersion = -1;
  Future<void> get aiSettled => _ai.settled;
  HostedRoom? _room;
  final Map<String, int> _peerSeats = {};
  final Map<int, String> friendIds = {};

  /// Only connected human participants of a started match, never lobby-only
  /// encounters or bots. IDs can arrive after the match has started.
  List<FriendContact> get playedWith => [
    if (started && connected && seat != null)
      for (var i = 0; i < players.length; i++)
        if (i != seat &&
            !botSeats.contains(i) &&
            i < connectedPlayers.length &&
            connectedPlayers[i] &&
            validFriendId(friendIds[i]))
          FriendContact(friendIds[i]!, players[i]),
  ];

  String? _friendId;
  String? get onlineRoomKey => _signalling != null ? _signallingKey : null;

  /// The signalling key of the lobby this room hosted or joined, if any.
  String? get lobbyKey => _signallingKey ?? _guestRoomKey;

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

  /// Not saved in checkpoints: two tabs restoring one match would otherwise
  /// keep replacing each other's signalling socket.
  late final String _hostSession = _randomId(16);

  /// Offers already generated, resent if the socket died before delivery.
  final Map<String, String> _signalledOffers = {};
  Timer? _signallingRetry;
  int _signallingFailures = 0;
  String? roomLink, signallingError, joinStatus;
  bool signallingPreparing = false;
  bool joiningOneLink = false;
  bool oneLinkGuest = false;

  final Set<String> _open = {};
  Timer? _clock;
  String? _clockKey;
  final _turnClock = Stopwatch();
  late Duration _turnAllowance = turnDuration;
  bool _guestAwaitingSnapshot = false;
  bool _guestFirstSnapshot = false;
  Timer? _guestSyncTimeout;
  String? _pendingMoveId;
  String? _pendingUndoId;

  /// Host-published availability of the local seat's undo, refreshed with
  /// every authoritative snapshot.
  bool hostCanUndo = false;

  /// Marks the snapshot broadcast that follows a successful undo, so guests
  /// accept the version regression instead of discarding it as stale.
  bool _undoBroadcast = false;
  final _guestTurnClock = Stopwatch();
  int? _guestTurnRemainingMs;

  int? get _hostTurnRemainingMs => switch (true) {
    _ when _clockKey == null => null,
    _ =>
      (_turnAllowance.inMilliseconds -
              (_turnClock.isRunning ? _turnClock.elapsedMilliseconds : 0))
          .clamp(0, 150000),
  };

  int? get turnSecondsRemaining {
    final remaining = switch (true) {
      _ when isHost => _hostTurnRemainingMs,
      _ =>
        _guestTurnRemainingMs == null
            ? null
            : (_guestTurnRemainingMs! - _guestTurnClock.elapsedMilliseconds)
                  .clamp(0, 150000),
    };
    return remaining == null ? null : (remaining / 1000).ceil();
  }

  String _guestName = 'Player';
  String? _guestRoomKey, _guestToken;
  Timer? _guestRetry;
  int _guestRetryFailures = 0;
  bool _guestLeaving = false;

  /// Revalidate the current WebRTC channel on resume. Safari can suspend its
  /// timers and deliver a transport open before the authoritative snapshot.
  void refreshAfterResume() {
    if (_disposed || isHost || !connected || guestPeer == null) return;
    if (started) {
      _guestAwaitingSnapshot = true;
      _guestTurnClock.stop();
    }
    _send(guestPeer!, {'op': 'sync'});
    _armGuestSyncTimeout();
    notifyListeners();
  }

  Timer? _hostSilenceTimer, _hostSilenceProbe;
  DateTime _lastHostMessage = DateTime.now();

  /// A host that vanished (screen off, tab frozen, network lost) can leave
  /// the guest channel looking open. After a quiet spell the guest asks for
  /// a snapshot; no reply means the host is gone, so reconnect rather than
  /// letting the turn clock run out on a dead match.
  void _watchHostSilence() {
    _hostSilenceTimer ??= Timer.periodic(const Duration(seconds: 5), (_) {
      final peer = guestPeer;
      if (_disposed || isHost || peer == null || !connected || !started) {
        return;
      }
      if (_hostSilenceProbe != null || _guestAwaitingSnapshot || pending) {
        return;
      }
      if (DateTime.now().difference(_lastHostMessage) <
          const Duration(seconds: 20)) {
        return;
      }
      final probeStart = DateTime.now();
      _send(peer, {'op': 'sync', 'from': version, 'generation': generation});
      _hostSilenceProbe = Timer(const Duration(seconds: 8), () {
        _hostSilenceProbe = null;
        if (_disposed || isHost || guestPeer != peer) return;
        if (_lastHostMessage.isAfter(probeStart)) return;
        _recordDiagnostic('host stopped responding; reconnecting');
        _rtc.close(peer);
        _onEvent(peer, 'close', '');
      });
    });
  }

  void _armGuestSyncTimeout() {
    _guestSyncTimeout?.cancel();
    _guestSyncTimeout = Timer(const Duration(seconds: 6), () {
      if (_disposed || isHost || (!_guestAwaitingSnapshot && !pending)) return;
      final peer = guestPeer;
      if (peer == null) return;
      // A stuck acknowledgement or missing snapshot must not strand the UI.
      _rtc.close(peer);
      _onEvent(peer, 'close', '');
    });
  }

  bool _saidGoodbye = false;

  /// True once the host said it closed this lobby on purpose.
  bool hostClosed = false;

  /// Tell the other side this leave is deliberate. A host learns at once
  /// that the guest's seat is empty (so it can invite them again), and the
  /// guests of a closed lobby stop trying to reconnect to it. A paused match
  /// sends nothing: its guests keep waiting for the host to resume.
  void sayGoodbye() {
    if (_disposed || _saidGoodbye || (isHost && started)) return;
    final peers = isHost ? _peerSeats.keys.toList() : [?guestPeer];
    for (final peer in peers.where(_open.contains)) {
      _send(peer, {'op': isHost ? 'closed' : 'leave'});
      _saidGoodbye = true;
    }
  }

  void leaveGuestSession() {
    _guestLeaving = true;
    _guestRetry?.cancel();
    _guestSyncTimeout?.cancel();
    P2pTransport.clearGuestSession(_guestRoomKey);
  }

  void _retryGuest() {
    if (_disposed ||
        _guestLeaving ||
        isHost ||
        connected ||
        _guestRoomKey == null ||
        _guestToken == null ||
        _guestRetry?.isActive == true) {
      return;
    }
    final seconds = (1 << _guestRetryFailures.clamp(0, 4)).clamp(1, 16);
    _guestRetryFailures++;
    _guestRetry = Timer(Duration(seconds: seconds), () {
      _guestRetry = null;
      if (canReconnectGuest) {
        unawaited(reconnectGuest());
      } else {
        _retryGuest();
      }
    });
  }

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
        'allPlayersConnected': connected && !connectedPlayers.contains(false),
        'matchPaused': paused,
        'preparing': preparing,
        'started': started,
        'waitingForResponse':
            isHost && _invited.any((id) => !_answered.contains(id)),
        'guestAnswerGenerated': answerLink != null,
        'hasSeatCredential': _guestToken != null,
        'hasRecoveryRoomKey': isHost
            ? _signallingKey != null
            : _guestRoomKey != null,
        'activePeerConnections': ids.length,
        'successfulPeerChannels': _open.length,
        'seatsConnected': connectedPlayers.where((value) => value).length,
      },
      'uiError': _redact(uiError),
      'signalling': {
        'enabled': enableSignalling,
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
  Timer? _botEmoteReply;
  MatchState? _lastEmoteState;
  int emoteSerial = 0;
  String? emote;
  int? emoteSeat;

  /// The latest reactions, so two that land together both show.
  List<EmoteEvent> recentEmotes = const [];
  // Accept the old smile from clients still running a previous release.
  static const supportedEmotes = {...gameEmotes, '😄'};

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
    recentEmotes = [
      ...recentEmotes.skip(
        recentEmotes.length > 7 ? recentEmotes.length - 7 : 0,
      ),
      (seat: player, emoji: emoji, serial: emoteSerial),
    ];
    if (isHost) {
      for (final peer in _peerSeats.keys) {
        _send(peer, {'op': 'emote', 'seat': player, 'emoji': emoji});
      }
    }
    notifyListeners();
    if (isHost && !botSeats.contains(player) && game != null) {
      _scheduleBotEmote(
        BotEmotes.reply(
          _room!.state!.board.seed,
          botSeats,
          player,
          emoji,
          emoteSerial,
        ),
        replace: true,
      );
    }
  }

  void _scheduleBotEmote(BotEmote? reaction, {bool replace = false}) {
    if (replace) _botEmoteReply?.cancel();
    if (reaction == null || (_botEmoteReply?.isActive ?? false)) return;
    final generation = _room?.generation;
    _botEmoteReply = Timer(reaction.delay, () {
      if (!_disposed &&
          started &&
          _room?.generation == generation &&
          botSeats.contains(reaction.seat) &&
          !_fastForwardingBots) {
        _publishEmote(reaction.seat, reaction.emoji);
      }
    });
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
    _openHostedRoom();
  }

  void _openHostedRoom() {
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
    _recordDiagnostic('host signalling enabled: $enableSignalling');
    if (enableSignalling) unawaited(_activateOneLink());
    notifyListeners();
  }

  /// Reuse one room key across mobile suspension or signalling network loss.
  void ensureInvitesConnected() {
    // After a suspension the old socket may look open but be dead; probe it
    // so a stale one is replaced and returning guests can rejoin.
    if (!_disposed && isHost && _signalling != null) {
      _signalling!.checkAlive();
      return;
    }
    if (!_disposed &&
        isHost &&
        _signalling == null &&
        !signallingPreparing &&
        enableSignalling) {
      _signallingRetry?.cancel();
      unawaited(_activateOneLink());
    }
  }

  Future<void> joinByRoomLink(String name, String key) async {
    if (_room != null || guestPeer != null || joiningOneLink) {
      throw StateError('Already joining or in a room.');
    }
    final saved = P2pTransport.guestSession(key);
    if (_guestRoomKey != key) _guestToken = null;
    _guestRoomKey = key;
    _guestToken ??= saved != null && saved['key'] == key
        ? saved['token']
        : null;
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
      if (_disposed) {
        await client.dispose();
        return;
      }
      _signalling = client;
      final offer = await offerReady.future.timeout(
        const Duration(seconds: 35),
        onTimeout: () => throw StateError(
          'No offer arrived from the host signalling socket. '
          'Copy diagnostics to see the server state, or retry joining.',
        ),
      );
      if (_disposed) return;
      await join(name, {
        'type': 'offer',
        'room': offer['room'],
        'peer': offer['peer'],
        'sdp': offer['sdp'],
      });
      if (_disposed) return;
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
      final roomState = client != null && guestPeer == null
          ? await P2pSignalling.probeRoom(key, onDiagnostic: _recordSignalling)
          : null;
      await client?.dispose();
      if (identical(_signalling, client)) _signalling = null;
      if (roomState == 'host_absent') throw const HostOfflineError();
      rethrow;
    } finally {
      joinStatus = null;
      joiningOneLink = false;
      preparing = false;
      if (!_disposed) notifyListeners();
    }
  }

  bool get canReconnectGuest =>
      !_disposed &&
      !_guestLeaving &&
      !isHost &&
      !connected &&
      !preparing &&
      !joiningOneLink &&
      _guestToken != null &&
      _guestRoomKey != null;

  Future<void> reconnectGuest() async {
    if (!canReconnectGuest) return;
    _guestRetry?.cancel();
    _guestRetry = null;
    final oldPeer = guestPeer;
    guestPeer = null;
    if (oldPeer != null) {
      _open.remove(oldPeer);
      peerPaths.remove(oldPeer);
      _rtc.close(oldPeer);
    }
    final previous = _signalling;
    _signalling = null;
    unawaited(previous?.dispose());
    try {
      await joinByRoomLink(_guestName, _guestRoomKey!);
    } on Object {
      if (_disposed) return;
      message = 'Could not reconnect to your room. Retrying automatically.';
      notifyListeners();
      _retryGuest();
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

  /// Inject only decoded guest messages for deterministic protocol regression tests.
  @visibleForTesting
  void receiveGuestMessageForTest(Map<String, dynamic> message) {
    if (isHost) throw StateError('Guest room required');
    _guestMessage(message);
    notifyListeners();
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

  /// One unique invitation per remote participant. Host device must stay online.
  Future<void> invite() async {
    final room = _room;
    if (!isHost || room == null || (started && !paused)) {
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
      invitationLink = P2pLinks.link(kIsWeb ? Uri.base : P2pLinks.website, {
        'type': 'offer',
        'room': room.id,
        'peer': id,
        'sdp': sdp,
      });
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
    if (!isHost || (started && !paused) || preparing) return;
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
      if (_guestRoomKey != null) await _loadGuestSeat(_guestRoomKey!);
      await _loadGuestSeat(roomId!);
      if (_disposed) return;
      final sdp = await _rtc.answer(guestPeer!, offer['sdp'] as String);
      _recordDiagnostic(
        'guest remote offer applied and local answer generated',
      );
      if (_disposed) return;
      answerLink = P2pLinks.link(kIsWeb ? Uri.base : P2pLinks.website, {
        'type': 'answer',
        'room': roomId,
        'peer': guestPeer,
        'sdp': sdp,
      });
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
      if (_guestToken != null) 'token': _guestToken,
      if (seat != null) 'reconnect': true,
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
    if (!isHost || paused || _room?.state?.phase != MatchPhase.finished) return;
    _room!.playAgain(0);
    _botFailedAtVersion = -1;
    _botFailures = 0;
    message = null;
    _broadcast();
    _schedule();
  }

  bool get botsActing {
    final state = game;
    return !paused &&
        state != null &&
        state.phase != MatchPhase.finished &&
        botSeats.contains(
          AiTurnCoordinator.actingSeat(state, botSeats.contains),
        );
  }

  // AI may answer a trade during a human turn. That does not make it a
  // bot-owned turn and must never replace that human's normal controls.
  bool get canFastForwardBots =>
      connected &&
      !paused &&
      !pending &&
      game != null &&
      game!.phase != MatchPhase.finished &&
      botSeats.contains(game!.actingSeat) &&
      botsActing;

  void fastForwardBots() {
    if (!canFastForwardBots) return;
    if (isHost) {
      _fastForwardFor(0);
    } else if (guestPeer != null) {
      _send(guestPeer!, {'op': 'fastForwardBots'});
    }
  }

  void _fastForwardFor(int seat) {
    if (!isHost || !canFastForwardBots || botSeats.contains(seat)) return;
    _fastForwardRequester = seat;
    _fastForwardingBots = true;
    _syncAi();
    _ai.fastForward();
  }

  void dispatch(MatchEvent event) {
    if (!connected || paused || pending || game == null) return;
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
      _pendingMoveId = id;
      _send(guestPeer!, {
        'op': 'move',
        'id': id,
        'base': version,
        'generation': generation,
        'event': event.toJson(),
      });
      _armGuestSyncTimeout();
      notifyListeners();
    }
  }

  /// Whether the local seat may rewind its own last deterministic action.
  bool get canUndo {
    if (!connected || paused || pending || game == null) return false;
    if (isHost) {
      final room = _room;
      return room != null && room.canUndoFor(0);
    }
    return hostCanUndo;
  }

  void undo() {
    if (!connected || paused || pending || game == null) return;
    final id = _randomId(16);
    if (isHost) {
      final room = _room!;
      final reply = room.undo(0, id, room.version);
      if (reply['ok'] == true) {
        _undoBroadcast = true;
        _broadcast();
        _undoBroadcast = false;
        _schedule();
      } else {
        message = reply['error'] as String?;
        notifyListeners();
      }
    } else if (guestPeer != null) {
      pending = true;
      _pendingUndoId = id;
      _send(guestPeer!, {
        'op': 'undo',
        'id': id,
        'base': version,
        'generation': generation,
      });
      _armGuestSyncTimeout();
      notifyListeners();
    }
  }

  void _schedule() {
    final room = _room;
    final state = room?.state;
    if (room == null || state == null || state.phase == MatchPhase.finished) {
      _clock?.cancel();
      _turnClock
        ..stop()
        ..reset();
      _clockKey = null;
      _syncAi();
      return;
    }
    if (room.waitingForPlayers) {
      if (_turnClock.isRunning) {
        _turnAllowance = Duration(milliseconds: _hostTurnRemainingMs ?? 0);
        _clock?.cancel();
        _turnClock.stop();
      }
      _syncAi();
      return;
    }
    final key = [
      room.generation,
      state.turnSerial,
      state.active,
      state.blocksTurnForDiscard,
      state.tactical?.id,
      state.tactical?.responder,
    ].join(':');
    if (_clockKey == key && _clock?.isActive == true) {
      _syncAi();
      return;
    }
    if (_clockKey != key) {
      _turnAllowance = turnDuration;
    } else if (_turnClock.isRunning) {
      // The deadline expired but idle advancement stayed in the same turn
      // (e.g. automatically rolling). Do not grant another full turn.
      _turnAllowance = const Duration(seconds: 1);
    }
    _clock?.cancel();
    _clockKey = key;
    _turnClock
      ..reset()
      ..start();
    // A human needs enough time to inspect offers and compose a reply before
    // the host automatically advances the match. AI actions do not use this
    // allowance; they run on their own bounded cadence.
    _clock = Timer(_turnAllowance, () {
      final current = room.state;
      if (current == null || room.waitingForPlayers) return;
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
    _hostSilenceTimer?.cancel();
    _hostSilenceProbe?.cancel();
    _disposed = true;
    _destructionPause.cancel();
    _botEmoteReply?.cancel();
    _ai.pause();
    _clock?.cancel();
    _botRecoveryTimer?.cancel();
    _botTradeGraceTimer?.cancel();
    _signallingRetry?.cancel();
    _guestRetry?.cancel();
    _guestSyncTimeout?.cancel();
    if (isHost) P2pTransport.setHosting(false);
    unawaited(_signalling?.dispose());
    if (_saidGoodbye) {
      // Let the goodbye flush before the channels close.
      final rtc = _rtc;
      Timer(const Duration(milliseconds: 500), rtc.dispose);
    } else {
      _rtc.dispose();
    }
    super.dispose();
  }
}

/// A guest tried a room link while nobody was hosting that room.
class HostOfflineError implements Exception {
  const HostOfflineError();

  @override
  String toString() =>
      'The host is not online. Ask them to open Multiplayer and keep the '
      'lobby open, then tap Join game again.';
}
