part of 'p2p_room.dart';

extension _P2pRoomBots on P2pRoom {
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
    if (offer == null || skippingBots) {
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
    final detail = P2pRoom._redact('$error') ?? '${error.runtimeType}';
    _recordDiagnostic(
      'bot decision failed (attempt $_botFailures): '
      '${detail.substring(0, min(detail.length, 240))}',
    );
    _botRecoveryTimer?.cancel();
    _botRecoveryTimer = Timer(const Duration(milliseconds: 400), () {
      _botRecoveryTimer = null;
      if (_disposed || paused || !started || !isHost) return;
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
      _notifyRoomChanged();
    });
    _notifyRoomChanged();
  }

  bool _commitBotMove(MatchState expected, MatchState next) {
    final room = _room;
    if (_disposed ||
        !isHost ||
        paused ||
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

  void _pauseForDestruction(MatchState before, MatchState after) {
    final loss = CardDestruction.between(before, after);
    if (loss == null) return;
    _destructionPause.start(
      () {
        if (_disposed) return;
        _notifyRoomChanged();
        _syncAi();
      },
      duration: CardDestruction.durationFor(
        personal: !botSeats.contains(loss.owner),
      ),
    );
  }

  void _syncAi() {
    if (!botsActing || !botSeats.contains(game?.actingSeat)) {
      _fastForwardingBots = false;
      _fastForwardRequester = null;
    }
    final state = _room?.state;
    if (_disposed ||
        !isHost ||
        paused ||
        _destructionPause.active ||
        state == null ||
        state.phase == MatchPhase.finished) {
      _botTradeGraceTimer?.cancel();
      _botTradeGraceOfferId = null;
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
      if (skippingBots) {
        _ai.fastForward();
      } else {
        _ai.stopFastForward();
      }
      _ai.resume();
    } else {
      _ai.pause();
    }
  }
}
