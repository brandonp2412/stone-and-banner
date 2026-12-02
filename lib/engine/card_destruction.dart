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
  });

  final int seed, eventCount, target, owner;
  final Site? site;
  final bool annexed;

  static const duration = Duration(milliseconds: 1700);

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
    for (final road in before.roads.entries) {
      if (!after.roads.containsKey(road.key)) {
        return CardDestruction(
          seed: after.seed,
          eventCount: after.events.length,
          target: road.key,
          owner: road.value,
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

  void start(void Function() resume) {
    cancel();
    // Allow a frame for the board to publish before the animation starts.
    _timer = Timer(
      CardDestruction.duration + const Duration(milliseconds: 150),
      () {
        _timer = null;
        resume();
      },
    );
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }
}
