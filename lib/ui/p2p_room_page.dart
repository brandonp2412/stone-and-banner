import 'menu_section.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'compact_layout.dart';
import 'bot_difficulty_picker.dart';

import 'package:material_ui/material_ui.dart';

import 'game_colors.dart';
import 'game_notice.dart';
import 'lobby_join_feedback.dart';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'friends_page.dart';

import '../engine/world_seed.dart';
import '../engine/match.dart';
import '../network/p2p_links.dart';
import '../network/friends.dart';
import '../network/p2p_room.dart';
import '../network/p2p_signalling.dart';
import '../network/room_host.dart';
import '../network/p2p_transport.dart';
import 'match_screen.dart';
import 'lan_room_page.dart';

part 'p2p_room_setup.dart';
part 'p2p_room_lobby.dart';

class P2pRoomPage extends StatefulWidget {
  const P2pRoomPage({
    super.key,
    this.onExitToHome,
    this.friends,
    this.initialRoomKey,
    this.initialInviteLink,
    this.enableSignalling = P2pSignalling.enabled,
    this.autoHost = false,
  });

  /// Host straight away, e.g. to send queued friend invitations.
  final bool autoHost;
  final FriendsController? friends;
  final String? initialRoomKey;
  final String? initialInviteLink;

  // A warm Android intent belongs to the existing lobby, not a second room.
  static _P2pRoomPageState? _androidRoom;
  static Future<bool> deliverAndroidInvite(String link) async {
    final state = _androidRoom;
    if (state == null || !state.mounted) return false;
    await state._receiveAndroidInvite(link);
    return true;
  }

  final bool enableSignalling;

  final VoidCallback? onExitToHome;

  /// The host's last player count, read before the first frame so the
  /// Total players choice opens on it instead of animating from 3.
  static int? _lastHostSeats;
  static const hostSeatsKey = 'multiplayer_host_seats';

  static int? _validSeats(Object? value) =>
      value is int && value >= 3 && value <= 6 ? value : null;

  /// Loads the saved player count; called at startup before `runApp`.
  static Future<void> restoreHostSeats() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _lastHostSeats = _validSeats(prefs.get(hostSeatsKey));
    } on Object {
      // Fall back to 3 players when preferences are unavailable.
    }
  }

  @override
  State<P2pRoomPage> createState() => _P2pRoomPageState();
}

class _P2pRoomPageState extends State<P2pRoomPage> with WidgetsBindingObserver {
  void _updateView(VoidCallback update) => setState(update);

  late final P2pRoom room;
  final _joinFeedback = LobbyJoinFeedback();
  final name = TextEditingController(text: 'Host');
  final answerField = TextEditingController();
  final inviteField = TextEditingController();
  Map<String, dynamic>? incoming;
  String? parseError;
  int seats = P2pRoomPage._lastHostSeats ?? 3;
  bool applying = false;
  bool? responseDelivered;
  bool forwardingResponse = false;
  bool _leaveApproved = false;
  bool _wasInRoom = false;
  bool _browserBackProtected = false;

  void _syncBrowserBack() {
    final protect = room.roomId != null && !_leaveApproved;
    if (_browserBackProtected == protect) return;
    _browserBackProtected = protect;
    P2pTransport.setRoomBackHandler(
      protect ? () => unawaited(_requestLeave()) : null,
    );
  }

  bool _leavePromptOpen = false;
  bool _serviceStarted = false;
  bool _hasSavedName = false;
  bool _hostSeatsEdited = false;
  static const _hostSeatsKey = P2pRoomPage.hostSeatsKey;
  static const _service = MethodChannel('stone_and_banner/multiplayer');

  void _syncBackgroundService() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final shouldRun = room.roomId != null;
    if (shouldRun == _serviceStarted) return;
    _serviceStarted = shouldRun;
    unawaited(
      _service.invokeMethod<void>(shouldRun ? 'start' : 'stop').catchError((
        Object error,
      ) {
        if (mounted && shouldRun) {
          room.message =
              'Android could not protect the background connection: $error';
          setState(() {});
        }
      }),
    );
  }

  String? receivedResponseLink;
  String? _savedHost;
  static const _hostCheckpointKey = 'onlineHostedMatch';

  Future<void> _saveHostedMatch(String checkpoint) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(_hostCheckpointKey, checkpoint)) {
        throw StateError('Could not save the hosted match.');
      }
    } on Object {
      if (mounted) {
        setState(() => room.message = 'Could not save the hosted match.');
      }
    }
  }

  void _resumeHostedMatch() {
    try {
      room.restoreHost(_savedHost!);
    } on Object {
      setState(() => room.message = 'Could not restore the saved match.');
    }
  }

  Future<void> _restorePreferences() async {
    final SharedPreferences prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } on Object {
      return;
    }
    if (!mounted || room.roomId != null) return;
    room.setAutoSkipBots(prefs.getBool('onlineAutoSkipBots') ?? false);
    setState(() => _savedHost = prefs.getString(_hostCheckpointKey));
    final savedSeats = P2pRoomPage._validSeats(prefs.get(_hostSeatsKey));
    if (savedSeats != null) P2pRoomPage._lastHostSeats = savedSeats;
    if (!_hostSeatsEdited && savedSeats != null && savedSeats != seats) {
      setState(() => seats = savedSeats);
    }
    final saved = prefs.getString(playerNameKey);
    if (saved != null && (name.text == 'Host' || name.text == 'Guest')) {
      name.text = saved;
      _hasSavedName = true;
    }
  }

  Future<void> _selectHostSeats(int count) async {
    _hostSeatsEdited = true;
    P2pRoomPage._lastHostSeats = count;
    setState(() => seats = count);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_hostSeatsKey, count);
    } on Object {
      // Hosting still works when preferences are unavailable.
    }
  }

  Future<void> _saveName() async {
    final playerName = name.text.trim();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(playerNameKey, playerName);
      final friends = widget.friends;
      if (friends != null &&
          playerName.isNotEmpty &&
          playerName.length <= playerNameMaxLength &&
          friends.displayName != playerName) {
        await friends.setDisplayName(playerName);
      }
    } on Object {
      /* Preferences are optional for joining. */
    }
  }

  void _host() {
    try {
      room.host(name.text, seats, randomWorldSeed());
      unawaited(_saveName());
    } on Object catch (e) {
      setState(() => parseError = '$e');
    }
  }

  Future<void> _join() async {
    if (room.preparing || room.joiningOneLink) return;
    parseError = null;
    try {
      unawaited(_saveName());
      if (incoming!['type'] == 'room') {
        await room.joinByRoomLink(name.text, incoming!['key'] as String);
      } else {
        await room.join(name.text, incoming!);
        final answer = room.answerLink;
        if (kIsWeb && answer != null) unawaited(_deliverResponse(answer));
      }
    } on Object catch (e) {
      if (mounted) setState(() => parseError = '$e');
    }
  }

  Future<void> _pasteInvite() async {
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    if (clipboard?.text == null) {
      setState(() => parseError = 'Clipboard has no invitation link.');
      return;
    }
    inviteField.text = clipboard!.text!;
    _useInviteLink();
  }

  void _openFriends() {
    final friends = widget.friends;
    if (friends == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            FriendsPage(controller: friends, room: room, hostName: name.text),
      ),
    );
  }

  Future<void> _deliverResponse(String link) async {
    if (forwardingResponse) return;
    setState(() {
      forwardingResponse = true;
      responseDelivered = null;
    });
    final delivered = await P2pTransport.forwardAnswer(link);
    if (!mounted) return;
    setState(() {
      responseDelivered = delivered;
      forwardingResponse = false;
    });
  }

  @override
  void initState() {
    super.initState();
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      P2pRoomPage._androidRoom = this;
    }
    WidgetsBinding.instance.addObserver(this);
    room = P2pRoom(
      shuffleTurns: true,
      enableSignalling: widget.enableSignalling,
      onCheckpoint: (checkpoint) => unawaited(_saveHostedMatch(checkpoint)),
    )..addListener(_refresh);
    final friends = widget.friends;
    if (friends != null && friendsAvailable) {
      friends.onNotice = _friendNotice;
      friends.leaveRoom = _leaveForInvitation;
      unawaited(
        friends.initialize().then((_) {
          if (mounted) room.setFriendIdentity(friends.id);
        }),
      );
    }
    if (widget.initialRoomKey case final key?) {
      incoming = {'type': 'room', 'key': key};
      _prepareRoomJoin(key, autoJoinWithSavedName: true);
      return;
    }
    final restored = _restorePreferences();
    unawaited(restored);
    if (widget.autoHost) {
      unawaited(
        restored.then((_) {
          if (mounted && room.roomId == null && !room.preparing) _host();
        }),
      );
      return;
    }
    if (widget.initialInviteLink case final link?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_receiveAndroidInvite(link));
      });
      return;
    }
    final incomingLink = P2pTransport.initialLink();
    if (incomingLink != null) {
      try {
        incoming = P2pLinks.parse(incomingLink);
        if (incoming!['type'] == 'offer' || incoming!['type'] == 'room') {
          if (incoming!['type'] == 'room') {
            final key = incoming!['key'] as String;
            // Opened from a friend-invite notification: the tap is the
            // answer, so skip the duplicate in-app invitation for the lobby.
            if (incoming!['via'] == 'invite') widget.friends?.answerRoom(key);
            // A room link is a one-tap invitation: join as soon as a name is
            // known, from a saved seat or the persistent player name, so
            // pasting a link into a browser joins without another tap.
            _prepareRoomJoin(key, autoJoinWithSavedName: true);
          } else {
            name.text = 'Guest';
          }
        }
        if (incoming!['type'] == 'answer') {
          receivedResponseLink = incomingLink;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _deliverResponse(incomingLink);
          });
        }
      } on Object catch (e) {
        parseError = '$e';
      }
    }
  }

  Future<void> _receiveAndroidInvite(String link) async {
    try {
      final invite = P2pLinks.parse(link);
      if (invite['type'] == 'answer') {
        if (!room.isHost || room.roomId == null) {
          throw const FormatException('Open the original host lobby first.');
        }
        await room.acceptAnswer(link);
        return;
      }
      if (room.roomId != null || room.joiningOneLink || room.preparing) {
        if (invite['type'] == 'room' && incoming?['key'] == invite['key']) {
          await room.reconnectGuest();
          return;
        }
        throw const FormatException(
          'Leave the current room before joining another.',
        );
      }
      if (!mounted) return;
      setState(() {
        inviteField.text = link;
        incoming = invite;
        parseError = null;
        if (!_hasSavedName) name.text = 'Guest';
      });
      if (invite['type'] == 'room') {
        _prepareRoomJoin(invite['key'] as String, autoJoinWithSavedName: true);
      }
    } on Object catch (error) {
      if (mounted) setState(() => parseError = '$error');
    }
  }

  void _prepareRoomJoin(String key, {bool autoJoinWithSavedName = false}) {
    final saved = P2pTransport.guestSession(key);
    name.text = saved?['name'] ?? 'Guest';
    if (saved != null || autoJoinWithSavedName) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (saved == null) await _restorePreferences();
        if (mounted && (saved != null || _hasSavedName)) await _join();
      });
    }
  }

  void _useInviteLink() {
    try {
      final value = P2pLinks.parse(inviteField.text);
      if (value['type'] != 'offer' && value['type'] != 'room') {
        throw const FormatException('Paste a host invitation, not a response.');
      }
      setState(() {
        incoming = value;
        if (name.text == 'Host') name.text = 'Guest';
        parseError = null;
      });
      if (_hasSavedName && value['type'] == 'room') unawaited(_join());
    } on Object catch (e) {
      setState(() => parseError = '$e');
    }
  }

  void _friendNotice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(GameNotice.snackBar(context, message));
  }

  String? _flushingKey;

  /// Queued friend invitations go out once this hosted lobby is online.
  void _syncFriendInvites() {
    final friends = widget.friends;
    if (friends == null) return;
    final key = room.isHost && !room.started ? room.onlineRoomKey : null;
    if (key == _flushingKey) return;
    _flushingKey = key;
    if (key == null) {
      friends.stopFlushing();
    } else {
      unawaited(friends.flushInvites(key, name.text.trim()));
    }
  }

  (String?, int)? _recentMatch;
  final _recordedPlayers = <String>{};

  void _recordRecentPlayers() {
    final friends = widget.friends;
    if (friends == null || !room.started) return;
    final match = (room.roomId, room.generation);
    if (_recentMatch != match) {
      _recentMatch = match;
      _recordedPlayers.clear();
    }
    final players = [
      for (final player in room.playedWith)
        if (_recordedPlayers.add(player.id)) player,
    ];
    if (players.isEmpty) return;
    unawaited(
      friends.recordRecentPlayers(players).catchError((Object error) {
        _recordedPlayers.removeAll(players.map((player) => player.id));
        debugPrint('Could not save recent players: $error');
      }),
    );
  }

  void _refresh() {
    if (!mounted) return;
    final joined = _joinFeedback.update(
      players: room.players,
      connected: room.connectedPlayers,
      ownSeat: room.seat,
      botSeats: room.botSeats,
      inLobby: room.roomId != null && !room.started,
    );
    if (joined.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !room.started) _joinFeedback.announce(joined);
      });
    }
    _recordRecentPlayers();
    _syncFriendInvites();
    _syncBackgroundService();
    _syncBrowserBack();
    // Once this page has been in a room it stays the active room until it
    // closes: a reconnect clears roomId briefly, and that must not let the
    // app resume a local match or another invitation underneath.
    _wasInRoom = _wasInRoom || room.roomId != null || room.started;
    widget.friends?.roomActive =
        _wasInRoom || room.roomId != null || room.joiningOneLink;
    setState(() {});
  }

  void _exitRoom() {
    if (widget.onExitToHome case final leaveToHome?) {
      leaveToHome();
      return;
    }
    Navigator.of(context).maybePop();
  }

  bool get _showDisconnected =>
      room.paused &&
      room.game != null &&
      room.game!.phase != MatchPhase.finished;

  bool _inlineLeavePrompt = false;

  void _setAutoSkipBots(bool value) {
    room.setAutoSkipBots(value);
    unawaited(
      SharedPreferences.getInstance().then(
        (prefs) => prefs.setBool('onlineAutoSkipBots', value),
      ),
    );
  }

  String get _leaveMessage => switch (true) {
    _ when !room.isHost => 'You can rejoin your seat from the room invitation.',
    _ => switch (true) {
      _ when room.game?.phase == MatchPhase.finished =>
        'Leaving closes the completed match.',
      _ =>
        room.started
            ? 'Leaving pauses the match for everyone. You can resume it from Multiplayer.'
            : 'Leaving closes the lobby for everyone.',
    },
  };

  /// A friend's invitation was accepted from a notice while this room is open.
  Future<bool> _leaveForInvitation() async {
    if (room.roomId == null || room.hostClosed) {
      _exitRoom();
      return true;
    }
    await _requestLeave();
    return _leaveApproved;
  }

  Future<void> _requestLeave() async {
    if (_leavePromptOpen || _leaveApproved) return;
    if (room.roomId == null || room.hostClosed) {
      _exitRoom();
      return;
    }
    if (_showDisconnected) {
      setState(() => _inlineLeavePrompt = true);
      return;
    }
    _leavePromptOpen = true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => CompactAlertDialog(
        title: const Text('Leave multiplayer?'),
        content: Text(_leaveMessage),
        actions: [
          Semantics(
            identifier: 'p2p-stay',
            child: TextButton(
              key: ValueKey('p2p-stay'),
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Stay in room'),
            ),
          ),
          Semantics(
            identifier: 'p2p-confirm-leave',
            child: FilledButton(
              key: ValueKey('p2p-confirm-leave'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Leave room'),
            ),
          ),
        ],
      ),
    );
    _leavePromptOpen = false;
    if (!mounted || leave != true) return;
    _confirmLeave();
  }

  void _confirmLeave() {
    _leaveApproved = true;
    _syncBrowserBack();
    // Forget this lobby's answered invitation before the host hears the
    // goodbye, so an immediate invitation back in is not dropped.
    if (room.lobbyKey case final key?) widget.friends?.forgetRoom(key);
    room.sayGoodbye();
    if (!room.isHost) room.leaveGuestSession();
    if (widget.onExitToHome != null) {
      _exitRoom();
      return;
    }
    setState(() => _leaveApproved = true);
    // PopScope reads canPop from the next frame. Never tear down an active
    // host room because the IME or Android back navigation issued a pop.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _exitRoom();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      room.ensureInvitesConnected();
      room.refreshAfterResume();
      unawaited(room.reconnectGuest());
    }
  }

  @override
  void dispose() {
    if (identical(P2pRoomPage._androidRoom, this)) {
      P2pRoomPage._androidRoom = null;
    }
    _joinFeedback.dispose();
    WidgetsBinding.instance.removeObserver(this);
    room.removeListener(_refresh);
    if (widget.friends case final friends?) {
      if (_flushingKey != null) friends.stopFlushing();
      if (friends.onNotice == _friendNotice) friends.onNotice = null;
      if (friends.leaveRoom == _leaveForInvitation) friends.leaveRoom = null;
    }
    if (_browserBackProtected) P2pTransport.setRoomBackHandler(null);
    if (_serviceStarted) {
      _serviceStarted = false;
      unawaited(_service.invokeMethod<void>('stop').catchError((Object _) {}));
    }
    room.dispose();
    widget.friends?.roomActive = false;
    // A friend may invite this player back into the lobby they just left.
    if (room.lobbyKey case final key?) widget.friends?.forgetRoom(key);
    name.dispose();
    answerField.dispose();
    inviteField.dispose();
    super.dispose();
  }

  Widget _copy(String label, String link) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      TextFormField(
        key: ValueKey(link),
        initialValue: link,
        readOnly: true,
        maxLines: 2,
        minLines: 1,
        style: const TextStyle(fontSize: 11),
        decoration: const InputDecoration(border: OutlineInputBorder()),
      ),
      const SizedBox(height: 8),
      FilledButton.tonalIcon(
        onPressed: () => Clipboard.setData(ClipboardData(text: link)),
        icon: const Icon(Icons.copy),
        label: Text('Copy $label'),
      ),
    ],
  );

  bool _copyingDiagnostics = false;

  Future<void> _copyDiagnostics() async {
    if (_copyingDiagnostics) return;
    setState(() => _copyingDiagnostics = true);
    try {
      final report = await room.diagnosticReport(uiError: parseError);
      await Clipboard.setData(ClipboardData(text: report));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          GameNotice.snackBar(context, 'Connection diagnostics copied'),
        );
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => parseError = 'Could not copy diagnostics: $error');
      }
    } finally {
      if (mounted) setState(() => _copyingDiagnostics = false);
    }
  }

  Widget _copyDiagnosticsButton() => Semantics(
    identifier: 'p2p-copy-diagnostics',
    child: OutlinedButton.icon(
      key: ValueKey('p2p-copy-diagnostics'),
      onPressed: _copyingDiagnostics ? null : _copyDiagnostics,
      icon: const Icon(Icons.content_copy, size: 18),
      label: Text(
        _copyingDiagnostics
            ? 'Collecting diagnostics…'
            : 'Copy connection diagnostics',
      ),
    ),
  );

  void _showManualRecovery() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reconnect a player'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: ListenableBuilder(
              listenable: room,
              builder: (_, _) => StatefulBuilder(
                builder: (dialogContext, updateDialog) => _manualPairing(
                  updateDialog: (update) {
                    if (dialogContext.mounted) updateDialog(update);
                  },
                ),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  bool get _hasStatus => parseError != null || room.message != null;

  Widget _statusBanner() => MaterialBanner(
    content: Semantics(
      identifier: 'p2p-status-banner',
      child: Text(
        parseError ?? room.message ?? 'Reconnecting to your multiplayer room…',
      ),
    ),
    actions: [
      if (room.roomId != null && room.canReconnectGuest)
        TextButton(
          onPressed: room.reconnectGuest,
          child: const Text('Reconnect'),
        ),
      Semantics(
        identifier: 'p2p-error-diagnostics',
        child: TextButton.icon(
          key: ValueKey('p2p-error-diagnostics'),
          onPressed: _copyingDiagnostics ? null : _copyDiagnostics,
          icon: const Icon(Icons.copy),
          label: const Text('Copy diagnostics'),
        ),
      ),
      TextButton(
        onPressed: () => setState(() {
          parseError = null;
          room.message = null;
        }),
        child: const Text('Dismiss'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final game = room.game;
    final active = game?.actingSeat;
    // Responding to an active player's trade is legal outside your turn.
    // The response sheet must not become read-only for online recipients.
    final canPlayTurn =
        room.connected &&
        !room.paused &&
        !room.pending &&
        game != null &&
        (room.seat == active ||
            (room.seat != null && game.canDiscard(room.seat!)));
    // Responding to a trade is a limited permission, not turn ownership.
    final canReplyToTrade =
        room.connected &&
        !room.paused &&
        !room.pending &&
        game != null &&
        room.seat != null &&
        game.offers.any(
          (offer) =>
              offer.proposer == game.active && offer.canRespond(room.seat!),
        );
    return PopScope(
      canPop: _leaveApproved || room.roomId == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_leaveApproved) _requestLeave();
      },
      child: Scaffold(
        backgroundColor: game == null
            ? gameColor(context, const Color(0xff101e25))
            : null,
        appBar: switch (true) {
          _ when game == null && MediaQuery.sizeOf(context).width >= 900 =>
            AppBar(
              backgroundColor: gameColor(context, const Color(0xff101e25)),
              leading: widget.onExitToHome == null
                  ? null
                  : Semantics(
                      identifier: 'p2p-back',
                      child: BackButton(
                        key: const ValueKey('p2p-back'),
                        onPressed: _requestLeave,
                      ),
                    ),
              title: Text(kIsWeb ? 'Multiplayer' : 'P2P multiplayer'),
            ),
          _ => null,
        },
        body: Column(
          children: [
            if (game != null && !room.paused && _hasStatus) _statusBanner(),
            Expanded(
              child: switch (true) {
                _ when game == null =>
                  room.roomId == null
                      ? _setup()
                      : _joinFeedback.overlay(_lobby()),
                _ => Stack(
                  children: [
                    MatchView(
                      key: ValueKey(room.generation),
                      state: game,
                      onPlayAgain: room.isHost && !room.paused
                          ? room.playAgain
                          : null,
                      online: true,
                      onlineView: room.view,
                      onlineTurnSeconds: room.turnSecondsRemaining,
                      readOnlineTurnSeconds: () => room.turnSecondsRemaining,
                      multiplayerPaused: room.paused,
                      viewingSeat: room.seat,
                      computerSeats: room.botSeats,
                      observing: !canPlayTurn,
                      autoSkipBots: room.autoSkipBots,
                      onAutoSkipBotsChanged: room.isHost
                          ? _setAutoSkipBots
                          : null,
                      fastForwardingBots:
                          room.skippingBots && !room.presentingDestruction,
                      onFastForward:
                          room.canFastForwardBots && !room.autoSkipBots
                          ? room.fastForwardBots
                          : null,
                      tradeReplyAllowed: canReplyToTrade,
                      onUndo: room.canUndo ? room.undo : null,
                      onEvent: room.dispatch,
                      onEmote: room.sendEmote,
                      networkEmote: room.emote,
                      networkEmoteSeat: room.emoteSeat,
                      networkEmoteSerial: room.emoteSerial,
                      networkEmoteLog: room.recentEmotes,
                      onLeaveRoom: _requestLeave,
                    ),
                    if (game.phase != MatchPhase.finished &&
                        (_showDisconnected || _inlineLeavePrompt)) ...[
                      const Positioned.fill(
                        child: ModalBarrier(
                          dismissible: false,
                          color: Colors.black54,
                        ),
                      ),
                      Center(
                        child: BlockSemantics(
                          child: switch (true) {
                            _ when _inlineLeavePrompt => CompactAlertDialog(
                              title: const Text('Leave multiplayer?'),
                              content: Text(_leaveMessage),
                              actions: [
                                Semantics(
                                  identifier: 'p2p-stay',
                                  child: TextButton(
                                    key: ValueKey('p2p-stay'),
                                    onPressed: () => setState(
                                      () => _inlineLeavePrompt = false,
                                    ),
                                    child: const Text('Stay in room'),
                                  ),
                                ),
                                Semantics(
                                  identifier: 'p2p-confirm-leave',
                                  child: FilledButton(
                                    key: ValueKey('p2p-confirm-leave'),
                                    onPressed: _confirmLeave,
                                    child: const Text('Leave room'),
                                  ),
                                ),
                              ],
                            ),
                            _ => CompactAlertDialog(
                              title: Semantics(
                                identifier: 'p2p-disconnected',
                                child: const Text(
                                  'Player disconnected',
                                  key: ValueKey('p2p-disconnected'),
                                ),
                              ),
                              content: Text(
                                multiplayerPauseMessage(
                                  connected: room.connected,
                                  players: room.players,
                                  connectedPlayers: room.connectedPlayers,
                                ),
                              ),
                              actions: [
                                Semantics(
                                  identifier: 'p2p-request-leave',
                                  child: TextButton(
                                    key: ValueKey('p2p-request-leave'),
                                    onPressed: _requestLeave,
                                    child: const Text('Leave room'),
                                  ),
                                ),
                                if (room.isHost && room.roomLink != null)
                                  TextButton(
                                    onPressed: () => Clipboard.setData(
                                      ClipboardData(text: room.roomLink!),
                                    ),
                                    child: const Text('Copy room link'),
                                  ),
                                if (room.isHost && room.roomLink == null)
                                  TextButton(
                                    onPressed: room.enableSignalling
                                        ? room.ensureInvitesConnected
                                        : _showManualRecovery,
                                    child: Text(
                                      room.enableSignalling
                                          ? 'Retry room invitation'
                                          : 'Manual reconnection',
                                    ),
                                  ),
                                if (room.isHost &&
                                    room.roomLink == null &&
                                    room.signallingError != null)
                                  TextButton(
                                    onPressed: _showManualRecovery,
                                    child: const Text('Advanced fallback'),
                                  ),
                                if (room.canReconnectGuest)
                                  TextButton(
                                    onPressed: room.reconnectGuest,
                                    child: const Text('Reconnect'),
                                  ),
                                Semantics(
                                  identifier: 'p2p-error-diagnostics',
                                  child: FilledButton.icon(
                                    key: ValueKey('p2p-error-diagnostics'),
                                    onPressed: _copyingDiagnostics
                                        ? null
                                        : _copyDiagnostics,
                                    icon: const Icon(Icons.copy),
                                    label: const Text('Copy diagnostics'),
                                  ),
                                ),
                              ],
                            ),
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              },
            ),
            // Before the match, show status under the page so it cannot push
            // the lobby down.
            if (game == null &&
                (_hasStatus || (room.seat != null && !room.connected)))
              SafeArea(top: false, child: _statusBanner()),
          ],
        ),
      ),
    );
  }
}
