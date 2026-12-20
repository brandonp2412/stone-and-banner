import 'match.dart';

/// Undo deterministic public actions without rewinding dice, cards or trades
/// involving another player. A different state invalidates the checkpoint.
class TurnUndo {
  MatchState? _before, _after;

  bool canUndo(MatchState state) => identical(state, _after) && _before != null;

  void record(MatchState before, MatchState after, MatchEvent event) {
    _before = _after = null;
    if (before.phase != MatchPhase.actions ||
        after.phase != MatchPhase.actions ||
        before.active != after.active ||
        before.turnSerial != after.turnSerial ||
        before.tactical != null ||
        after.tactical != null ||
        before.offers.isNotEmpty ||
        after.offers.isNotEmpty ||
        before.pendingDiscards.isNotEmpty ||
        after.pendingDiscards.isNotEmpty ||
        after.events.length != before.events.length + 1) {
      return;
    }
    if (event is PlaceRoad ||
        event is PlaceVillage ||
        event is UpgradeSite ||
        event is FortifyTown ||
        event is RecruitGuard ||
        event is ActivateGuard ||
        event is PromoteGuard ||
        event is MoveGuard ||
        event is DevelopTown ||
        event is BankExchange) {
      _before = before;
      _after = after;
    }
  }

  /// Drop any checkpoint, e.g. when a rematch starts a fresh match.
  void reset() {
    _before = _after = null;
  }

  MatchState? take(MatchState current) {
    if (!canUndo(current)) return null;
    final previous = _before;
    _before = _after = null;
    return previous;
  }
}
