import 'dart:math' as math;

import 'advanced.dart';
import 'ai.dart';
import 'board.dart';
import 'bot_personality.dart';
import 'cards.dart';
import 'game.dart';
import 'match.dart';

/// Seat-scoped, deterministic choices for cards, public offers and tactical
/// windows. This policy accepts only [AiTurnView], never the canonical match,
/// rival inventories, hidden draw piles or future random outcomes.
abstract final class AiCardStrategy {
  static Map<Resource, int> _goal(AiTurnView view) {
    final sites = view.strategy.ownSites.values;
    if (sites.contains(Structure.village)) return MatchEngine.townCost;
    if (sites.contains(Structure.town)) return MatchEngine.capitalCost;
    return MatchEngine.villageCost;
  }

  static double _utility(Map<Resource, int> stores, Map<Resource, int> goal) {
    var total = 0.0;
    for (final good in Resource.values) {
      final count = stores[good] ?? 0;
      final needed = goal[good] ?? 0;
      final useful = count < needed ? count : needed;
      total += useful * 8 + (count - useful) * 0.45;
    }
    return total;
  }

  static double _tradeGain(
    AiTurnView view,
    Resource give,
    int giveCount,
    Resource receive,
    int receiveCount, {
    Map<Resource, int>? goal,
  }) {
    final before = Map<Resource, int>.of(view.ownGoods);
    if ((before[give] ?? 0) < giveCount) return -1000;
    final after = Map<Resource, int>.of(before)
      ..[give] = before[give]! - giveCount
      ..[receive] = (before[receive] ?? 0) + receiveCount;
    final plan = goal ?? _goal(view);
    return _utility(after, plan) - _utility(before, plan);
  }

  /// Builds a seat will want after its current goal. A good a seat holds
  /// beyond its goal is still worth something when it feeds one of these.
  static Map<Resource, int> _wishlist(AiTurnView view) {
    final wish = <Resource, int>{};
    void add(Map<Resource, int> cost) {
      for (final e in cost.entries) {
        wish[e.key] = math.max(wish[e.key] ?? 0, e.value);
      }
    }

    final sites = view.strategy.ownSites.values;
    add(MatchEngine.villageCost);
    add(MatchEngine.roadCost);
    if (sites.contains(Structure.village)) add(MatchEngine.townCost);
    if (sites.any((site) => site != Structure.village)) {
      add(MatchEngine.capitalCost);
      for (final track in StrategyDeck.values) {
        final level = view.strategy.levels[track] ?? 0;
        if (level < 5) add(track.costFor(level + 1));
      }
    }
    add(MatchEngine.recruitCost);
    return wish;
  }

  /// What a hand is worth to this seat. Goods for the current goal count
  /// most, goods for later builds less, and spares keep some value because
  /// the bank still converts them. A hand past the discard limit loses value.
  /// Only this seat's own hand and public signals are read.
  static double _worth(
    AiTurnView view,
    Map<Resource, int> hand,
    Map<Resource, int> goal,
    Map<Resource, int> wish,
  ) {
    // A good that completes an almost-ready build is worth more than one
    // towards a build that is still several goods away.
    final deficit = goal.entries.fold<int>(
      0,
      (n, e) => n + math.max(0, e.value - (view.ownGoods[e.key] ?? 0)),
    );
    final primary = switch (deficit) {
      <= 1 => 8.0,
      2 => 6.5,
      _ => 6.0,
    };
    final rate = math.max(2, view.strategy.tradeRate);
    final spare = 8.0 / rate * .75;
    final produced = view.publicProduction[view.seat];
    var total = 0.0;
    var cards = 0;
    for (final good in Resource.values) {
      final count = hand[good] ?? 0;
      cards += count;
      final scarce = produced[good] == true ? 0.0 : 0.6;
      final needed = goal[good] ?? 0;
      final later = math.max(0, (wish[good] ?? 0) - needed);
      final forGoal = math.min(count, needed);
      final forLater = math.min(count - forGoal, later);
      total += forGoal * primary + forLater * (3.0 + scarce);
      var unit = spare + scarce * .5;
      for (var left = count - forGoal - forLater; left > 0; left--) {
        total += unit;
        unit *= .8;
      }
    }
    final over = cards - view.handCapacity;
    return over > 0 ? total - over * .6 : total;
  }

  static double _bundleGain(
    AiTurnView view,
    Map<Resource, int> gives,
    Map<Resource, int> wants, {
    Map<Resource, int>? goal,
  }) {
    if (!canPayTrade(view.ownGoods, gives)) return -1000;
    final after = Map<Resource, int>.of(view.ownGoods);
    for (final e in gives.entries) {
      after[e.key] = (after[e.key] ?? 0) - e.value;
    }
    for (final e in wants.entries) {
      after[e.key] = (after[e.key] ?? 0) + e.value;
    }
    final plan = goal ?? _goal(view);
    final wish = _wishlist(view);
    return _worth(view, after, plan, wish) -
        _worth(view, view.ownGoods, plan, wish);
  }

  /// Whether [proposer] is close enough to winning that a trade with them
  /// is a risk. Only public scores are read.
  static bool _nearWin(AiTurnView view, int proposer) =>
      view.publicScores[proposer] >= view.renownTarget - 2 &&
      view.publicScores[proposer] > view.publicScores[view.seat];

  static MatchEvent? tactical(AiTurnView view) {
    final responses = view.legalActions.whereType<RespondTactical>().toList();
    if (responses.isEmpty) return null;
    final pass = responses.firstWhere((e) => e.choice == TacticalChoice.pass);
    final counters = responses.where((e) => e.choice == TacticalChoice.counter);
    if (counters.isNotEmpty) return counters.first;
    final intercept = responses.where(
      (e) => e.choice == TacticalChoice.intercept,
    );
    if (intercept.isNotEmpty &&
        view.ownGoods.values.fold<int>(0, (a, b) => a + b) > 0) {
      return intercept.first;
    }
    final gap =
        view.strategy.invasionThreat -
        view.strategy.sharedDefence -
        view.strategy.invasionAid;
    final availableAid = responses
        .where((e) => e.choice == TacticalChoice.aid)
        .toList();
    // Count our own strongest *legal* pledge and only an upper bound for
    // later responders. Their hidden inventory is never inspected.
    final ownMax = availableAid.any((e) => e.good == Resource.ore) ? 2 : 1;
    if (gap <= 0 ||
        availableAid.isEmpty ||
        gap > ownMax + view.strategy.aidRespondersRemaining * 2) {
      return pass;
    }
    if (gap == 1) {
      for (final aid in availableAid) {
        if (aid.good == Resource.wheat) return aid;
      }
    }
    for (final aid in availableAid) {
      if (aid.good == Resource.ore) return aid;
    }
    return availableAid.first;
  }

  /// Responds to visible outstanding offers before any optional turn spending.
  /// Counters only original offers, never a counter to a counter.
  static MatchEvent? incomingOffer(
    AiTurnView view, {
    Map<Resource, int>? goal,
    bool cautious = false,
    BotTemperament? personality,
  }) {
    if (view.phase != MatchPhase.actions) return null;
    final offers =
        view.publicOffers.where((o) => o.canRespond(view.seat)).toList()
          ..sort((a, b) => a.id.compareTo(b.id));
    if (offers.isEmpty) return null;
    // Check every visible offer instead of automatically declining the oldest
    // one while a newer, mutually useful offer waits behind it.
    final profitable = <(RespondTrade, double)>[];
    for (final offer in offers) {
      final acceptance = view.legalActions.whereType<RespondTrade>().where(
        (e) => e.offerId == offer.id && e.accept,
      );
      if (acceptance.isEmpty) continue;
      // Do not hand a nearly-winning leader the goods they need.
      if (cautious && _nearWin(view, offer.proposer)) continue;
      final gain = _bundleGain(view, offer.wants, offer.gives, goal: goal);
      final surplus =
          offer.gives.values.fold<int>(0, (a, b) => a + b) -
          offer.wants.values.fold<int>(0, (a, b) => a + b);
      // A clear leader must offer a little more than anyone else.
      final lead =
          view.publicScores[offer.proposer] - view.publicScores[view.seat];
      // An even swap has to be worth the bother; a generous one need not.
      final minimum =
          (personality?.tradeMinimum ?? .5) +
          (surplus <= 0 ? .5 : 0) +
          (lead >= 3 ? lead * .4 : 0);
      // Two or more extra goods make up for a small dent in the plan: the
      // spares still trade at the bank and feed later builds.
      if (gain > minimum ||
          (surplus >= 2 && gain >= 2 * (1 - surplus) && lead < 3)) {
        profitable.add((acceptance.first, gain + surplus * 0.25));
      }
    }
    if (profitable.isNotEmpty) {
      profitable.sort((a, b) {
        final diff = b.$2.compareTo(a.$2);
        return diff != 0 ? diff : a.$1.offerId!.compareTo(b.$1.offerId!);
      });
      return profitable.first.$1;
    }
    final offer = offers.first;
    if (!offer.isCounter && (!cautious || !_nearWin(view, offer.proposer))) {
      final counters = view.legalActions
          .whereType<ProposeTrade>()
          .where((e) => e.counterOf == offer.id)
          .toList();
      counters.sort((a, b) {
        final quality = _bundleGain(
          view,
          b.gives,
          b.wants,
          goal: goal,
        ).compareTo(_bundleGain(view, a.gives, a.wants, goal: goal));
        return quality != 0 ? quality : a.give.index.compareTo(b.give.index);
      });
      if (counters.isNotEmpty &&
          _bundleGain(
                view,
                counters.first.gives,
                counters.first.wants,
                goal: goal,
              ) >
              0.5) {
        return counters.first;
      }
    }
    for (final action in view.legalActions.whereType<RespondTrade>()) {
      if (action.offerId == offer.id && !action.accept) return action;
    }
    return null;
  }

  static double _cardValue(
    AiTurnView view,
    PlayStrategyCard play,
    Map<Resource, int>? plan,
  ) {
    final definition = view.ownCards[play.handIndex].definition;
    final goal = plan ?? _goal(view);
    final bank = view.strategy.bankStock;
    double receipt(Resource good, int count) {
      if ((bank[good] ?? 0) < count) return -100;
      final have = view.ownGoods[good] ?? 0;
      final needed = goal[good] ?? 0;
      final useful = (needed - have).clamp(0, count);
      return useful * 8.0 + (count - useful) * 0.7;
    }

    final danger =
        view.strategy.pressure >= 2 &&
        view.strategy.sharedDefence < view.strategy.invasionThreat;
    switch (definition.power) {
      case CardPower.sabotageRoad:
      case CardPower.razeVillage:
      case CardPower.siege:
      case CardPower.annex:
        final rival = view.publicScores[play.target!];
        final lead = rival - view.publicScores[view.seat];
        return (switch (definition.power) {
              CardPower.sabotageRoad => 4.0,
              CardPower.razeVillage => 12.0,
              CardPower.siege => 19.0,
              CardPower.annex => 24.0,
              _ => 0.0,
            }) +
            rival * 0.7 +
            lead.clamp(-5, 5);
      case CardPower.fixedGoods:
        return definition.goods.entries.fold<double>(
          0,
          (value, e) => value + receipt(e.key, e.value),
        );
      case CardPower.chooseBasic:
      case CardPower.chooseCommodity:
        return receipt(play.receive!, definition.amount);
      case CardPower.freeRoad:
        return view.strategy.ownSites.isEmpty ? 4 : 7;
      case CardPower.freeFort:
        return danger ? 15 : 3;
      case CardPower.swap:
      case CardPower.portSwap:
      case CardPower.leverageSwap:
        return _tradeGain(
          view,
          play.give!,
          definition.power == CardPower.leverageSwap ? 2 : 1,
          play.receive!,
          definition.power == CardPower.portSwap ? 2 : 1,
          goal: goal,
        );
      case CardPower.activate:
        return danger ? 14 : 4;
      case CardPower.promote:
        return danger ? 12 : 3;
      case CardPower.exhaust:
        final guard = view.strategy.publicGuards[play.vertex];
        return switch (true) {
          _ when guard != null && guard.owner != view.seat =>
            guard.rank.strength * (danger ? 2.0 : 1.0) +
                view.publicScores[guard.owner] * 0.8,
          _ => -100,
        };
      case CardPower.moveBandit:
        return 1; // Cannot infer a hidden victim's inventory.
      case CardPower.massRaid:
        return 18; // One stolen resource from each rival.
      case CardPower.massExhaust:
        return danger ? 14 : 10;
      case CardPower.seizeGood:
        return -100; // Never peek into an opponent's hand to find a target.
      case CardPower.setRoll:
      case CardPower.swapNumbers:
        return -100; // Judged on the public board by the heuristic bot.
      case CardPower.turncoat:
        final guard = view.strategy.publicGuards[play.vertex];
        if (guard == null || guard.owner == view.seat) return -100;
        return guard.rank.strength * (danger ? 5.0 : 3.0) +
            view.publicScores[guard.owner] * 0.5;
      case CardPower.rallyAll:
        final rested = view.strategy.ownGuards.values
            .where((guard) => !guard.active)
            .length;
        return rested * (danger ? 9.0 : 2.5);
      case CardPower.monopoly:
        // Only public production says who is likely to hold the good.
        final good = play.receive!;
        var producers = 0;
        for (var seat = 0; seat < view.publicProduction.length; seat++) {
          if (seat != view.seat && view.publicProduction[seat][good] == true) {
            producers++;
          }
        }
        final needed = ((goal[good] ?? 0) - (view.ownGoods[good] ?? 0)).clamp(
          0,
          2 * producers,
        );
        return producers * 2.0 + needed * 5.0;
    }
  }

  static MatchEvent? playCard(
    AiTurnView view, {
    Map<Resource, int>? goal,
    BotTemperament? personality,
  }) {
    if (view.phase != MatchPhase.actions || view.actionsSinceRoll >= 7) {
      return null;
    }
    final plays = view.legalActions.whereType<PlayStrategyCard>().toList();
    double value(PlayStrategyCard play) {
      final base = _cardValue(view, play, goal);
      final power = view.ownCards[play.handIndex].definition.power;
      if (personality == null || base <= 0) return base;
      return base *
          (switch (power) {
            CardPower.sabotageRoad ||
            CardPower.razeVillage ||
            CardPower.siege ||
            CardPower.annex ||
            CardPower.exhaust ||
            CardPower.massRaid ||
            CardPower.massExhaust ||
            CardPower.turncoat ||
            CardPower.monopoly ||
            CardPower.moveBandit => personality.offensiveCardWeight,
            CardPower.freeFort ||
            CardPower.activate ||
            CardPower.rallyAll ||
            CardPower.promote => personality.defence,
            CardPower.freeRoad => personality.expansion,
            _ => 1.0,
          });
    }

    plays.sort((a, b) {
      final score = value(b).compareTo(value(a));
      if (score != 0) return score;
      final hand = a.handIndex.compareTo(b.handIndex);
      if (hand != 0) return hand;
      return a.toJson().toString().compareTo(b.toJson().toString());
    });
    if (plays.isNotEmpty && value(plays.first) > 1.5) {
      return plays.first;
    }
    // At the hand limit, free a slot for the next deterministic event draw.
    if (view.ownCards.length >= StrategyCards.handLimit) {
      final discards = view.legalActions.whereType<DiscardStrategyCard>();
      if (discards.isNotEmpty) {
        final playable = plays.map((a) => a.handIndex).toSet();
        for (final discard in discards) {
          if (!playable.contains(discard.handIndex)) return discard;
        }
        return discards.last;
      }
    }
    return null;
  }

  /// A bounded public bundle offer. The rival may decline; never assume their
  /// private stores. Keep one outstanding offer per proposer as per reducer.
  /// A conservative estimate of whether the *recipient* benefits. Only
  /// publicly visible build requirements and production are considered;
  /// another player's hidden hand is never inspected.
  static double _recipientAppeal(AiTurnView view, ProposeTrade offer) {
    // Broadcasts should be appealing to at least one *other* player, rather
    // than checking the invalid seat -1 or peeking at anybody's hand.
    if (offer.wants.values.any((amount) => amount > 1)) return -1000;
    final recipients = offer.target == -1
        ? [
            for (var i = 0; i < view.publicScores.length; i++)
              if (i != view.seat) i,
          ]
        : [offer.target];
    if (recipients.isEmpty) return -1000;
    double appealFor(int seat) {
      final goal = view.publicGoals[seat];
      final production = view.publicProduction[seat];
      // The same recipient must plausibly supply the payment and benefit.
      if (offer.wants.keys.any((good) => !(production[good] ?? false))) {
        return -1000;
      }
      double value(Resource good) {
        final usefulForBuild = (goal[good] ?? 0) > 0;
        final produces = production[good] ?? false;
        final expansion = good == Resource.wood || good == Resource.brick
            ? 0.7
            : 0.0;
        return (usefulForBuild ? 2.4 : 0.6) + (produces ? 0 : 0.85) + expansion;
      }

      final received = offer.gives.entries.fold<double>(
        0,
        (sum, entry) => sum + value(entry.key) * entry.value,
      );
      final paid = offer.wants.entries.fold<double>(
        0,
        (sum, entry) => sum + value(entry.key) * entry.value,
      );
      return received - paid;
    }

    return recipients.map(appealFor).reduce((a, b) => a > b ? a : b);
  }

  static MatchEvent? propose(
    AiTurnView view, {
    Map<Resource, int>? goal,
    bool cautious = false,
    List<ProposeTrade> excluded = const [],
    BotTemperament? personality,
  }) {
    final plan = goal ?? _goal(view);
    bool same(Map<Resource, int> a, Map<Resource, int> b) =>
        a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
    // Broadcasts are deliberate game UI behaviour. Avoid offering a leading
    // opponent the goods for a publicly inferable scoring build.
    bool safe(ProposeTrade offer) =>
        !cautious ||
        !List.generate(view.publicScores.length, (i) => i).any(
          (seat) =>
              seat != view.seat &&
              view.publicScores[seat] >= view.renownTarget - 2 &&
              view.publicScores[seat] > view.publicScores[view.seat] &&
              offer.gives.keys.any((g) => (view.publicGoals[seat][g] ?? 0) > 0),
        );
    var tries = view.triesQuietTrade;
    if (!view.quiet) {
      tries = personality == null
          ? view.triesPlayerTrade
          : view.triesPersonalityTrade(personality);
    }
    // While bot turns are skipped, only an offer a person would plausibly
    // take is worth interrupting them for.
    final appealNeeded = view.quiet ? 1.5 : 0.75;
    final gainNeeded = view.quiet ? 1.0 : 0.5;
    if (view.phase != MatchPhase.actions ||
        !tries ||
        view.actionsSinceRoll > 3 ||
        view.publicOffers.any((o) => o.proposer == view.seat)) {
      return null;
    }
    final candidates = view.legalActions
        .whereType<ProposeTrade>()
        .where(
          (offer) =>
              offer.counterOf == null &&
              safe(offer) &&
              !excluded.any(
                (old) =>
                    same(old.gives, offer.gives) &&
                    same(old.wants, offer.wants),
              ) &&
              // A broadcast should be generous enough to be worth answering.
              // Do not flood everybody with requests for equally valued goods.
              offer.gives.values.fold<int>(0, (a, b) => a + b) >
                  offer.wants.values.fold<int>(0, (a, b) => a + b) &&
              // Retain goods needed for our next build, even when receiving
              // a different missing good would increase aggregate utility.
              offer.gives.entries.every(
                (entry) =>
                    (view.ownGoods[entry.key] ?? 0) - entry.value >=
                    (plan[entry.key] ?? 0),
              ) &&
              _bundleGain(view, offer.gives, offer.wants, goal: plan) >
                  gainNeeded &&
              _recipientAppeal(view, offer) > appealNeeded,
        )
        .toList();
    if (candidates.isEmpty) return null; // Better no offer than a bad offer.

    // Rank mutually useful exchanges, rather than maximizing only our gain.
    // Reward modest generosity: a 2-for-1 of useful goods is more likely to
    // be accepted than a 1-for-1 that only benefits the proposer.
    double value(ProposeTrade offer) {
      final count =
          offer.gives.values.fold<int>(0, (a, b) => a + b) +
          offer.wants.values.fold<int>(0, (a, b) => a + b);
      return _bundleGain(view, offer.gives, offer.wants, goal: plan) / count +
          1.25 * _recipientAppeal(view, offer);
    }

    candidates.sort((a, b) {
      final score = value(b).compareTo(value(a));
      if (score != 0) return score;
      final give = a.give.index.compareTo(b.give.index);
      return give != 0 ? give : a.want.index.compareTo(b.want.index);
    });
    return candidates.first;
  }
}
