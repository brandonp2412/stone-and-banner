part of 'match.dart';

MatchState _apply(
  MatchState state,
  MatchEvent event, {
  bool replaying = false,
}) {
  MatchEngine._require(
    state.phase != MatchPhase.finished && MatchEngine.winner(state) == null,
    'Match is finished.',
  );
  MatchEngine._require(
    state.tactical == null ||
        (state.parallelDiscards && event is DiscardResources) ||
        event is RespondTactical ||
        event is TimeoutTactical,
    'Resolve or pass the tactical window first.',
  );
  // Rooms once let the turn continue past other players' discards, settling
  // them automatically. Only saved logs from then may still do that.
  final backgroundDiscard =
      replaying &&
      state.parallelDiscards &&
      !state.pendingDiscards.containsKey(state.active);
  MatchEngine._require(
    !state.blocksTurnForDiscard ||
        event is DiscardResources ||
        backgroundDiscard,
    'Choose resources to discard first.',
  );
  var s = state;

  if (event is DiscardResources) {
    final required = s.pendingDiscards[event.player];
    MatchEngine._require(
      required != null && s.canDiscard(event.player),
      'Not waiting for this player to discard.',
    );
    MatchEngine._require(
      event.goods.values.fold<int>(0, (a, b) => a + b) == required,
      'Discard exactly half your hand, rounded down.',
    );
    s = _settleResourceDiscard(s, event.player, event.goods);
  } else if (event is RespondTactical || event is TimeoutTactical) {
    s = MatchEngine._react(s, event, replaying: replaying);
  } else if (event is PlaceVillage) {
    MatchEngine._require(
      MatchEngine.legalVillage(s, event.vertex),
      'Village cannot be placed there.',
    );
    if (s.phase == MatchPhase.actions) {
      s = MatchEngine._pay(s, MatchEngine.villageCost);
    }
    s = s.copyWith(
      sites: {
        ...s.sites,
        event.vertex: Site(
          s.active,
          s.phase == MatchPhase.setupVillage && s.setupStep >= s.players.length
              ? Structure.town
              : Structure.village,
        ),
      },
      phase: s.phase == MatchPhase.setupVillage
          ? MatchPhase.setupRoad
          : MatchPhase.actions,
      pendingVillage: s.phase == MatchPhase.setupVillage ? event.vertex : null,
      clearPendingVillage: s.phase != MatchPhase.setupVillage,
    );
    s = MatchEngine._recalculateRoads(MatchEngine._syncBuildings(s));
    if (state.phase == MatchPhase.setupVillage &&
        s.setupStep >= s.players.length) {
      s = MatchEngine._awardSetupGoods(s, event.vertex);
    }
  } else if (event is PlaceRoad) {
    MatchEngine._require(
      MatchEngine.legalRoad(s, event.edge),
      'Road must join your network.',
    );
    final setup = s.phase == MatchPhase.setupRoad;
    if (!setup) s = MatchEngine._pay(s, MatchEngine.effectiveRoadCost(s));
    s = s.copyWith(roads: {...s.roads, event.edge: s.active});
    s = MatchEngine._recalculateRoads(s);
    if (setup) {
      final next = s.setupStep + 1, count = s.players.length;
      final player =
          s.turnOrder[switch (true) {
            _ when next >= count * 2 => 0,
            _ => next < count ? next : count * 2 - 1 - next,
          }];
      s = s.copyWith(
        setupStep: next,
        active: player,
        clearPendingVillage: true,
        phase: next == count * 2 ? MatchPhase.roll : MatchPhase.setupVillage,
      );
    }
  } else if (event is UpgradeSite) {
    MatchEngine._require(
      MatchEngine.legalUpgrade(s, event.vertex),
      'Cannot upgrade that site.',
    );
    final current = s.sites[event.vertex]!;
    final next = current.structure == Structure.village
        ? Structure.town
        : Structure.capital;
    s = MatchEngine._pay(s, switch (true) {
      _ when next == Structure.town =>
        (s.reaverScars.contains(event.vertex)
            ? MatchEngine.rebuildCost
            : MatchEngine.townCost),
      _ => MatchEngine.capitalCost,
    });
    final players = List<PlayerState>.of(s.players);
    var firstCapital = s.firstCapitalOwner;
    if (next == Structure.capital && firstCapital == null) {
      firstCapital = s.active;
      players[s.active] = s.current.copyWith(
        charterPoints: s.current.charterPoints + 1,
      );
    }
    s = MatchEngine._syncBuildings(
      s.copyWith(
        players: players,
        firstCapitalOwner: firstCapital,
        reaverScars: {...s.reaverScars}..remove(event.vertex),
        sites: {...s.sites, event.vertex: Site(s.active, next)},
      ),
    );
  } else if (event is DevelopTown) {
    MatchEngine._require(
      MatchEngine._canPayForDevelopment(s, event.track),
      'Cannot develop that track.',
    );
    // Recorded developments used to allow any owned Town or Capital.
    MatchEngine._require(
      replaying ||
          MatchEngine.developmentHexes(s, event.track, s.active).isNotEmpty,
      'Your Town or Capital must border the matching terrain.',
    );
    final level = s.current.level(event.track) + 1;
    s = MatchEngine._pay(s, MatchEngine.developmentCost(s, event.track, level));
    final players = List<PlayerState>.of(s.players);
    players[s.active] = s.current.copyWith(
      developments: {...s.current.developments, event.track: level},
    );
    s = s.copyWith(players: players);
  } else if (event is FortifyTown) {
    MatchEngine._require(
      MatchEngine.legalFort(s, event.vertex),
      'Cannot fortify that Town.',
    );
    s = MatchEngine._pay(s, MatchEngine.fortCost);
    s = s.copyWith(fortified: {...s.fortified, event.vertex});
  } else if (event is RecruitGuard) {
    MatchEngine._require(
      MatchEngine.legalRecruit(s, event.vertex),
      'Cannot recruit there.',
    );
    s = MatchEngine._pay(
      s,
      s.current.level(StrategyDeck.governance) >= 4
          ? {Resource.wool: 1}
          : MatchEngine.recruitCost,
    );
    s = MatchEngine._recalculateRoads(
      s.copyWith(
        guards: {
          ...s.guards,
          event.vertex: GuardPiece(
            s.active,
            GuardRank.sentinel,
            false,
            s.turnSerial,
          ),
        },
      ),
    );
  } else if (event is ActivateGuard) {
    MatchEngine._require(
      MatchEngine.legalActivate(s, event.vertex),
      'Cannot activate that Guard.',
    );
    s = MatchEngine._pay(s, MatchEngine.activationCost(s));
    s = s.copyWith(
      guards: {
        ...s.guards,
        event.vertex: s.guards[event.vertex]!.copyWith(active: true, blocks: 0),
      },
    );
  } else if (event is PromoteGuard) {
    MatchEngine._require(
      MatchEngine.legalPromote(s, event.vertex),
      'Cannot promote that Guard.',
    );
    final guard = s.guards[event.vertex]!;
    s = MatchEngine._pay(s, MatchEngine.promotionCost(guard.rank));
    s = s.copyWith(
      guards: {
        ...s.guards,
        event.vertex: guard.copyWith(
          rank: GuardRank.values[guard.rank.index + 1],
          actedTurn: s.turnSerial,
        ),
      },
    );
  } else if (event is MoveGuard) {
    MatchEngine._require(
      MatchEngine.legalMoveGuard(s, event.from, event.to),
      'Guard movement is not legal.',
    );
    final pushed = s.guards[event.to];
    if (s.events.length >= s.guardRulesFromEvent) {
      final choices = pushed == null
          ? const <int>[]
          : MatchEngine.retreatChoices(s, event.from, event.to);
      // With a choice of junctions, the pushed Guard's owner picks one.
      s = choices.length > 1
          ? s.copyWith(
              tactical: TacticalWindow(
                s.events.length,
                TacticalKind.retreat,
                s.active,
                [pushed!.owner],
                guardMove: event,
              ),
            )
          : MatchEngine._pushGuard(s, event, choices.firstOrNull);
    } else {
      final moving = s.guards[event.from]!;
      final guards = Map<int, GuardPiece>.of(s.guards)..remove(event.from);
      final displaced = guards.remove(event.to);
      if (displaced != null) {
        // Search the defender's road network, nearest junction first.
        // Friendly structures are passable but cannot hold a Guard.
        final visited = <int>{event.to, event.from};
        var frontier = [event.to];
        while (frontier.isNotEmpty) {
          final nextFrontier = <int>[];
          final choices = <int>[];
          for (final vertex in frontier) {
            for (final id in s.topology.vertices[vertex].edges) {
              if (s.roads[id] != displaced.owner) continue;
              final edge = s.topology.edges[id];
              final next = edge.a == vertex ? edge.b : edge.a;
              if (!visited.add(next) || guards.containsKey(next)) continue;
              final site = s.sites[next];
              if (site == null) {
                // A retreat must not land on the attacker's road network, or
                // the displaced Guard would immediately cut that route again
                // (and an equal-rank Guard could never be pushed off).
                if (s.topology.vertices[next].edges.any(
                  (e) => s.roads[e] == moving.owner,
                )) {
                  nextFrontier.add(next);
                } else {
                  choices.add(next);
                }
              } else if (site.owner == displaced.owner) {
                nextFrontier.add(next);
              }
            }
          }
          if (choices.isNotEmpty) {
            choices.sort();
            guards[choices.first] = displaced.copyWith(active: false);
            break;
          }
          frontier = nextFrontier;
        }
      }
      guards[event.to] = moving.copyWith(actedTurn: s.turnSerial);
      s = MatchEngine._recalculateRoads(s.copyWith(guards: guards));
    }
  } else if (event is ResolveInvasion) {
    MatchEngine._require(
      s.phase == MatchPhase.invasion,
      'No Invasion to resolve.',
    );
    s = MatchEngine._resolveInvasion(s);
    s = MatchEngine._recalculateRoads(s);
  } else if (event is RollDice) {
    MatchEngine._require(
      s.phase == MatchPhase.roll,
      'You can roll only once at turn start.',
    );
    final expected = MatchEngine.expectedDice(s);
    MatchEngine._require(
      event.first == expected.$1 && event.second == expected.$2,
      'Dice must match the saved seed and roll index.',
    );
    final value = event.first + event.second;
    s = s.copyWith(
      clearRiggedRoll: true,
      dice: value,
      rollCount: s.rollCount + 1,
      phase: value == 7 ? MatchPhase.bandit : MatchPhase.actions,
      parallelDiscards: event.parallelDiscards,
    );
    if (value != 7) {
      s = MatchEngine._produce(s, value);
    } else {
      final discards = MatchEngine.discardsOnSeven(s);
      s =
          (event.chooseDiscards
                  ? s.copyWith(pendingDiscards: discards)
                  : MatchEngine._discardOnSeven(s))
              .copyWith(
                lastSevenDiscarders: s.balance.discardConsecutiveSevenProtection
                    ? discards.keys.toSet()
                    : const {},
                reaverPressure:
                    s.reaverPressure + (s.raidInterval == 3 ? 1 : 0),
              );
    }
    s = MatchEngine._drawStrategy(s);
  } else if (event is MoveBandit) {
    MatchEngine._require(
      s.phase == MatchPhase.bandit,
      'Bandit moves only after seven.',
    );
    MatchEngine._require(
      event.tile >= 0 &&
          event.tile < s.board.tiles.length &&
          event.tile != s.banditTile,
      'Choose another tile.',
    );
    // Legacy background discard: settle the victim's debt before stealing.
    if (s.parallelDiscards &&
        event.victim != null &&
        s.canDiscard(event.victim!)) {
      s = _settleResourceDiscard(
        s,
        event.victim!,
        MatchEngine.suggestedDiscard(s, event.victim!),
      );
    }
    // Historical thefts remain valid when restoring older saved matches.
    final eligible = MatchEngine._banditVictims(
      s,
      event.tile,
      replaying: replaying,
    );
    MatchEngine._require(
      replaying || eligible.isEmpty || event.victim != null,
      'Choose a player to rob.',
    );
    MatchEngine._require(
      event.victim == null || eligible.contains(event.victim),
      'Victim must have built after setup, have goods, and border the selected tile.',
    );
    final autoBlock =
        event.victim == null || s.events.length < s.guardRulesFromEvent
        ? null
        : MatchEngine.autoBlockingGuard(s, event.victim!, event.tile);
    s = switch (true) {
      // A Warden or Champion stops thefts by itself until its last block.
      _ when autoBlock != null => MatchEngine._takeBandit(
        s.copyWith(
          guards: {
            ...s.guards,
            autoBlock: s.guards[autoBlock]!.copyWith(
              blocks: s.guards[autoBlock]!.blocks + 1,
            ),
          },
        ),
        MoveBandit(event.tile),
      ),
      _
          when event.victim != null &&
              (replaying && s.events.length < s.invasionInvitesFromEvent
                  ? !s.reactionsUsed.contains(event.victim!) &&
                        s.guards.values.any(
                          (k) => k.owner == event.victim && k.active,
                        )
                  : MatchEngine.canIntercept(
                      s,
                      event.victim!,
                      tile: event.tile,
                    )) =>
        s.copyWith(
          tactical: TacticalWindow(
            s.events.length,
            TacticalKind.bandit,
            s.active,
            [event.victim!],
            bandit: event,
          ),
        ),
      _ => MatchEngine._takeBandit(s, event),
    };
  } else if (event is BankExchange) {
    MatchEngine._require(s.phase == MatchPhase.actions, 'Trade after rolling.');
    MatchEngine._require(
      event.give != event.receive,
      'Choose different goods.',
    );
    MatchEngine._require(
      event.receive.index < Resource.values.length &&
          event.give.index < Resource.values.length,
      'Unknown goods.',
    );
    MatchEngine._require(
      event.times >= 1 && event.times <= 99,
      'Invalid bundle count.',
    );
    final unitRate = MatchEngine.tradeRate(s, s.active, event.give);
    final rate = unitRate * event.times;
    MatchEngine._require(
      (s.current.stores[event.give] ?? 0) >= rate,
      'Not enough goods.',
    );
    final count = MatchEngine.bankTradeReceipt(s, event.receive);
    final received = count * event.times;
    MatchEngine._require(
      (s.bank[event.receive] ?? 0) >= received,
      'Bank stock exhausted.',
    );
    final stores = Map<Resource, int>.of(s.current.stores);
    final bank = Map<Resource, int>.of(s.bank);
    stores[event.give] = stores[event.give]! - rate;
    stores[event.receive] = (stores[event.receive] ?? 0) + received;
    bank[event.give] = bank[event.give]! + rate;
    bank[event.receive] = bank[event.receive]! - received;
    final players = List<PlayerState>.of(s.players);
    players[s.active] = s.current.copyWith(stores: stores);
    s = s.copyWith(
      players: players,
      bank: bank,
      catchupUsed: {
        ...s.catchupUsed,
        if (unitRate < 4 && s.current.level(StrategyDeck.commerce) < 2)
          s.active,
      },
    );
  } else if (event is ProposeTrade) {
    final original = event.counterOf == null
        ? null
        : s.offers.where((o) => o.id == event.counterOf).firstOrNull;
    final proposer = switch (true) {
      _ when original == null => s.active,
      _ => original.target == -1 ? (event.counterActor ?? -2) : original.target,
    };
    MatchEngine._require(
      original == null ||
          original.proposer == s.active ||
          original.target == s.active ||
          // A standing broadcast may be countered on a recipient's own turn,
          // even when its original proposer is no longer active.
          (original.target == -1 && original.canRespond(proposer)),
      'Cannot counter an unrelated turn.',
    );
    MatchEngine._require(
      s.phase == MatchPhase.actions,
      'Offer during your actions.',
    );
    MatchEngine._require(
      proposer >= 0 &&
          proposer < s.players.length &&
          ((event.target == -1 && original == null) ||
              (event.target >= 0 &&
                  event.target < s.players.length &&
                  event.target != proposer)),
      'Choose another player.',
    );
    MatchEngine._require(
      event.gives.isNotEmpty &&
          (event.wants.isNotEmpty ||
              (event.wantsAny &&
                  event.wantCount > 0 &&
                  event.gives.length < Resource.values.length)) &&
          [...event.gives.values, ...event.wants.values].every((n) => n > 0) &&
          event.gives.keys.every((good) => !event.wants.containsKey(good)),
      'Invalid offer.',
    );
    MatchEngine._require(
      s.offers.every((o) => o.proposer != proposer),
      'One standing offer per player.',
    );
    MatchEngine._require(
      !s.pendingDiscards.containsKey(proposer),
      'Discard before countering.',
    );
    var counter = false;
    if (event.counterOf case final int id) {
      final originals = s.offers
          .where(
            (o) =>
                o.id == id &&
                o.canRespond(proposer) &&
                o.proposer == event.target,
          )
          .toList();
      MatchEngine._require(originals.length == 1, 'Cannot counter this offer.');
      s = s.copyWith(offers: s.offers.where((o) => o.id != id).toList());
      counter = true;
    }
    MatchEngine._require(
      canPayTrade(s.players[proposer].stores, event.gives),
      'You need the offered goods to propose a trade.',
    );
    // Offers are non-binding: no goods leave either hand until accepted.
    s = s.copyWith(
      offers: [
        ...s.offers,
        TradeProposal(
          s.events.length,
          proposer,
          event.target,
          event.give,
          event.giveCount,
          event.want,
          event.wantCount,
          isCounter: counter,
          giveBundle: event.giveBundle == null
              ? null
              : Map.unmodifiable(event.gives),
          wantBundle: event.wantBundle == null
              ? null
              : Map.unmodifiable(event.wants),
        ),
      ],
    );
  } else if (event is RespondTrade) {
    MatchEngine._require(
      s.phase == MatchPhase.actions &&
          (s.active == event.player ||
              s.offers.any(
                (o) =>
                    o.canRespond(event.player) &&
                    o.proposer == s.active &&
                    (event.offerId == null || o.id == event.offerId),
              )),
      'Answer offers on your turn or reply to the active proposer.',
    );
    final choices = s.offers
        .where(
          (o) =>
              o.canRespond(event.player) &&
              (event.offerId == null || o.id == event.offerId),
        )
        .toList();
    MatchEngine._require(
      choices.isNotEmpty,
      'Offer expired or was already answered.',
    );
    final offer = choices.first;
    if (event.accept) {
      MatchEngine._require(
        !s.pendingDiscards.containsKey(event.player) &&
            !s.pendingDiscards.containsKey(offer.proposer),
        'Discard before trading.',
      );
      MatchEngine._require(
        !offer.wantsAny,
        'Choose specific goods in a counteroffer first.',
      );
      final seller = s.players[event.player];
      MatchEngine._require(
        canPayTrade(seller.stores, offer.wants),
        'Requested goods are no longer available. Decline instead.',
      );
      final buyers = s.players.toList();
      final proposer = buyers[offer.proposer];
      MatchEngine._require(
        canPayTrade(proposer.stores, offer.gives),
        'The proposer no longer has the offered goods. Decline instead.',
      );
      final from = Map<Resource, int>.of(seller.stores);
      final to = Map<Resource, int>.of(proposer.stores);
      for (final e in offer.wants.entries) {
        from[e.key] = (from[e.key] ?? 0) - e.value;
        to[e.key] = (to[e.key] ?? 0) + e.value;
      }
      for (final e in offer.gives.entries) {
        to[e.key] = (to[e.key] ?? 0) - e.value;
        from[e.key] = (from[e.key] ?? 0) + e.value;
      }
      buyers[event.player] = seller.copyWith(stores: from);
      buyers[offer.proposer] = proposer.copyWith(stores: to);
      s = s.copyWith(players: buyers);
    }
    if (!event.accept &&
        offer.target == -1 &&
        offer.declinedBy.length + 2 < s.players.length) {
      s = s.copyWith(
        offers: [
          for (final existing in s.offers)
            if (existing.id == offer.id)
              TradeProposal(
                existing.id,
                existing.proposer,
                existing.target,
                existing.give,
                existing.giveCount,
                existing.want,
                existing.wantCount,
                isCounter: existing.isCounter,
                giveBundle: existing.giveBundle,
                wantBundle: existing.wantBundle,
                declinedBy: {...existing.declinedBy, event.player},
              )
            else
              existing,
        ],
      );
    } else {
      s = s.copyWith(offers: s.offers.where((o) => o.id != offer.id).toList());
    }
  } else if (event is WithdrawTrade) {
    MatchEngine._require(
      s.phase == MatchPhase.actions,
      'Withdraw on your turn.',
    );
    final matches = s.offers
        .where((o) => o.id == event.offerId && o.proposer == s.active)
        .toList();
    MatchEngine._require(matches.length == 1, 'Not your outstanding offer.');
    s = s.copyWith(
      offers: s.offers.where((o) => o.id != event.offerId).toList(),
    );
  } else if (event is PlayStrategyCard) {
    final validated = MatchEngine._playStrategyCard(s, event);
    final power = s.current.cards[event.handIndex].definition.power;
    final target = switch (true) {
      _
          when (power == CardPower.seizeGood ||
              StrategyCards.isOffensive(power)) =>
        event.target,
      _ when power == CardPower.exhaust || power == CardPower.turncoat =>
        s.guards[event.vertex]?.owner,
      _ => null,
    };
    s = target != null && MatchEngine.counterCards(s, target, event).isNotEmpty
        ? s.copyWith(
            tactical: TacticalWindow(
              s.events.length,
              TacticalKind.governance,
              s.active,
              [target],
              card: event,
            ),
          )
        : validated;
  } else if (event is DiscardStrategyCard) {
    MatchEngine._require(
      s.phase == MatchPhase.actions,
      'Discard after rolling.',
    );
    MatchEngine._require(
      event.handIndex >= 0 && event.handIndex < s.current.cards.length,
      'Unknown card.',
    );
    s = MatchEngine._consumeCard(s, event.handIndex);
  } else if (event is EndTurn) {
    MatchEngine._require(
      s.phase == MatchPhase.actions,
      'Roll and resolve Bandit first.',
    );
    if (s.parallelDiscards) {
      for (final seat in s.pendingDiscards.keys.toList()) {
        s = _settleResourceDiscard(
          s,
          seat,
          MatchEngine.suggestedDiscard(s, seat),
        );
      }
    }
    final next =
        s.turnOrder[(s.turnOrder.indexOf(s.active) + 1) % s.players.length];
    // Offers last only for the turn they were made in. Older logs kept them
    // until their proposer's next turn.
    s = s.copyWith(
      offers: event.expiresOffers
          ? const []
          : s.offers.where((o) => o.proposer != next).toList(),
    );
    final newRound = s.round + (next == s.turnOrder.first ? 1 : 0);
    final pressure = s.reaverPressure + (next == s.turnOrder.first ? 1 : 0);
    s = s.copyWith(
      active: next,
      round: newRound,
      turnSerial: s.turnSerial + 1,
      reaverPressure: pressure,
      phase: next == s.turnOrder.first && pressure >= s.raidInterval
          ? MatchPhase.invasion
          : MatchPhase.roll,
      clearDice: true,
      reactionsUsed: next == s.turnOrder.first ? {} : s.reactionsUsed,
      catchupUsed: next == s.turnOrder.first ? {} : s.catchupUsed,
      reliefUsed: next == s.turnOrder.first && (newRound - 1) % 3 == 0
          ? {}
          : s.reliefUsed,
    );
    final aidCap = s.balance.raidAidCap;
    if (s.phase == MatchPhase.invasion &&
        (aidCap == 0 ||
            MatchEngine.invasionStrength(s) - MatchEngine.defenceStrength(s) <=
                aidCap) &&
        (s.events.length < s.raidPledgeFixFromEvent ||
            MatchEngine.defenceStrength(s) + s.invasionAid <
                MatchEngine.invasionStrength(s))) {
      // Include the current/human seat. No resources? They may pass.
      // Preserve the original response order for imported replay events.
      final inclusive = s.events.length >= s.invasionInvitesFromEvent;
      final responders = [
        for (
          var offset = inclusive ? 0 : 1;
          offset < s.players.length;
          offset++
        )
          if (inclusive ||
              MatchEngine.canAid(s, (s.active + offset) % s.players.length))
            (s.active + offset) % s.players.length,
      ];
      if (responders.isNotEmpty) {
        s = s.copyWith(
          tactical: TacticalWindow(
            s.events.length,
            TacticalKind.invasion,
            s.active,
            responders,
          ),
        );
      }
    }
  }
  // Legacy background discard: an attack that changed a pending player's hand
  // settled their debt immediately.
  if (s.parallelDiscards && event is! RollDice && event is! DiscardResources) {
    for (final seat in s.pendingDiscards.keys.toList()) {
      if (Resource.values.any(
            (r) => s.players[seat].stores[r] != state.players[seat].stores[r],
          ) ||
          MatchEngine.winner(s) != null) {
        s = _settleResourceDiscard(
          s,
          seat,
          MatchEngine.suggestedDiscard(s, seat),
        );
      }
    }
  }
  if (MatchEngine.winner(s) != null) s = s.copyWith(phase: MatchPhase.finished);
  return s.copyWith(events: [...s.events, event]);
}

MatchState _settleResourceDiscard(
  MatchState s,
  int seat,
  Map<Resource, int> goods,
) {
  final hand = Map<Resource, int>.of(s.players[seat].stores);
  final bank = Map<Resource, int>.of(s.bank);
  for (final entry in goods.entries) {
    MatchEngine._require(
      entry.value >= 0 && entry.value <= (hand[entry.key] ?? 0),
      'Invalid discard quantity.',
    );
    hand[entry.key] = (hand[entry.key] ?? 0) - entry.value;
    bank[entry.key] = (bank[entry.key] ?? 0) + entry.value;
  }
  final players = List<PlayerState>.of(s.players);
  players[seat] = players[seat].copyWith(stores: hand);
  return s.copyWith(
    players: players,
    bank: bank,
    pendingDiscards: {...s.pendingDiscards}..remove(seat),
  );
}
