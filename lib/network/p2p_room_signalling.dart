part of 'p2p_room.dart';

extension _P2pRoomSignalling on P2pRoom {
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
    _notifyRoomChanged();
    _signallingKey ??= _randomId(16);
    final key = _signallingKey!;
    _saveCheckpoint();
    var lostDuringConnect = false;
    try {
      final client = await P2pSignalling.connect(
        key,
        host: true,
        hostSession: _hostSession,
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
              _signalledOffers.remove(peer);
              _answered.remove(peer);
              _notifyRoomChanged();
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
          _notifyRoomChanged();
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
      roomLink ??= P2pLinks.roomLink(kIsWeb ? Uri.base : P2pLinks.website, key);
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
      if (!_disposed) _notifyRoomChanged();
    }
  }

  Future<void> _offerSignalledPeer(String peer) async {
    final room = _room;
    final signalling = _signalling;
    if (_disposed || room == null || signalling == null) return;
    if (_invited.contains(peer)) {
      // The guest is asking again after a host reconnect, so the first offer
      // may be lost. One still being generated uses the new socket when done.
      final sdp = _signalledOffers[peer];
      if (sdp != null) {
        signalling.send({
          'op': 'offer',
          'peer': peer,
          'room': room.id,
          'sdp': sdp,
        });
      }
      return;
    }
    // Full/started rooms still negotiate a bounded number of channels so
    // a returning guest can authenticate with their original seat token.
    if (pendingInvites >= 5) {
      signalling.send({'op': 'reject', 'peer': peer});
      return;
    }
    _invited.add(peer); // Reserve before asynchronously gathering candidates.
    _notifyRoomChanged();
    try {
      final sdp = await _rtc.offer(peer);
      if (_disposed || !_invited.contains(peer)) {
        _rtc.close(peer);
        return;
      }
      _signalledOffers[peer] = sdp;
      _recordDiagnostic('host signalled offer generated');
      _signalling?.send({
        'op': 'offer',
        'peer': peer,
        'room': room.id,
        'sdp': sdp,
      });
    } on Object catch (error) {
      _rtc.close(peer);
      _invited.remove(peer);
      _signalledOffers.remove(peer);
      _signalling?.send({'op': 'reject', 'peer': peer});
      _recordDiagnostic('signalled offer failed: ${error.runtimeType}');
      if (!_disposed) _notifyRoomChanged();
    }
  }

  Future<void> _applySignalledAnswer(String peer, String sdp) async {
    if (!isHost || roomId == null || !_invited.contains(peer)) return;
    try {
      await acceptAnswer(
        P2pLinks.link(P2pLinks.website, {
          'type': 'answer',
          'room': roomId,
          'peer': peer,
          'sdp': sdp,
        }),
      );
    } on Object catch (error) {
      _recordDiagnostic('signalled answer rejected: ${error.runtimeType}');
      if (!_disposed) {
        message = 'Could not connect invited guest: $error';
        _notifyRoomChanged();
      }
    }
  }

  /// One shared link for all guests. Offer and answer never leave their apps.
}
