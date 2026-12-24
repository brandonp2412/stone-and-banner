import 'dart:async';

import 'match.dart';

/// Presentation metadata, not part of the rules, saves or wire protocol.
class CardDestruction {
  const CardDestruction({
    required this.seed,
    required this.eventCount,
    required this.target,
    required this.owner,
    this.site,
    this.annexed = false,
    this.attacker,
  });

  final int seed, eventCount, target, owner;
  final Site? site;
  final bool annexed;

  /// Null when a late snapshot spans several turns and hides who did it.
  final int? attacker;

  static const duration = Duration(milliseconds: 1700);

  /// Losing your own piece gets a longer presentation than watching a rival's.
  static const personalDuration = Duration(milliseconds: 3400);

  static Duration durationFor({required bool personal}) =>
      personal ? personalDuration : duration;

  /// Whether the lost piece is still missing, or still in the captor's hands.
  bool standsIn(MatchState state) => switch (site) {
    null => !state.roads.containsKey(target),
    _ when annexed =>
      state.sites[target] != null && state.sites[target]!.owner != owner,
    _ => !state.sites.containsKey(target),
  };

  static CardDestruction? between(MatchState before, MatchState after) {
    if (before.seed != after.seed ||
        after.events.length <= before.events.length) {
      return null;
    }
    final events = after.events.skip(before.events.length);
    if (!events.any(
      (event) =>
          event is PlayStrategyCard ||
          event is RespondTactical ||
          event is TimeoutTactical,
    )) {
      return null;
    }
    // Only the active player can play a card, so within one turn they did it.
    final attacker = before.turnSerial == after.turnSerial
        ? before.active
        : null;
    for (final road in before.roads.entries) {
      if (!after.roads.containsKey(road.key)) {
        return CardDestruction(
          seed: after.seed,
          eventCount: after.events.length,
          target: road.key,
          owner: road.value,
          attacker: attacker,
        );
      }
    }
    for (final entry in before.sites.entries) {
      final site = entry.value;
      final next = after.sites[entry.key];
      if (next == null || next.owner != site.owner) {
        return CardDestruction(
          seed: after.seed,
          eventCount: after.events.length,
          target: entry.key,
          owner: site.owner,
          site: site,
          annexed: next != null,
          attacker: next?.owner ?? attacker,
        );
      }
    }
    return null;
  }
}

/// A bounded presentation barrier. It never changes the requested skip mode.
class DestructionPause {
  Timer? _timer;
  bool get active => _timer?.isActive ?? false;

  void start(
    void Function() resume, {
    Duration duration = CardDestruction.duration,
  }) {
    cancel();
    // Allow a frame for the board to publish before the animation starts.
    _timer = Timer(duration + const Duration(milliseconds: 150), () {
      _timer = null;
      resume();
    });
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }
}
