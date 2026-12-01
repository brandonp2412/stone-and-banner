import 'dart:math';

import 'emotes.dart';
import 'bot_personality.dart';
export 'bot_personality.dart' show BotTemperament;
import 'match.dart';
import 'trade_sentiment.dart';

typedef BotEmote = ({int seat, String emoji, Duration delay});

/// Cosmetic only: independent of gameplay RNG and AI decisions.
abstract final class BotEmotes {
  static BotTemperament personality(int seed, int seat) =>
      BotTemperament.seeded(seed, seat);

  static Random _random(int seed, int seat, int sequence, int salt) =>
      Random(seed ^ ((seat + 1) * 7919) ^ (sequence * 104729) ^ salt);

  static BotEmote _pick(
    int seed,
    int seat,
    int sequence,
    int salt,
    List<String> choices, {
    bool reply = false,
  }) {
    final rng = _random(seed, seat, sequence, salt);
    final emoji = choices[rng.nextInt(choices.length)];
    assert(gameEmotes.contains(emoji));
    final temperament = personality(seed, seat);
    final delay = reply
        ? 900 + temperament.index * 250 + rng.nextInt(2200)
        : 450 + rng.nextInt(1100);
    return (seat: seat, emoji: emoji, delay: Duration(milliseconds: delay));
  }

  static BotEmote? reply(
    int seed,
    Set<int> bots,
    int sender,
    String emoji,
    int serial,
  ) {
    final candidates = <BotEmote>[];
    for (final seat in bots.toList()..sort()) {
      if (seat == sender) continue;
      final temperament = personality(seed, seat);
      final rng = _random(seed, seat, serial, 37);
      final chance = switch (temperament) {
        BotTemperament.friendly => .65,
        BotTemperament.playful => .50,
        BotTemperament.reserved => .15,
        BotTemperament.competitive => .30,
      };
      if (rng.nextDouble() >= chance) continue;
      final choices = switch (temperament) {
        BotTemperament.friendly => ['👋', '🤝', '👏', '😂'],
        BotTemperament.playful => ['😂', '😏', '😎', '🙄'],
        BotTemperament.reserved => ['🤔', '👋', '🤝'],
        BotTemperament.competitive => ['😏', '😎', '🙄', '😤'],
      };
      if (gameEmotes.contains(emoji) && emoji != '😤') choices.add(emoji);
      candidates.add(_pick(seed, seat, serial, 41, choices, reply: true));
    }
    candidates.sort((a, b) => a.delay.compareTo(b.delay));
    return candidates.firstOrNull;
  }

  static BotEmote? action(MatchState before, MatchState after, Set<int> bots) {
    if (after.events.length <= before.events.length || bots.isEmpty) {
      return null;
    }
    final event = after.events.last;
    final actor = switch (event) {
      RespondTrade() => event.player,
      RespondTactical() => event.player,
      DiscardResources() => event.player,
      ProposeTrade() => event.counterActor ?? before.active,
      _ => before.active,
    };
    final victims = <int>{};
    final vertices = switch (event) {
      PlaceVillage() => [event.vertex],
      RecruitGuard() => [event.vertex],
      MoveGuard() => [event.to],
      PlaceRoad() => [
        before.topology.edges[event.edge].a,
        before.topology.edges[event.edge].b,
      ],
      _ => <int>[],
    };
    for (final vertex in vertices) {
      if (before.sites.containsKey(vertex)) continue;
      for (final edge in before.topology.vertices[vertex].edges) {
        final owner = before.roads[edge];
        if (owner != null && owner != actor) victims.add(owner);
      }
      final guard = before.guards[vertex];
      if (guard != null && guard.owner != actor) victims.add(guard.owner);
    }
    if (event is MoveBandit && event.victim != null) victims.add(event.victim!);
    if (event is PlayStrategyCard) {
      if (event.target != null) victims.add(event.target!);
      if (event.vertex != null) {
        final owner =
            before.guards[event.vertex]?.owner ??
            before.sites[event.vertex]?.owner;
        if (owner != null && owner != actor) victims.add(owner);
      }
    }
    if (event is RespondTactical &&
        (event.choice == TacticalChoice.intercept ||
            event.choice == TacticalChoice.counter) &&
        before.tactical != null &&
        after.tactical == null) {
      victims.add(before.tactical!.actor);
    }
    if (event is RespondTrade &&
        !event.accept &&
        TradeSentiment.angryAtDecline(after, after.events.length - 1)) {
      final offer = before.offers
          .where(
            (o) =>
                o.canRespond(event.player) &&
                (event.offerId == null || event.offerId == o.id),
          )
          .firstOrNull;
      if (offer != null) victims.add(offer.proposer);
    }
    victims.remove(actor);
    final seed = after.board.seed;
    final sequence = after.events.length;
    if (!bots.contains(actor)) {
      final offended = victims.where(bots.contains).toList()..sort();
      if (offended.isNotEmpty) {
        final seat =
            offended[_random(
              seed,
              actor,
              sequence,
              53,
            ).nextInt(offended.length)];
        final choices = switch (personality(seed, seat)) {
          BotTemperament.friendly => ['🤔', '🙄', '🤝'],
          BotTemperament.playful => ['😂', '🙄', '😏'],
          BotTemperament.reserved => ['🤔', '🙄'],
          BotTemperament.competitive => ['😤', '😤', '🙄'],
        };
        return _pick(seed, seat, sequence, 59, choices);
      }
      return null;
    }
    // Occasional banter, more likely after targeting a human. Never bot-to-bot
    // reply chains; skipped bot turns do not need to flood the board.
    final humanTarget = victims.any((seat) => !bots.contains(seat));
    if (event is! MoveGuard &&
        event is! PlaceRoad &&
        event is! PlaceVillage &&
        event is! PlayStrategyCard &&
        event is! MoveBandit &&
        event is! EndTurn) {
      return null;
    }
    final temperament = personality(seed, actor);
    final chance =
        (humanTarget ? .18 : .025) *
        (temperament == BotTemperament.reserved ? .5 : 1.0);
    if (_random(seed, actor, sequence, 61).nextDouble() >= chance) return null;
    final choices = switch (temperament) {
      BotTemperament.friendly => ['👋', '👏', '🤝'],
      BotTemperament.playful => ['😂', '😏', '😎'],
      BotTemperament.reserved => ['🤔', '👋'],
      BotTemperament.competitive => ['😏', '😎', '🙄'],
    };
    return _pick(seed, actor, sequence, 67, choices);
  }
}
