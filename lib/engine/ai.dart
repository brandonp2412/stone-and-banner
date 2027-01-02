import 'dart:convert';

import 'advanced.dart';
import 'ai_cards.dart';
import 'board.dart';
import 'bot_personality.dart';
import 'cards.dart';
import 'game.dart';
import 'match.dart';
import 'trade_sentiment.dart';

/// A deliberately narrow observation for an offline AI seat.
///
/// No MatchState, other player's stores/cards, deck order or replay seed is
/// exposed to the decision policy. Only the trusted host calls [observe].
class AiTurnView {
  AiTurnView._(
    this._seed, {
    required this.boardSeed,
    required this.seat,
    required this.phase,
    required this.activeSeat,
    required this.round,
    required this.eventOrdinal,
    required this.publicScores,
    required this.renownTarget,
    required this.publicGoals,
    required this.publicProduction,
    required this.ownGoods,
    required this.ownCards,
    required this.publicOffers,
    required this.legalActions,
    required this.actionsSinceRoll,
    required this.strategy,
    required this.handCapacity,
    this.partners,
  });

  /// Resource cards this seat can hold before a seven forces a discard.
  final int handCapacity;

  /// While bot turns are skipped, the only seats this bot trades with.
  /// Null means it may trade with anyone.
  final Set<int>? partners;

  /// Whether this seat is trading in quiet mode, with [partners] only.
  bool get quiet => partners != null;

  final int seat, activeSeat, round, eventOrdinal, actionsSinceRoll;
  final MatchPhase phase;
  final List<int> publicScores;
  final int renownTarget;

  /// Public build costs and resource access, never opponents' private hands.
  final List<Map<Resource, int>> publicGoals;
  final List<Map<Resource, bool>> publicProduction;
  final Map<Resource, int> ownGoods;
  final List<HeldCard> ownCards;

  /// Public outstanding offers; no concealed inventories are included.
  final List<TradeProposal> publicOffers;
  final List<MatchEvent> legalActions;
  final int _seed;
  final int boardSeed;
  BotTemperament get personality => BotTemperament.seeded(boardSeed, seat);

  bool triesPersonalityTrade(BotTemperament temperament) =>
      AiActionAdapter._mix(
            boardSeed ^ (round * 0x85ebca6b) ^ ((seat + 1) * 0x9e3779b9),
          ) %
          100 <
      temperament.tradeChance;
  final AiStrategySignals strategy;

  /// Stable for the whole turn, so taking actions cannot reroll an offer.
  bool get triesPlayerTrade =>
      AiActionAdapter._mix(
            _seed ^ (round * 0x85ebca6b) ^ ((seat + 1) * 0x9e3779b9),
          ) %
          100 <
      25;

  /// Quiet-mode offers are rare: about one bot turn in twelve, so skipping
  /// bot turns is not interrupted by a stream of proposals.
  bool get triesQuietTrade =>
      AiActionAdapter._mix(
            boardSeed ^ (round * 0x27d4eb2d) ^ ((seat + 1) * 0x165667b1),
          ) %
          100 <
      8;
}

/// Public and own-seat signals for advanced planning. No opponent's stores,
/// cards, private deck order, or future rolls cross this boundary.
class AiStrategySignals {
  const AiStrategySignals({
    required this.season,
    required this.pressure,
    required this.roundsUntilRaid,
    required this.invasionThreat,
    required this.sharedDefence,
    required this.invasionAid,
    required this.aidRespondersRemaining,
    required this.scoreDeficit,
    required this.reworkedRealmRewards,
    required this.dryRolls,
    required this.reliefUsed,
    required this.tradeRate,
    required this.ownSites,
    required this.ownGuards,
    required this.publicGuards,
    required this.fortified,
    required this.levels,
    required this.productionPips,
    required this.bankStock,
  });

  final int season, pressure, roundsUntilRaid;
  final int invasionThreat, sharedDefence, invasionAid;
  final int aidRespondersRemaining, scoreDeficit, dryRolls, tradeRate;
  final bool reworkedRealmRewards, reliefUsed;
  final Map<int, Structure> ownSites;
  final Map<int, GuardPiece> ownGuards, publicGuards;
  final Set<int> fortified;
  final Map<StrategyDeck, int> levels, productionPips;
  final Map<Resource, int> bankStock;
}

/// Pure engine-facing AI adapter. It is intentionally a finite *subset* of
/// legal actions: the engine permits unbounded offer quantities, and stealing a
/// particular good requires knowledge of an opponent's private inventory.
///
/// The host still applies selected events through MatchEngine.apply. The AI
/// cannot act for a different seat or reuse a stale observation.
abstract final class AiActionAdapter {
  /// With [trades] off the bot can only turn down or withdraw offers.
  /// With [partners] it trades only with those seats: it may accept or
  /// counter their offers, and its own offers go to them by name instead of
  /// to the whole table. Skipping bot turns uses this with the human seats.
  static AiTurnView observe(
    MatchState state,
    int seat, {
    bool trades = true,
    Set<int>? partners,
  }) {
    RangeError.checkValidIndex(seat, state.players, 'seat');
    final expected = state.actingSeat;
    if (seat != expected) {
      throw StateError('Bot may observe only the acting/responding seat.');
    }

    final actions = <MatchEvent>[];
    if (state.blocksTurnForDiscard) {
      final hand = Map<Resource, int>.of(state.players[seat].stores);
      final goods = <Resource, int>{};
      for (var left = state.pendingDiscards[seat]!; left > 0; left--) {
        final ranked = Resource.values.toList()
          ..sort((a, b) => (hand[b] ?? 0).compareTo(hand[a] ?? 0));
        final good = ranked.first;
        goods[good] = (goods[good] ?? 0) + 1;
        hand[good] = hand[good]! - 1;
      }
      actions.add(DiscardResources(seat, goods));
    } else if (state.tactical case final TacticalWindow window) {
      actions.add(RespondTactical(window.id, seat, TacticalChoice.pass));
      if (window.kind == TacticalKind.bandit &&
          MatchEngine.canIntercept(state, seat)) {
        actions.add(RespondTactical(window.id, seat, TacticalChoice.intercept));
      }
      if (window.kind == TacticalKind.governance) {
        for (final index in MatchEngine.counterCards(
          state,
          seat,
          window.card!,
        )) {
          actions.add(
            RespondTactical(
              window.id,
              seat,
              TacticalChoice.counter,
              cardIndex: index,
            ),
          );
        }
      }
      if (window.kind == TacticalKind.invasion &&
          MatchEngine.canAid(state, seat)) {
        for (final good in [Resource.wheat, Resource.ore]) {
          if ((state.players[seat].stores[good] ?? 0) > 0) {
            actions.add(
              RespondTactical(window.id, seat, TacticalChoice.aid, good: good),
            );
          }
        }
      }
    } else {
      switch (state.phase) {
        case MatchPhase.setupVillage:
          actions.addAll(
            MatchEngine.legalVertices(state).map(PlaceVillage.new),
          );
        case MatchPhase.setupRoad:
          actions.addAll(MatchEngine.legalEdges(state).map(PlaceRoad.new));
        case MatchPhase.roll:
          final (first, second) = MatchEngine.expectedDice(state);
          actions.add(RollDice(first, second));
        case MatchPhase.bandit:
          for (var tile = 0; tile < state.board.tiles.length; tile++) {
            if (tile != state.banditTile) {
              final victims = MatchEngine.banditVictims(state, tile);
              if (victims.isEmpty) {
                actions.add(MoveBandit(tile));
              } else {
                actions.addAll(
                  victims.map((victim) => MoveBandit(tile, victim: victim)),
                );
              }
            }
          }
        case MatchPhase.invasion:
          actions.add(const ResolveInvasion());
        case MatchPhase.actions:
          _actionPhase(state, actions);
        case MatchPhase.finished:
          break;
      }
    }

    if (partners != null) {
      final offers = {for (final offer in state.offers) offer.id: offer};
      final targeted = <MatchEvent>[];
      for (final action in actions) {
        if (action is RespondTrade && action.accept) {
          final offer = offers[action.offerId];
          if (offer != null && partners.contains(offer.proposer)) {
            targeted.add(action);
          }
        } else if (action is ProposeTrade && action.counterOf != null) {
          if (partners.contains(action.target)) targeted.add(action);
        } else if (action is ProposeTrade) {
          for (final partner in partners.toList()..sort()) {
            if (partner == seat) continue;
            targeted.add(
              ProposeTrade(
                partner,
                action.give,
                action.giveCount,
                action.want,
                action.wantCount,
                giveBundle: action.giveBundle,
                wantBundle: action.wantBundle,
              ),
            );
          }
        } else {
          targeted.add(action);
        }
      }
      actions
        ..clear()
        ..addAll(targeted);
    } else if (!trades) {
      actions.removeWhere(
        (e) => e is ProposeTrade || (e is RespondTrade && e.accept),
      );
    }

    // Preserve enumeration order, de-duplicating by canonical replay payload.
    final production = _productionBySeat(state);
    final grievances = TradeSentiment.grievances(state, seat);
    final distinct = <String, MatchEvent>{};
    for (final action in actions) {
      if (action is ProposeTrade && action.counterOf == null) {
        // A broadcast is valid when at least one opponent could plausibly
        // supply the requested goods. Everyone still receives the invitation.
        // Never index the private/public player arrays using target -1.
        final recipients = action.target == -1
            ? [
                for (var i = 0; i < state.players.length; i++)
                  if (i != seat) i,
              ]
            : [action.target];
        final feasible = recipients.any(
          (recipient) =>
              TradeSentiment.willingToOffer(
                state,
                seat,
                recipient,
                grievances[recipient] ?? 0,
              ) &&
              action.wants.keys.every(production[recipient].contains),
        );
        if (!feasible) continue;
      }
      distinct.putIfAbsent(jsonEncode(action.toJson()), () => action);
    }
    final player = state.players[seat];
    return AiTurnView._(
      state.seed,
      boardSeed: state.board.seed,
      renownTarget: state.balance.renownTarget,
      seat: seat,
      phase: state.phase,
      activeSeat: state.active,
      round: state.round,
      eventOrdinal: state.events.length,
      publicScores: List.unmodifiable([
        for (var i = 0; i < state.players.length; i++)
          MatchEngine.score(state, i),
      ]),
      publicGoals: List.unmodifiable([
        for (var i = 0; i < state.players.length; i++)
          Map<Resource, int>.unmodifiable(_publicGoal(state, i)),
      ]),
      publicProduction: List.unmodifiable([
        for (var i = 0; i < state.players.length; i++)
          Map<Resource, bool>.unmodifiable({
            for (final good in Resource.values)
              good: production[i].contains(good),
          }),
      ]),
      ownGoods: Map.unmodifiable(player.stores),
      ownCards: List.unmodifiable(player.cards),
      publicOffers: List.unmodifiable(state.offers),
      legalActions: List.unmodifiable(distinct.values),
      actionsSinceRoll: _actionsSinceRoll(state),
      strategy: _strategySignals(state, seat),
      handCapacity: MatchEngine.handCapacity(state, seat),
      partners: partners == null ? null : Set.unmodifiable(partners),
    );
  }

  /// Use only public villages, surrounding tiles and visible developments.
  /// Never ask a rival for a resource they have no normal way of producing.
  /// Public site upgrades reveal which construction goods each seat needs.
  /// No opposing inventory is inspected.
  static Map<Resource, int> _publicGoal(MatchState state, int seat) {
    final sites = state.sites.values
        .where((site) => site.owner == seat)
        .map((site) => site.structure);
    if (sites.contains(Structure.village)) return MatchEngine.townCost;
    if (sites.contains(Structure.town)) return MatchEngine.capitalCost;
    return MatchEngine.villageCost;
  }

  static bool recipientCanProduce(MatchState s, int recipient, Resource good) {
    if (recipient < 0 || recipient >= s.players.length) return false;
    return _productionBySeat(s)[recipient].contains(good);
  }

  static List<Set<Resource>> _productionBySeat(MatchState s) {
    final production = List.generate(s.players.length, (_) => <Resource>{});
    for (final entry in s.sites.entries) {
      final site = entry.value;
      final player = s.players[site.owner];
      final goods = production[site.owner];
      final total = switch (site.structure) {
        Structure.village => 1,
        Structure.town => 2,
        Structure.capital => 3,
      };
      for (final tileId in s.topology.vertices[entry.key].tiles) {
        final land = s.board.tiles[tileId].land;
        final commodity = StrategyDeck.values
            .where(
              (track) => track.sourceLand == land && player.level(track) > 0,
            )
            .firstOrNull;
        final converted = switch (true) {
          _ when site.structure == Structure.village || commodity == null => 0,
          _ =>
            player.level(commodity) == 5 && s.balance.capstoneBasicBonus == 0
                ? 2
                : 1,
        };
        if (land.produces case final good? when total > converted) {
          goods.add(good);
        }
        if (commodity != null) goods.add(commodity.commodity);
      }
    }
    return production;
  }

  static AiStrategySignals _strategySignals(MatchState state, int seat) {
    const pips = <int, int>{
      2: 1,
      3: 2,
      4: 3,
      5: 4,
      6: 5,
      8: 5,
      9: 4,
      10: 3,
      11: 2,
      12: 1,
    };
    final ownSites = <int, Structure>{};
    final production = {for (final track in StrategyDeck.values) track: 0};
    for (final entry in state.sites.entries) {
      if (entry.value.owner != seat) continue;
      ownSites[entry.key] = entry.value.structure;
      if (entry.value.structure == Structure.village) continue;
      for (final tile in state.topology.vertices[entry.key].tiles) {
        if (tile == state.banditTile) continue;
        final land = state.board.tiles[tile].land;
        final number = state.board.tiles[tile].productionNumber;
        for (final track in StrategyDeck.values) {
          if (track.sourceLand == land) {
            production[track] = production[track]! + (pips[number] ?? 0);
          }
        }
      }
    }
    final ownGuards = <int, GuardPiece>{
      for (final entry in state.guards.entries)
        if (entry.value.owner == seat) entry.key: entry.value,
    };
    final scores = <int>[];
    for (var i = 0; i < state.players.length; i++) {
      scores.add(MatchEngine.score(state, i));
    }
    final best = scores.reduce((a, b) => a > b ? a : b);
    return AiStrategySignals(
      // Three complete rounds per season; no assumed production multiplier.
      season: ((state.round - 1) ~/ 3) % 4,
      pressure: state.reaverPressure,
      roundsUntilRaid: state.raidInterval - state.reaverPressure,
      invasionThreat: MatchEngine.invasionStrength(state),
      sharedDefence: MatchEngine.defenceStrength(state),
      invasionAid: state.invasionAid,
      aidRespondersRemaining: (state.tactical?.responders.length ?? 1) - 1,
      scoreDeficit: best - scores[seat],
      reworkedRealmRewards: state.balance.reworkedRealmRewards,
      dryRolls: state.dryRolls[seat] ?? 0,
      reliefUsed: state.reliefUsed.contains(seat),
      tradeRate: MatchEngine.tradeRate(state, seat),
      ownSites: Map.unmodifiable(ownSites),
      ownGuards: Map.unmodifiable(ownGuards),
      publicGuards: Map.unmodifiable(state.guards),
      fortified: Set.unmodifiable(state.fortified),
      levels: Map.unmodifiable({
        for (final track in StrategyDeck.values)
          track: state.players[seat].level(track),
      }),
      productionPips: Map.unmodifiable(production),
      bankStock: Map.unmodifiable(state.bank),
    );
  }

  static T? _first<T extends MatchEvent>(AiTurnView view) {
    for (final action in view.legalActions) {
      if (action is T) return action;
    }
    return null;
  }

  /// A bounded, replay-safe advanced policy; all candidates are from the
  /// adapter whitelist, so finite bank stock and legality stay in the reducer.
  static MatchEvent? advancedDecision(
    AiTurnView view, {
    Map<Resource, int>? constructionGoal,
    bool deferDefence = false,
    bool deferExchange = false,
    BotTemperament? personality,
  }) {
    final s = view.strategy;
    final actions = view.legalActions;
    if (view.phase == MatchPhase.finished) return null;
    if (view.phase == MatchPhase.actions && view.actionsSinceRoll >= 8) {
      return _first<EndTurn>(view);
    }

    final tactical = _first<RespondTactical>(view);
    if (tactical != null) {
      final counter = actions.whereType<RespondTactical>().where(
        (a) =>
            a.choice == TacticalChoice.counter ||
            a.choice == TacticalChoice.intercept,
      );
      if (counter.isNotEmpty) return counter.first;
      final gap = s.invasionThreat - s.sharedDefence - s.invasionAid;
      final aid = actions
          .whereType<RespondTactical>()
          .where((a) => a.choice == TacticalChoice.aid)
          .toList();
      if (gap > 0 && aid.isNotEmpty) {
        // Unknown future responders' hands are NOT inspected. Use only the
        // upper bound of two aid per public remaining respondent.
        final ownMaximum = aid.any((a) => a.good == Resource.ore) ? 2 : 1;
        final feasible = gap <= ownMaximum + s.aidRespondersRemaining * 2;
        if (feasible) {
          if (gap == 1) {
            for (final a in aid) {
              if (a.good == Resource.wheat) return a;
            }
          }
          for (final a in aid) {
            if (a.good == Resource.ore) return a;
          }
          return aid.first;
        }
      }
      return tactical; // The first tactical choice is the legal Pass.
    }
    if (view.phase != MatchPhase.actions) return null;

    final upgrades = actions.whereType<UpgradeSite>().toList();
    for (final a in upgrades) {
      if (s.ownSites[a.vertex] == Structure.town) return a;
    }
    final village = _first<PlaceVillage>(view);
    if (village != null) return village;
    if (upgrades.isNotEmpty) return upgrades.first;

    final gap = s.invasionThreat - s.sharedDefence;
    final impending = s.pressure >= 2 && gap > 0;
    final activates = actions.whereType<ActivateGuard>().toList();
    final promotes = actions.whereType<PromoteGuard>().toList();
    final forts = actions.whereType<FortifyTown>().toList();
    final recruits = actions.whereType<RecruitGuard>().toList();
    if (impending && !deferDefence) {
      if (activates.isNotEmpty) return activates.first;
      // Forts both strengthen defence and absorb a failed invasion hit.
      if (forts.isNotEmpty) return forts.first;
      if (promotes.isNotEmpty) return promotes.first;
      // Recruits cannot activate in their recruitment turn.
      if (s.roundsUntilRaid > 1 &&
          recruits.isNotEmpty &&
          s.ownGuards.length < 2 &&
          s.ownGuards.values.every((guard) => guard.active)) {
        return recruits.first;
      }
    }

    final development = actions.whereType<DevelopTown>().toList();
    double baseDevelopValue(DevelopTown a) {
      final level = s.levels[a.track] ?? 0;
      final production = s.productionPips[a.track] ?? 0;
      if (level == 0) {
        return 4 +
            production * 0.8 +
            (a.track == StrategyDeck.commerce ? 2 : 0);
      }
      if (a.track == StrategyDeck.commerce && level == 1) return 20;
      if (a.track == StrategyDeck.governance &&
          level == 1 &&
          s.pressure >= 2 &&
          gap > 0) {
        return 24;
      }
      if (a.track == StrategyDeck.innovation &&
          level == 2 &&
          (s.reworkedRealmRewards || s.scoreDeficit >= 3) &&
          s.dryRolls > 0 &&
          !s.reliefUsed) {
        return 22;
      }
      if (a.track == StrategyDeck.innovation &&
          level == 3 &&
          (s.reworkedRealmRewards || s.scoreDeficit >= 3) &&
          !s.reliefUsed) {
        return 18;
      }
      if (a.track == StrategyDeck.commerce &&
          (level == 3 || (level == 4 && s.reworkedRealmRewards))) {
        return 17;
      }
      if (a.track == StrategyDeck.governance &&
          level == 4 &&
          s.pressure >= 2 &&
          gap > 0) {
        return 17;
      }
      return production > 0 ? 6 + production * 0.4 : 1;
    }

    double developValue(DevelopTown a) =>
        baseDevelopValue(a) +
        (a.track == personality?.preferredTrack ? 2.0 : 0.0);

    if (development.isNotEmpty) {
      development.sort((a, b) {
        final result = developValue(b).compareTo(developValue(a));
        return result != 0 ? result : a.track.index.compareTo(b.track.index);
      });
      final selected = development.first;
      final value = developValue(selected);
      // Hard reserves construction goods unless the development has a
      // meaningful economic/defensive payoff. Legacy callers retain the policy.
      if (value >= 6 &&
          (constructionGoal == null ||
              value >= 17 ||
              selected.track
                  .costFor((s.levels[selected.track] ?? 0) + 1)
                  .entries
                  .every(
                    (e) =>
                        (view.ownGoods[e.key] ?? 0) - e.value >=
                        (constructionGoal[e.key] ?? 0),
                  ))) {
        return selected;
      }
    }

    // Recover construction deficits via *actual* stock-backed bank trades.
    // Preserve goods already needed for the next reachable Renown upgrade.
    final goal = switch (true) {
      _ when s.ownSites.values.contains(Structure.town) =>
        MatchEngine.capitalCost,
      _ =>
        s.ownSites.values.contains(Structure.village)
            ? MatchEngine.townCost
            : MatchEngine.villageCost,
    };
    final exchanges = actions.whereType<BankExchange>().where((a) {
      final deficit = (goal[a.receive] ?? 0) - (view.ownGoods[a.receive] ?? 0);
      final spare = (view.ownGoods[a.give] ?? 0) - (goal[a.give] ?? 0);
      return deficit > 0 &&
          spare >= s.tradeRate &&
          (s.bankStock[a.receive] ?? 0) > 0;
    }).toList();
    if (!deferExchange && exchanges.isNotEmpty) {
      exchanges.sort((a, b) {
        final aDeficit =
            (goal[a.receive] ?? 0) - (view.ownGoods[a.receive] ?? 0);
        final bDeficit =
            (goal[b.receive] ?? 0) - (view.ownGoods[b.receive] ?? 0);
        final result = bDeficit.compareTo(aDeficit);
        return result != 0
            ? result
            : (a.give.index * 8 + a.receive.index).compareTo(
                b.give.index * 8 + b.receive.index,
              );
      });
      return exchanges.first;
    }

    // Movement has strategic value only if it displaces a weaker rival.
    // Empty-junction shuffling can burn turns without adding defence.
    final displacements = actions
        .whereType<MoveGuard>()
        .where(
          (a) =>
              s.publicGuards.containsKey(a.to) &&
              s.publicGuards[a.to]!.owner != view.seat,
        )
        .toList();
    if (displacements.isNotEmpty) {
      displacements.sort((a, b) {
        final rank = s.publicGuards[b.to]!.rank.strength.compareTo(
          s.publicGuards[a.to]!.rank.strength,
        );
        return rank != 0 ? rank : a.to.compareTo(b.to);
      });
      return displacements.first;
    }
    // Keep development and military investment bounded and leave the
    // lower-level draft/road/card selection to the existing policy.
    return null;
  }

  static void _actionPhase(MatchState s, List<MatchEvent> actions) {
    for (final vertex in MatchEngine.legalVertices(s)) {
      actions.add(PlaceVillage(vertex));
    }
    for (final edge in MatchEngine.legalEdges(s)) {
      actions.add(PlaceRoad(edge));
    }
    for (final vertex in MatchEngine.legalUpgrades(s)..sort()) {
      actions.add(UpgradeSite(vertex));
    }
    for (final track in StrategyDeck.values) {
      if (MatchEngine.canDevelop(s, track)) actions.add(DevelopTown(track));
    }
    for (final vertex in s.sites.keys.toList()..sort()) {
      if (MatchEngine.legalFort(s, vertex)) {
        actions.add(FortifyTown(vertex));
      }
    }
    for (var vertex = 0; vertex < s.topology.vertices.length; vertex++) {
      if (MatchEngine.legalRecruit(s, vertex)) {
        actions.add(RecruitGuard(vertex));
      }
    }
    for (final from in s.guards.keys.toList()..sort()) {
      if (MatchEngine.legalActivate(s, from)) actions.add(ActivateGuard(from));
      if (MatchEngine.legalPromote(s, from)) actions.add(PromoteGuard(from));
      for (final to in MatchEngine.legalGuardDestinations(s, from)) {
        actions.add(MoveGuard(from, to));
      }
    }
    for (var i = 0; i < s.current.cards.length; i++) {
      // Unlike other powers, seizeGood legality checks a rival's hidden
      // inventory. Do not ask the engine for its targets in this adapter.
      if (s.current.cards[i].definition.power != CardPower.seizeGood) {
        actions.addAll(MatchEngine.legalCardPlays(s, i));
      }
      // Unplayable cards never hold the AI's turn hostage.
      actions.add(DiscardStrategyCard(i));
    }

    for (final give in Resource.values) {
      final rate = MatchEngine.tradeRate(s, s.active, give);
      if ((s.current.stores[give] ?? 0) < rate) continue;
      for (final receive in Resource.values) {
        if (receive == give) continue;
        final count = MatchEngine.bankTradeReceipt(s, receive);
        if ((s.bank[receive] ?? 0) >= count) {
          actions.add(BankExchange(give, receive));
        }
      }
    }

    // Include resolved offers and counters so changing the goods or target,
    // declining, withdrawing, or restoring a save cannot allow another ask.
    final proposedThisTurn = s.events.reversed
        .takeWhile((event) => event is! RollDice && event is! EndTurn)
        .any((event) => event is ProposeTrade);
    final canPropose =
        !proposedThisTurn && !s.offers.any((o) => o.proposer == s.active);

    for (final offer in s.offers) {
      if (offer.canRespond(s.active)) {
        actions.add(RespondTrade(s.active, false, offerId: offer.id));
        if (!offer.wantsAny &&
            !s.pendingDiscards.containsKey(offer.proposer) &&
            canPayTrade(s.current.stores, offer.wants)) {
          actions.add(RespondTrade(s.active, true, offerId: offer.id));
        }
        if (canPropose) {
          // A counter uses an explicitly visible offered good. Never inspect
          // the proposer's private stores to decide what they can afford.
          for (final give in Resource.values) {
            if (offer.gives.containsKey(give) ||
                (s.current.stores[give] ?? 0) <
                    (offer.wantsAny ? offer.wantCount : 1)) {
              continue;
            }
            actions.add(
              ProposeTrade(
                offer.proposer,
                give,
                offer.wantsAny ? offer.wantCount : 1,
                offer.give,
                offer.wantsAny ? offer.giveCount : 1,
                wantBundle: offer.wantsAny ? offer.gives : null,
                counterOf: offer.id,
                counterActor: offer.target == -1 ? s.active : null,
              ),
            );
          }
        }
      }
      if (offer.proposer == s.active) {
        actions.add(WithdrawTrade(offer.id));
      }
    }

    if (canPropose) {
      // Bounded bundles: up to three of one good or one each of two goods.
      // Candidate generation uses only our inventory, never a rival's hand.
      final bundles = <Map<Resource, int>>[
        for (final good in Resource.values)
          for (var count = 1; count <= 3; count++) {good: count},
        for (final first in Resource.values)
          for (final second in Resource.values)
            if (first.index < second.index) {first: 1, second: 1},
      ];
      for (final gives in bundles) {
        if (!canPayTrade(s.current.stores, gives)) continue;
        for (final wants in bundles) {
          if (gives.keys.any(wants.containsKey)) continue;
          final paid = gives.values.fold<int>(0, (a, b) => a + b);
          final asked = wants.values.fold<int>(0, (a, b) => a + b);
          if (asked > paid || paid > asked * 2) continue;
          // Original AI offers are always broadcasts. Every human sees the
          // same trade, and at most one recipient can accept it. Counters
          // remain addressed to the original proposer.
          actions.add(
            ProposeTrade(
              -1,
              gives.keys.first,
              gives.values.first,
              wants.keys.first,
              wants.values.first,
              giveBundle: gives,
              wantBundle: wants,
            ),
          );
        }
      }
    }

    actions.add(const EndTurn());
  }

  static int _actionsSinceRoll(MatchState s) {
    var count = 0;
    for (final event in s.events.reversed) {
      if (event is RollDice || event is EndTurn) break;
      count++;
    }
    return count;
  }

  static int _mix(int value) {
    var x = value & 0xffffffff;
    if (x == 0) x = 0x6d2b79f5;
    x ^= (x << 13) & 0xffffffff;
    x ^= x >> 17;
    x ^= (x << 5) & 0xffffffff;
    return x & 0xffffffff;
  }

  /// Decision depends solely on saved match seed, seat, event ordinal and
  /// that seat's options. No wall-clock, global Random or mutable RNG cursor.
  /// At most eight post-roll events are selected before End Turn is forced.
  static MatchEvent? decide(AiTurnView view) {
    if (view.legalActions.isEmpty) return null;
    final reaction = AiCardStrategy.tactical(view);
    if (reaction != null) return reaction;
    if (view.phase == MatchPhase.actions) {
      if (view.actionsSinceRoll >= 8) {
        return view.legalActions.whereType<EndTurn>().first;
      }
      final answer = AiCardStrategy.incomingOffer(view);
      if (answer != null) return answer;
    }
    final advanced = advancedDecision(view);
    if (advanced != null) return advanced;
    if (view.phase == MatchPhase.actions) {
      final card = AiCardStrategy.playCard(view);
      if (card != null) return card;
      final offer = AiCardStrategy.propose(view);
      if (offer != null) return offer;
    }
    final key = _mix(
      view._seed ^
          ((view.seat + 1) * 0x9e3779b9) ^
          (view.eventOrdinal * 0x85ebca6b),
    );
    if (view.phase == MatchPhase.actions) {
      final end = view.legalActions.whereType<EndTurn>().first;
      if (view.actionsSinceRoll >= 8 || key % 5 == 0) return end;
      final other = view.legalActions
          .where((e) => e is! EndTurn && e is! ProposeTrade)
          .toList();
      return other.isEmpty ? end : other[key % other.length];
    }
    return view.legalActions[key % view.legalActions.length];
  }

  /// Offers are non-binding. An AI must not crash or accept an impossible
  /// trade when the proposer's stock changed after making the offer. This
  /// validation happens in the trusted reducer adapter, not in the AI view,
  /// so private inventories remain hidden from policy decisions.
  static MatchEvent settleTradeResponse(MatchState state, MatchEvent event) {
    if (event is! RespondTrade || !event.accept) return event;
    final offers = state.offers.where(
      (offer) =>
          offer.canRespond(event.player) &&
          (event.offerId == null || offer.id == event.offerId),
    );
    if (offers.isEmpty) return event;
    final offer = offers.first;
    if (offer.wantsAny ||
        !canPayTrade(state.players[offer.proposer].stores, offer.gives) ||
        !canPayTrade(state.players[event.player].stores, offer.wants)) {
      return RespondTrade(event.player, false, offerId: offer.id);
    }
    return event;
  }

  /// Rechecks observation freshness and whitelist membership at dispatch.
  static MatchState applySelected(
    MatchState state,
    AiTurnView view,
    MatchEvent action,
  ) {
    if (state.seed != view._seed ||
        state.events.length != view.eventOrdinal ||
        state.active != view.activeSeat ||
        state.phase != view.phase ||
        (state.actingSeat) != view.seat) {
      throw StateError('Bot observation is stale or belongs to another seat.');
    }
    final key = jsonEncode(action.toJson());
    if (!view.legalActions.any((e) => jsonEncode(e.toJson()) == key)) {
      throw StateError('Bot selected an action outside its legal options.');
    }
    return MatchEngine.apply(state, settleTradeResponse(state, action));
  }
}
