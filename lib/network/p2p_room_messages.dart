part of 'p2p_room.dart';

extension _P2pRoomMessages on P2pRoom {
  void _onEvent(String peer, String type, String raw) {
    if (_disposed || (!isHost && peer != guestPeer)) return;
    if (type != 'message') {
      _recordDiagnostic(
        'transport event $type: ${type == 'ice' || type == 'diagnostic' || type == 'error' ? P2pRoom._redact(raw) : ''}',
      );
    }
    switch (type) {
      case 'open':
        _open.add(peer);
        if (!isHost && peer == guestPeer) {
          _lastHostMessage = DateTime.now();
          _watchHostSilence();
          _send(peer, {
            'op': 'hello',
            'name': _guestName,
            if (_friendId != null) 'friendId': _friendId,
            if (_guestToken != null) 'token': _guestToken,
            if (seat != null) 'reconnect': true,
          });
        }
      case 'close':
        _open.remove(peer);
        if (isHost && _peerSeats.containsKey(peer)) {
          final seat = _peerSeats.remove(peer)!;
          // Retire the peer connection too: ICE can recover after the
          // channel closed, leaving a ghost connection with no channel.
          _rtc.close(peer);
          _invited.remove(peer);
          _answered.remove(peer);
          peerPaths.remove(peer);
          _room!.seats[seat].connected = false;
          _broadcast();
          _schedule();
        } else if (isHost) {
          _invited.remove(peer);
          _answered.remove(peer);
          peerPaths.remove(peer);
        } else if (!isHost && peer == guestPeer) {
          final wasConnected = connected;
          connected = false;
          _guestAwaitingSnapshot = true;
          _pendingMoveId = null;
          _guestSyncTimeout?.cancel();
          _guestTurnClock.stop();
          pending = false;
          if (wasConnected && !_guestLeaving) {
            message = null;
            // Run after the transport finishes delivering this close event.
            scheduleMicrotask(reconnectGuest);
            _retryGuest();
          } else if (_guestToken != null &&
              message != 'Invalid seat credential.' &&
              message != 'Room has no available player seats.') {
            message ??= 'Could not reconnect to your room.';
            _retryGuest();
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
          if (!isHost && peer == guestPeer) _lastHostMessage = DateTime.now();
          if (isHost) {
            _hostMessage(peer, msg);
          } else if (peer == guestPeer) {
            _guestMessage(msg);
          }
        } on Object catch (e) {
          message = 'Peer message rejected: $e';
        }
    }
    _notifyRoomChanged();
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
        // Tell a still-live old document to stop attempting reconnection.
        // Only possession of the original seat token permits replacement.
        for (final old in _peerSeats.keys.where(
          (p) => _peerSeats[p] == number,
        )) {
          try {
            _send(old, {'op': 'replaced'});
          } on Object {
            // The host may not have received the old channel's close yet.
          }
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
        if (_signallingKey != null) 'roomKey': _signallingKey,
      });
      _broadcast();
      _schedule();
      return;
    }
    final seat = _peerSeats[peer];
    if (seat == null) return;
    switch (msg['op']) {
      case 'leave':
        // The guest left on purpose: free the seat now rather than waiting
        // for the transport to notice the closed channel.
        _onEvent(peer, 'close', '');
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
        if (room.waitingForPlayers) {
          _send(peer, {
            'op': 'ack',
            'id': msg['id'],
            'ok': false,
            'error': 'Match paused while players reconnect.',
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
        if (room.version != before) _saveCheckpoint();
        _send(peer, reply);
        if (room.version != before) {
          _broadcast();
          _schedule();
        } else {
          _stateFor(peer, seat);
        }
      case 'undo':
        if (msg['id'] is! String || msg['base'] is! int) return;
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
        if (room.waitingForPlayers) {
          _send(peer, {
            'op': 'ack',
            'id': msg['id'],
            'ok': false,
            'error': 'Match paused while players reconnect.',
          });
          _stateFor(peer, seat);
          return;
        }
        final reply = room.undo(seat, msg['id'] as String, msg['base'] as int);
        _send(peer, reply);
        if (reply['ok'] == true) {
          // The rewound snapshot must reach every peer, including through
          // the version-regression guard in _guestMessage.
          _undoBroadcast = true;
          _broadcast();
          _undoBroadcast = false;
          _schedule();
        } else {
          _stateFor(peer, seat);
        }
      case 'chat':
        // Ignore obsolete text-chat packets from older clients.
        break;
      case 'fastForwardBots':
        _fastForwardFor(seat);
      case 'emote':
        if (msg['emoji'] is String) {
          // Identify the sender from the authenticated peer, never the payload.
          _publishEmote(seat, msg['emoji'] as String);
        }
      case 'sync':
        _sendLobby(peer);
        _stateFor(peer, seat);
      default:
        message = 'Unknown peer operation.';
    }
  }

  void _guestMessage(Map<String, dynamic> msg) {
    switch (msg['op']) {
      case 'closed':
        hostClosed = true;
        _guestLeaving = true;
        _guestRetry?.cancel();
        _guestSyncTimeout?.cancel();
        P2pTransport.clearGuestSession(_guestRoomKey);
        message = 'The host closed this lobby.';
        final signalling = _signalling;
        _signalling = null;
        unawaited(signalling?.dispose());
      case 'replaced':
        _guestLeaving = true;
        _guestRetry?.cancel();
        message = 'Your seat was reconnected in another tab.';
      case 'emote':
        final from = msg['seat'];
        final emoji = msg['emoji'];
        if (from is int && emoji is String) _publishEmote(from, emoji);
      case 'chat':
        // Older hosts may still broadcast text-chat packets.
        break;
      case 'welcome':
        if (msg['room'] != roomId || msg['seat'] is! int) return;
        seat = msg['seat'] as int;
        _guestAwaitingSnapshot = true;
        _guestFirstSnapshot = true;
        _pendingMoveId = null;
        _pendingUndoId = null;
        pending = false;
        _guestTurnClock.stop();
        connected = true;
        _armGuestSyncTimeout();
        _guestRetry?.cancel();
        _guestRetry = null;
        _guestRetryFailures = 0;
        message = null;
        final recoveryKey = msg['roomKey'];
        if (_guestRoomKey == null &&
            recoveryKey is String &&
            RegExp(r'^[a-f0-9]{32}$').hasMatch(recoveryKey)) {
          _guestRoomKey = recoveryKey;
        }
        if (msg['token'] case final String token) {
          _guestToken = token;
          unawaited(_saveGuestSeat(roomId!, token));
          if (_guestRoomKey case final String key) {
            unawaited(_saveGuestSeat(key, token));
          }
        }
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
        final wasStarted = started;
        final wasMissingPlayers = connectedPlayers.contains(false);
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
        // Only a reconnect/start transition needs the snapshot gate.
        // Ordinary broadcasts must not flash a disconnected overlay.
        _guestAwaitingSnapshot =
            started &&
            (_guestAwaitingSnapshot ||
                !wasStarted ||
                (wasMissingPlayers && !connectedPlayers.contains(false)));
        if (!started) {
          _guestSyncTimeout?.cancel();
        } else if (_guestAwaitingSnapshot) {
          _guestTurnClock.stop();
          _armGuestSyncTimeout();
        } else if (paused) {
          _guestTurnClock.stop();
        }
        botSeats
          ..clear()
          ..addAll((msg['bots'] as List? ?? const []).cast<int>());
        botCount = botSeats.length;
        _guestBotDifficulty = BotDifficulty.parse(msg['botDifficulty']);
      case 'state':
        final nextVersion = msg['version'] as int;
        final nextGeneration = (msg['generation'] as int?) ?? 0;
        // An undo deliberately rewinds the version; only the host's flagged
        // snapshot may regress it.
        if (msg['undo'] != true &&
            !_guestFirstSnapshot &&
            (nextGeneration < generation ||
                (nextGeneration == generation && nextVersion < version))) {
          return;
        }
        final nextView = Map<String, dynamic>.from(msg['view'] as Map);
        final nextGame = RoomProtocol.readView(nextView, previous: game);
        version = nextVersion;
        generation = nextGeneration;
        view = nextView;
        game = nextGame;
        hostCanUndo = (msg['canUndo'] as bool?) ?? false;
        _hostSkippingBots = msg['skippingBots'] == true;
        autoSkipBots = msg['autoSkipBots'] == true;
        _guestAwaitingSnapshot = false;
        _guestFirstSnapshot = false;
        _guestTurnRemainingMs = msg['turnRemainingMs'] as int?;
        _guestTurnClock
          ..stop()
          ..reset();
        if (!paused) _guestTurnClock.start();
        if (_pendingMoveId == null) {
          pending = false;
          _guestSyncTimeout?.cancel();
        }
      case 'ack':
        if (msg['id'] == _pendingUndoId) {
          _pendingUndoId = null;
          if (msg['ok'] != true) {
            pending = false;
            _guestSyncTimeout?.cancel();
            message = msg['error'] as String? ?? 'Undo rejected.';
          } else {
            // The host broadcasts the rewound snapshot after the ack.
            _armGuestSyncTimeout();
          }
          return;
        }
        if (_pendingMoveId == null || msg['id'] != _pendingMoveId) return;
        _pendingMoveId = null;
        if (msg['ok'] != true) {
          pending = false;
          _guestSyncTimeout?.cancel();
          message = msg['error'] as String? ?? 'Move rejected.';
        } else {
          // The host sends an authoritative snapshot after every ack.
          _armGuestSyncTimeout();
        }
      case 'error':
        message = msg['message'] as String? ?? 'Peer error.';
        if (!connected &&
            (message == 'Invalid seat credential.' ||
                message == 'Room has no available player seats.' ||
                message == P2pRoom._seatStillConnected)) {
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
        'turnRemainingMs': _hostTurnRemainingMs,
        'canUndo': _room!.canUndoFor(seat),
        'skippingBots': _broadcastSkipping || skippingBots,
        'autoSkipBots': autoSkipBots,
        if (_undoBroadcast) 'undo': true,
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
    game = view == null ? null : RoomProtocol.readView(view!, previous: game);
  }

  void _sendLobby(String peer) {
    _send(peer, {
      ..._room!.lobby(),
      'bots': botSeats.toList()..sort(),
      'friendIds': {for (final e in friendIds.entries) '${e.key}': e.value},
    });
  }

  void _broadcast() {
    // The move that hands the turn back to a human ends the skip. Mark that
    // snapshot as skipped too: a guest can receive a whole skipped bot turn
    // between two frames and would otherwise animate its roll.
    final skipping = skippingBots;
    final before = _lastEmoteState;
    final after = _room!.state;
    _lastEmoteState = after;
    if (before != null && after != null && generation == _room!.generation) {
      _pauseForDestruction(before, after);
    }
    if (before != null &&
        after != null &&
        before.seed == after.seed &&
        generation == _room!.generation &&
        !_fastForwardingBots) {
      _scheduleBotEmote(BotEmotes.action(before, after, botSeats));
    }
    _saveCheckpoint();
    _refreshHost();
    _schedule();
    _broadcastSkipping = skipping;
    for (final peer in _peerSeats.keys) {
      _sendLobby(peer);
      _stateFor(peer, _peerSeats[peer]!);
    }
    _broadcastSkipping = false;
    _notifyRoomChanged();
  }
}
