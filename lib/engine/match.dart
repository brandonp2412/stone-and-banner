import 'dart:convert';
import 'dart:math' as math;

import 'advanced.dart';
import 'balance.dart';
import 'board.dart';
import 'cards.dart';
import 'game.dart';

part 'match_events.dart';
part 'match_state.dart';
part 'match_replay.dart';
part 'match_reducer.dart';

/// Pure reducer: every state change is one validated event. Replay uses the
/// identical reducer, including seeded dice and Bandit theft selection.
class MatchEngine {
  static const bankSupply = 19;
  static const roadLimit = 15;
  static const roadCost = {Resource.wood: 1, Resource.brick: 1};
  static Map<Resource, int> effectiveRoadCost(MatchState s, {int? seat}) =>
      s.players[seat ?? s.active].level(StrategyDeck.innovation) >=
          s.balance.stoneworksTier
      ? {Resource.wood: 1}
      : roadCost;
  static const villageCost = {
    Resource.wood: 1,
    Resource.brick: 1,
    Resource.wheat: 1,
    Resource.wool: 1,
  };
  static const townCost = {Resource.wheat: 2, Resource.ore: 3};
  static const capitalCost = {
    Resource.wheat: 2,
    Resource.ore: 2,
    Resource.paper: 1,
    Resource.cloth: 1,
    Resource.coin: 1,
  };
  static const fortCost = {Resource.brick: 2, Resource.coin: 1};
  static const recruitCost = {Resource.wool: 1, Resource.ore: 1};
  static const activateCost = {Resource.wheat: 1};
  static const rebuildCost = {Resource.wheat: 1, Resource.ore: 2};

  static void _require(bool condition, String reason) {
    if (!condition) throw StateError(reason);
  }

  static MatchState newGame(
    List<String> names,
    int seed, {
    int? boardSeed,
    MatchBalance balance = MatchBalance.baseline,
    int invasionInvitesFromEvent = 0,
    int raidPledgeFixFromEvent = 0,
    int raidTieCardsFromEvent = 0,
    int knightIsolationFromEvent = 0,
    int weightedRaidsFromEvent = 0,
    int guardRulesFromEvent = 0,
    int cardDeckVersion = 1,
    int raidInterval = 6,
    List<int>? turnOrder,
  }) {
    _require(names.length >= 3 && names.length <= 6, 'Choose 3–6 players.');
    _require(
      names.every((n) => n.trim().isNotEmpty) &&
          names.toSet().length == names.length,
      'Use distinct player names.',
    );
    final order = turnOrder ?? List.generate(names.length, (i) => i);
    _require(
      order.length == names.length &&
          order.toSet().length == names.length &&
          order.every((seat) => seat >= 0 && seat < names.length),
      'Invalid player order.',
    );
    final board = BoardGenerator.generate(boardSeed ?? seed);
    return MatchState(
      seed: seed,
      cardDeckVersion: cardDeckVersion,
      balance: balance,
      raidInterval: raidInterval,
      invasionInvitesFromEvent: invasionInvitesFromEvent,
      raidPledgeFixFromEvent: raidPledgeFixFromEvent,
      raidTieCardsFromEvent: raidTieCardsFromEvent,
      knightIsolationFromEvent: knightIsolationFromEvent,
      weightedRaidsFromEvent: weightedRaidsFromEvent,
      guardRulesFromEvent: guardRulesFromEvent,
      board: board,
      topology: BoardTopology(board),
      players: [for (final n in names) PlayerState(id: n)],
      turnOrder: order,
      active: order.first,
      bank: {for (final r in Resource.values) r: bankSupply},
      drawPiles: {
        for (final track in StrategyDeck.values)
          track: _shuffle(
            List.generate(
              StrategyCards.deckForVersion(track, cardDeckVersion).length,
              (i) => i,
            ),
            seed ^ ((track.index + 1) * 0x9e3779b9),
          ),
      },
      discardPiles: {for (final track in StrategyDeck.values) track: <int>[]},
      banditTile: board.tiles.indexWhere((tile) => tile.land == Land.barren),
    );
  }

  static MatchState replay(
    List<String> names,
    int seed,
    Iterable<MatchEvent> events, {
    int? boardSeed,
    MatchBalance balance = MatchBalance.baseline,
    int invasionInvitesFromEvent = 0,
    int raidPledgeFixFromEvent = 0,
    int raidTieCardsFromEvent = 0,
    int knightIsolationFromEvent = 0,
    int weightedRaidsFromEvent = 0,
    int guardRulesFromEvent = 0,
    int cardDeckVersion = 1,
    int raidInterval = 6,
    List<int>? turnOrder,
  }) {
    var state = newGame(
      names,
      seed,
      boardSeed: boardSeed,
      balance: balance,
      invasionInvitesFromEvent: invasionInvitesFromEvent,
      raidPledgeFixFromEvent: raidPledgeFixFromEvent,
      raidTieCardsFromEvent: raidTieCardsFromEvent,
      knightIsolationFromEvent: knightIsolationFromEvent,
      weightedRaidsFromEvent: weightedRaidsFromEvent,
      guardRulesFromEvent: guardRulesFromEvent,
      cardDeckVersion: cardDeckVersion,
      raidInterval: raidInterval,
      turnOrder: turnOrder,
    );
    for (final event in events) {
      state = _apply(state, event, replaying: true);
    }
    return state;
  }

  static String exportReplay(MatchState s) => _exportReplay(s);

  static MatchState importReplay(String json) => _importReplay(json);

  static String snapshot(MatchState s) => _snapshot(s);

  /// Fresh snapshot structure for room projection. The private replay is
  /// deliberately not visited; RoomProtocol adds a redacted, bounded tail.
  /// This still contains private fields until RoomProtocol redacts them.
  static Map<String, dynamic> roomSnapshotData(MatchState s) =>
      _snapshotData(s, includeEvents: false);

  static int score(MatchState s, int player) =>
      _scoreWithoutCrownRoad(s, s.players[player]) +
      (s.crownRoadHolder == player ? 2 : 0);

  static int _scoreWithoutCrownRoad(MatchState s, PlayerState player) =>
      GameEngine.score(player) +
      (s.balance.reworkedRealmRewards &&
              player.level(StrategyDeck.commerce) >= 5
          ? 1
          : 0) +
      (s.balance.realmRebalance
          ? [
              StrategyDeck.innovation,
              StrategyDeck.governance,
            ].where((track) => player.level(track) >= 5).length
          : 0);

  static int? winner(MatchState s) {
    for (var i = 0; i < s.players.length; i++) {
      if (score(s, i) >= s.balance.renownTarget) return i;
    }
    return null;
  }

  static int tradeRate(MatchState s, int player, [Resource? give]) {
    var dockRate = 4;
    for (final dock in s.topology.docks) {
      if (s.sites[dock.edge.a]?.owner != player &&
          s.sites[dock.edge.b]?.owner != player) {
        continue;
      }
      final rate = switch (true) {
        _ when dock.resource == null => 3,
        _ => give == dock.resource ? 2 : 4,
      };
      if (rate < dockRate) dockRate = rate;
    }
    final commerce = s.players[player].level(StrategyDeck.commerce);
    if (commerce >= 4) {
      return dockRate < s.balance.guildRate ? dockRate : s.balance.guildRate;
    }
    if (commerce >= 2) {
      return dockRate < s.balance.marketRate ? dockRate : s.balance.marketRate;
    }
    if (!s.catchupUsed.contains(player) && s.balance.catchupRate < dockRate) {
      final threshold = score(s, player) + 3;
      for (var i = 0; i < s.players.length; i++) {
        if (i != player && score(s, i) >= threshold) {
          return s.balance.catchupRate;
        }
      }
    }
    return dockRate;
  }

  static int bankTradeReceipt(MatchState s, Resource receive) {
    final commerce = s.current.level(StrategyDeck.commerce);
    if (commerce >= 5 && !s.balance.reworkedRealmRewards) {
      return s.balance.bazaarGoods;
    }
    final bonusCommodity = s.balance.reworkedRealmRewards
        ? StrategyDeck.values.any((track) => track.commodity == receive)
        : receive == Resource.cloth;
    return commerce >= 3 && bonusCommodity ? 2 : 1;
  }

  static bool affordable(MatchState s, Map<Resource, int> cost, [int? player]) {
    final goods = s.players[player ?? s.active].stores;
    return cost.entries.every((e) => (goods[e.key] ?? 0) >= e.value);
  }

  static bool legalVillage(MatchState s, int vertex) {
    if (vertex < 0 ||
        vertex >= s.topology.vertices.length ||
        s.sites.containsKey(vertex) ||
        s.guards.containsKey(vertex)) {
      return false;
    }
    if (s.topology.neighbours(vertex).any(s.sites.containsKey)) return false;
    if (s.phase == MatchPhase.setupVillage) return true;
    if (s.phase != MatchPhase.actions || !affordable(s, villageCost)) {
      return false;
    }
    return s.topology.vertices[vertex].edges.any(
          (e) => s.roads[e] == s.active,
        ) &&
        _notIsolatedByOpponent(s, vertex);
  }

  // Hostile guards and structures cut access to connected stretches of road.
  // Existing roads are retained, and another owned settlement or alternate
  // route on the far side keeps that stretch available for construction.
  static bool _notIsolatedByOpponent(MatchState s, int vertex) {
    if (s.events.length < s.knightIsolationFromEvent ||
        (!s.guards.values.any((guard) => guard.owner != s.active) &&
            !s.sites.values.any((site) => site.owner != s.active))) {
      return true;
    }
    bool reachesSite({required bool blockOpponents}) {
      final visited = <int>{};
      final pending = [vertex];
      while (pending.isNotEmpty) {
        final current = pending.removeLast();
        if (!visited.add(current)) continue;
        if (s.sites[current] case final Site site) {
          if (site.owner == s.active) return true;
          if (blockOpponents) continue;
        }
        if (blockOpponents &&
            s.guards[current] != null &&
            s.guards[current]!.owner != s.active) {
          continue;
        }
        for (final id in s.topology.vertices[current].edges) {
          if (s.roads[id] != s.active) continue;
          final edge = s.topology.edges[id];
          pending.add(edge.a == current ? edge.b : edge.a);
        }
      }
      return false;
    }

    return reachesSite(blockOpponents: true) ||
        !reachesSite(blockOpponents: false);
  }

  static bool legalRoad(MatchState s, int edge) {
    if (edge < 0 ||
        edge >= s.topology.edges.length ||
        s.roads.containsKey(edge) ||
        !_canBuildRoad(s)) {
      return false;
    }
    final e = s.topology.edges[edge];
    if (s.phase == MatchPhase.setupRoad) {
      return e.a == s.pendingVillage || e.b == s.pendingVillage;
    }
    return _canExtendRoadAt(s, e.a) || _canExtendRoadAt(s, e.b);
  }

  static bool _canBuildRoad(MatchState s) =>
      (s.phase == MatchPhase.setupRoad ||
          (s.phase == MatchPhase.actions &&
              affordable(s, effectiveRoadCost(s)))) &&
      s.roads.values.where((p) => p == s.active).length < roadLimit;

  static bool _canExtendRoadAt(MatchState s, int vertex) {
    final guard = s.guards[vertex];
    if (s.events.length >= s.invasionInvitesFromEvent &&
        guard != null &&
        guard.owner != s.active) {
      return false;
    }
    if (s.sites[vertex] case final Site site) return site.owner == s.active;
    return s.topology.vertices[vertex].edges.any(
          (other) => s.roads[other] == s.active,
        ) &&
        _notIsolatedByOpponent(s, vertex);
  }

  static bool legalUpgrade(MatchState s, int vertex) {
    if (s.phase != MatchPhase.actions) return false;
    final site = s.sites[vertex];
    if (site == null ||
        site.owner != s.active ||
        site.structure == Structure.capital) {
      return false;
    }
    return affordable(s, switch (true) {
      _ when site.structure == Structure.village =>
        (s.reaverScars.contains(vertex) ? rebuildCost : townCost),
      _ => capitalCost,
    });
  }

  static Map<Resource, int> developmentCost(
    MatchState s,
    StrategyDeck track,
    int level,
  ) {
    final cost = Map<Resource, int>.of(track.costFor(level));
    if (track == StrategyDeck.innovation && level == 2) {
      if (s.balance.innovationTier2Paper == 0) {
        cost.remove(Resource.paper);
      } else {
        cost[Resource.paper] = s.balance.innovationTier2Paper;
      }
    }
    return cost;
  }

  static Iterable<HexTile> developmentHexes(
    MatchState s,
    StrategyDeck track,
    int seat,
  ) sync* {
    for (var tile = 0; tile < s.board.tiles.length; tile++) {
      final hex = s.board.tiles[tile];
      if (hex.land == track.sourceLand &&
          s.topology.tileVertices[tile].any((vertex) {
            final site = s.sites[vertex];
            return site != null &&
                site.owner == seat &&
                site.structure != Structure.village;
          })) {
        yield hex;
      }
    }
  }

  static bool canDevelop(MatchState s, StrategyDeck track) =>
      _canPayForDevelopment(s, track) &&
      developmentHexes(s, track, s.active).isNotEmpty;

  static bool _canPayForDevelopment(MatchState s, StrategyDeck track) {
    final level = s.current.level(track);
    return s.phase == MatchPhase.actions &&
        level < 5 &&
        s.sites.values.any(
          (site) =>
              site.owner == s.active && site.structure != Structure.village,
        ) &&
        affordable(s, developmentCost(s, track, level + 1));
  }

  static bool legalFort(MatchState s, int vertex) =>
      s.phase == MatchPhase.actions &&
      s.sites[vertex]?.owner == s.active &&
      s.sites[vertex]!.structure != Structure.village &&
      !s.fortified.contains(vertex) &&
      affordable(s, fortCost);

  static bool legalRecruit(MatchState s, int vertex) {
    if (s.phase != MatchPhase.actions ||
        vertex < 0 ||
        vertex >= s.topology.vertices.length ||
        s.guards.containsKey(vertex) ||
        s.sites.containsKey(vertex) ||
        s.guards.values.where((k) => k.owner == s.active).length >= 3 ||
        !affordable(
          s,
          s.current.level(StrategyDeck.governance) >= 4
              ? {Resource.wool: 1}
              : recruitCost,
        )) {
      return false;
    }
    return s.topology.vertices[vertex].edges.any((e) => s.roads[e] == s.active);
  }

  static bool legalActivate(MatchState s, int vertex) {
    final guard = s.guards[vertex];
    return s.phase == MatchPhase.actions &&
        guard != null &&
        guard.owner == s.active &&
        !guard.active &&
        guard.actedTurn != s.turnSerial &&
        affordable(s, activationCost(s));
  }

  static Map<Resource, int> activationCost(MatchState s) =>
      s.balance.realmRebalance && s.current.level(StrategyDeck.governance) >= 4
      ? const {}
      : activateCost;

  static Map<Resource, int> promotionCost(GuardRank rank) => switch (rank) {
    GuardRank.sentinel => {Resource.ore: 1, Resource.wool: 1},
    GuardRank.warden => {Resource.ore: 2, Resource.coin: 1},
    GuardRank.champion => {},
  };

  static bool legalPromote(MatchState s, int vertex) {
    final guard = s.guards[vertex];
    return s.phase == MatchPhase.actions &&
        guard != null &&
        guard.owner == s.active &&
        guard.active &&
        guard.rank != GuardRank.champion &&
        guard.actedTurn != s.turnSerial &&
        affordable(s, promotionCost(guard.rank));
  }

  static bool legalMoveGuard(MatchState s, int from, int to) =>
      legalGuardDestinations(s, from).contains(to);

  static List<int> legalGuardDestinations(MatchState s, int from) {
    final guard = s.guards[from];
    if (s.phase != MatchPhase.actions ||
        guard == null ||
        guard.owner != s.active ||
        !guard.active ||
        guard.actedTurn == s.turnSerial) {
      return [];
    }

    final visited = <int>{from};
    final pending = [from];
    final destinations = <int>[];
    while (pending.isNotEmpty) {
      final current = pending.removeLast();
      for (final id in s.topology.vertices[current].edges) {
        if (s.roads[id] != guard.owner) continue;
        final edge = s.topology.edges[id];
        final next = edge.a == current ? edge.b : edge.a;
        if (!visited.add(next)) continue;

        // Rival guards and buildings cut a road off for construction only.
        // A guard still travels the whole of its owner's road network,
        // passing occupied junctions without stopping on them.
        pending.add(next);
        if (s.sites.containsKey(next)) continue;
        final occupant = s.guards[next];
        if (occupant != null) {
          // A weaker rival can be displaced from its junction.
          if (occupant.owner != guard.owner &&
              occupant.rank.strength < guard.rank.strength) {
            destinations.add(next);
          }
          continue;
        }
        destinations.add(next);
      }
    }
    return destinations..sort();
  }

  /// Where a Guard pushed off [to] by the Guard moving from [from] may
  /// retreat, best first: the nearest empty junctions along its own Roads,
  /// passing its owner's buildings and Guards. Junctions on the pusher's
  /// Roads are used only when there is nowhere else, since a Guard there cuts
  /// that route again. Empty when the Guard has nowhere to go.
  static List<int> retreatChoices(MatchState s, int from, int to) {
    final moving = s.guards[from];
    final pushed = s.guards[to];
    if (moving == null || pushed == null) return const [];
    bool onPusherRoad(int v) =>
        s.topology.vertices[v].edges.any((e) => s.roads[e] == moving.owner);
    final visited = <int>{to, from};
    var frontier = [to];
    List<int>? fallback;
    while (frontier.isNotEmpty) {
      final next = <int>[], clear = <int>[], contested = <int>[];
      for (final vertex in frontier) {
        for (final id in s.topology.vertices[vertex].edges) {
          if (s.roads[id] != pushed.owner) continue;
          final edge = s.topology.edges[id];
          final other = edge.a == vertex ? edge.b : edge.a;
          if (!visited.add(other)) continue;
          final site = s.sites[other];
          final guard = s.guards[other];
          if (site != null || guard != null) {
            if ((site == null || site.owner == pushed.owner) &&
                (guard == null || guard.owner == pushed.owner)) {
              next.add(other);
            }
            continue;
          }
          next.add(other);
          (onPusherRoad(other) ? contested : clear).add(other);
        }
      }
      if (clear.isNotEmpty) return _rankRetreats(s, pushed.owner, clear);
      if (contested.isNotEmpty) fallback ??= contested;
      frontier = next;
    }
    return fallback == null
        ? const []
        : _rankRetreats(s, pushed.owner, fallback);
  }

  /// Bots and timeouts take the first: the junction beside the most
  /// production shared with the owner's own buildings, where a Guard can
  /// still stop the Bandit.
  static List<int> _rankRetreats(MatchState s, int owner, List<int> spots) {
    const pips = {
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
    int value(int vertex) {
      var total = 0;
      for (final tile in s.topology.vertices[vertex].tiles) {
        if (s.topology.tileVertices[tile].any(
          (v) => s.sites[v]?.owner == owner,
        )) {
          total += pips[s.board.tiles[tile].productionNumber] ?? 0;
        }
      }
      return total;
    }

    final values = {for (final v in spots) v: value(v)};
    return spots.toList()..sort((a, b) {
      final better = values[b]!.compareTo(values[a]!);
      return better != 0 ? better : a.compareTo(b);
    });
  }

  static MatchState _pushGuard(MatchState s, MoveGuard move, int? retreat) {
    final guards = Map<int, GuardPiece>.of(s.guards);
    final moving = guards.remove(move.from)!;
    final pushed = guards.remove(move.to);
    if (pushed != null && retreat != null) {
      guards[retreat] = pushed.copyWith(active: false);
    }
    guards[move.to] = moving.copyWith(actedTurn: s.turnSerial);
    return _recalculateRoads(s.copyWith(guards: guards));
  }

  /// The victim's Guard on [tile] that stops a theft without asking, if any.
  static int? autoBlockingGuard(MatchState s, int victim, int tile) {
    if (tile < 0 || tile >= s.board.tiles.length) return null;
    int? best;
    for (final v in s.topology.tileVertices[tile]) {
      final guard = s.guards[v];
      if (guard == null ||
          guard.owner != victim ||
          !guard.active ||
          guard.autoBlocksLeft == 0) {
        continue;
      }
      final left = guard.autoBlocksLeft;
      final bestLeft = best == null ? -1 : s.guards[best]!.autoBlocksLeft;
      if (left > bestLeft || (left == bestLeft && v < best!)) best = v;
    }
    return best;
  }

  /// The fleet is as strong as the number of upgraded villages in play.
  /// Pressure determines *when* it attacks, not how hard it hits; a Village
  /// contributes nothing, and repeated invasions do not snowball its strength.
  static int invasionStrength(MatchState s) {
    final towns = s.sites.values
        .where((site) => site.structure != Structure.village)
        .length;
    // The first raid is the introductory difficulty. Subsequent raids need
    // stronger defence; no towns still means there is nothing to raid.
    return switch (true) {
      _ when towns == 0 => 0,
      _ => towns + (s.invasions > 0 ? s.balance.raidBonusAfterFirst : 0),
    };
  }

  /// Each Town or Capital owner's share of the fleet's attention if the
  /// defence fails: Renown squared, so the leader is the likeliest target but
  /// never a certain one. Only public scores are used.
  static Map<int, int> raidWeights(MatchState s) {
    final owners = {
      for (final site in s.sites.values)
        if (site.structure != Structure.village) site.owner,
    }.toList()..sort();
    return {
      for (final owner in owners)
        owner: math.max(1, score(s, owner)) * math.max(1, score(s, owner)),
    };
  }

  /// [raidWeights] as chances from 0 to 1. Empty when nothing can be raided.
  static Map<int, double> raidOdds(MatchState s) {
    final weights = raidWeights(s);
    final total = weights.values.fold<int>(0, (a, b) => a + b);
    return {for (final e in weights.entries) e.key: e.value / total};
  }

  /// Uses the same immutable resolution as the recorded event. Aid may still
  /// change this forecast while a tactical window is open.
  static String invasionForecast(MatchState s) =>
      _resolveInvasion(s, preview: true).lastInvasion;

  static int defenceStrength(MatchState s) =>
      s.guards.values
          .where((k) => k.active)
          .fold<int>(0, (total, k) => total + k.rank.strength) +
      s.fortified.length +
      s.players.where((p) => p.level(StrategyDeck.governance) >= 2).length +
      s.players.where((p) => p.level(StrategyDeck.governance) >= 5).length +
      s.players.where((p) => p.level(StrategyDeck.innovation) >= 5).length;

  static List<int> legalVertices(MatchState s) => [
    for (var v = 0; v < s.topology.vertices.length; v++)
      if (legalVillage(s, v)) v,
  ];

  static List<int> legalEdges(MatchState s) {
    if (!_canBuildRoad(s)) return [];
    final setup = s.phase == MatchPhase.setupRoad;
    final linked = List<bool?>.filled(s.topology.vertices.length, null);
    bool canExtendAt(int vertex) =>
        linked[vertex] ??= _canExtendRoadAt(s, vertex);
    return [
      for (final edge in s.topology.edges)
        if (!s.roads.containsKey(edge.id) &&
            (setup
                ? edge.a == s.pendingVillage || edge.b == s.pendingVillage
                : canExtendAt(edge.a) || canExtendAt(edge.b)))
          edge.id,
    ];
  }

  static List<int> legalUpgrades(MatchState s) => [
    for (final v in s.sites.keys)
      if (legalUpgrade(s, v)) v,
  ];

  static int _random(int seed) {
    var x = seed & 0xffffffff;
    if (x == 0) x = 0x6d2b79f5;
    x ^= (x << 13) & 0xffffffff;
    x ^= x >> 17;
    x ^= (x << 5) & 0xffffffff;
    return x & 0xffffffff;
  }

  static List<int> _shuffle(List<int> source, int seed) {
    final cards = List<int>.of(source);
    var cursor = seed;
    for (var i = cards.length - 1; i > 0; i--) {
      cursor = _random(cursor ^ (i * 0x85ebca6b));
      final j = cursor % (i + 1);
      final swap = cards[i];
      cards[i] = cards[j];
      cards[j] = swap;
    }
    return cards;
  }

  /// The saved roll index determines two independent virtual dice: a six-face
  /// event die (faces 1–3 offer tracks) and a five-face tier check.
  static (int, int) strategyRoll(MatchState s) {
    final serial = s.rollCount;
    final event = _random(s.seed ^ 0x17be4d2f ^ (serial * 0x6c8e9cf5));
    final tier = _random(s.seed ^ 0x4a1cefe3 ^ (serial * 0x72f4b619));
    return (event % 6 + 1, tier % 5 + 1);
  }

  static MatchState _drawStrategy(MatchState s) {
    final (event, tier) = strategyRoll(s);
    if (event > 3) {
      return s.copyWith(
        lastCardEvent: 'Event die $event: calm skies (tier $tier).',
      );
    }
    final track = StrategyDeck.values[event - 1];
    var draws = 0;
    // Rotate the queue with the roller so an exhausted pile never privileges
    // a fixed seat index.
    for (var offset = 0; offset < s.players.length; offset++) {
      final seat = (s.active + offset) % s.players.length;
      if (s.players[seat].level(track) < tier) continue;
      final next = _dealStrategyCard(
        s,
        seat,
        track,
        s.seed ^ (s.rollCount * 0x51ed270b) ^ track.index,
      );
      if (!identical(next, s)) draws++;
      s = next;
    }
    return s.copyWith(
      lastCardEvent:
          '${track.name} · event $event · tier $tier: $draws eligible draw(s).',
    );
  }

  static MatchState _dealStrategyCard(
    MatchState s,
    int seat,
    StrategyDeck track,
    int shuffleSeed,
  ) {
    final player = s.players[seat];
    if (player.cards.length >= StrategyCards.handLimit) return s;
    var pile = List<int>.of(s.drawPiles[track] ?? []);
    final discards = s.discardPiles[track] ?? [];
    final recycle = pile.isEmpty && discards.isNotEmpty;
    if (recycle) pile = _shuffle(discards, shuffleSeed);
    if (pile.isEmpty) return s;

    final index = pile.removeLast();
    final players = List<PlayerState>.of(s.players);
    players[seat] = player.copyWith(
      cards: [
        ...player.cards,
        HeldCard(track, index, deckVersion: s.cardDeckVersion),
      ],
    );
    return s.copyWith(
      players: players,
      drawPiles: {...s.drawPiles, track: pile},
      discardPiles: {...s.discardPiles, track: recycle ? <int>[] : discards},
    );
  }

  static bool _cardRoadLegal(MatchState s, int id) {
    if (s.roads.containsKey(id) ||
        s.roads.values.where((p) => p == s.active).length >= roadLimit) {
      return false;
    }
    final edge = s.topology.edges[id];
    bool linked(int vertex) {
      if (s.events.length >= s.invasionInvitesFromEvent) {
        if (s.guards[vertex] case final GuardPiece guard) {
          if (guard.owner != s.active) return false;
        }
      }
      if (s.sites[vertex] case final Site site) return site.owner == s.active;
      return s.topology.vertices[vertex].edges.any(
            (e) => s.roads[e] == s.active,
          ) &&
          _notIsolatedByOpponent(s, vertex);
    }

    return linked(edge.a) || linked(edge.b);
  }

  // Active rival guards on a junction or its neighbouring junctions and
  // fortifications protect the site. Roads inherit protection at either end.
  static bool _protectedAgainstCard(MatchState s, int vertex, int owner) =>
      (s.sites[vertex]?.owner == owner && s.fortified.contains(vertex)) ||
      [
        vertex,
        ...s.topology.neighbours(vertex),
      ].any((v) => s.guards[v]?.owner == owner && s.guards[v]!.active);

  /// The first round in which an offensive card can be played.
  static int offensiveEarliestRound(CardPower power) => switch (power) {
    CardPower.sabotageRoad => 5,
    CardPower.razeVillage => 8,
    CardPower.annex => 12,
    CardPower.siege => 15,
    _ => 0,
  };

  static bool _offensiveAvailable(
    MatchState s,
    CardPower power, {
    bool resolving = false,
  }) {
    return s.round >= offensiveEarliestRound(power) &&
        affordable(s, StrategyCards.offensiveCost(power)) &&
        (resolving ||
            !s.events.reversed
                .takeWhile((e) => e is! RollDice && e is! EndTurn)
                .whereType<PlayStrategyCard>()
                .any((e) => e.target != null && e.vertex != null));
  }

  /// UI presents these exact options; the reducer revalidates every event.
  /// Empty options never block End Turn or the explicit discard action.
  static List<PlayStrategyCard> legalCardPlays(
    MatchState s,
    int handIndex, {
    bool resolving = false,
  }) {
    if (handIndex < 0 || handIndex >= s.current.cards.length) return [];
    final card = s.current.cards[handIndex].definition;
    // Loaded Dice is the one card played before the roll, and only then.
    final beforeRoll = card.power == CardPower.setRoll;
    if (s.phase != (beforeRoll ? MatchPhase.roll : MatchPhase.actions) ||
        (beforeRoll && (s.tactical != null || s.riggedRoll != null))) {
      return [];
    }
    final choices = <PlayStrategyCard>[];
    void add({
      int? vertex,
      int? tile,
      int? target,
      Resource? give,
      Resource? receive,
      int? otherTile,
      int? roll,
    }) {
      choices.add(
        PlayStrategyCard(
          handIndex,
          vertex: vertex,
          tile: tile,
          target: target,
          give: give,
          receive: receive,
          otherTile: otherTile,
          roll: roll,
        ),
      );
    }

    switch (card.power) {
      case CardPower.sabotageRoad:
        if (!_offensiveAvailable(s, card.power, resolving: resolving)) break;
        for (final entry in s.roads.entries) {
          final owner = entry.value;
          if (owner == s.active ||
              s.roads.values.where((seat) => seat == owner).length <= 2) {
            continue;
          }
          final edge = s.topology.edges[entry.key];
          if ([edge.a, edge.b].any(
            (v) =>
                _protectedAgainstCard(s, v, owner) ||
                (s.guards[v]?.owner == owner &&
                    !s.topology.vertices[v].edges.any(
                      (e) => e != entry.key && s.roads[e] == owner,
                    )),
          )) {
            continue;
          }
          add(vertex: entry.key, target: owner);
        }
      case CardPower.razeVillage:
      case CardPower.siege:
      case CardPower.annex:
        if (!_offensiveAvailable(s, card.power, resolving: resolving)) break;
        for (final entry in s.sites.entries) {
          final v = entry.key;
          final site = entry.value;
          if (site.owner == s.active ||
              s.sites.values
                      .where((other) => other.owner == site.owner)
                      .length <=
                  2 ||
              _protectedAgainstCard(s, v, site.owner) ||
              s.guards.containsKey(v)) {
            continue;
          }
          if (card.power == CardPower.razeVillage &&
              site.structure != Structure.village) {
            continue;
          }
          if (card.power == CardPower.siege &&
              site.structure == Structure.village) {
            continue;
          }
          if (card.power == CardPower.annex &&
              (site.structure == Structure.capital ||
                  ![v, ...s.topology.neighbours(v)].any(
                    (junction) => s.topology.vertices[junction].edges.any(
                      (e) => s.roads[e] == s.active,
                    ),
                  ))) {
            continue;
          }
          add(vertex: v, target: site.owner);
        }
      case CardPower.fixedGoods:
        if (card.goods.entries.every((e) => (s.bank[e.key] ?? 0) >= e.value)) {
          add();
        }
      case CardPower.chooseBasic:
      case CardPower.chooseCommodity:
        final goods = card.power == CardPower.chooseBasic
            ? Resource.values.take(5)
            : Resource.values.skip(5);
        for (final good in goods) {
          if ((s.bank[good] ?? 0) >= card.amount) add(receive: good);
        }
      case CardPower.freeRoad:
        for (var edge = 0; edge < s.topology.edges.length; edge++) {
          if (_cardRoadLegal(s, edge)) add(vertex: edge);
        }
      case CardPower.freeFort:
        for (final vertex in (s.sites.keys.toList()..sort())) {
          final site = s.sites[vertex]!;
          if (site.owner == s.active &&
              site.structure != Structure.village &&
              !s.fortified.contains(vertex)) {
            add(vertex: vertex);
          }
        }
      case CardPower.swap:
      case CardPower.portSwap:
      case CardPower.leverageSwap:
        final giveCount = card.power == CardPower.leverageSwap ? 2 : 1;
        final receiveCount = card.power == CardPower.portSwap ? 2 : 1;
        for (final from in Resource.values) {
          if ((s.current.stores[from] ?? 0) < giveCount) continue;
          if (card.power == CardPower.portSwap && from.index < 5) continue;
          if (card.power == CardPower.leverageSwap && from.index >= 5) continue;
          for (final to in Resource.values) {
            if (to == from || (s.bank[to] ?? 0) < receiveCount) continue;
            if (card.power == CardPower.portSwap && to.index >= 5) continue;
            if (card.power == CardPower.leverageSwap && to.index < 5) continue;
            add(give: from, receive: to);
          }
        }
      case CardPower.activate:
      case CardPower.promote:
      case CardPower.exhaust:
        for (final vertex in (s.guards.keys.toList()..sort())) {
          final guard = s.guards[vertex]!;
          if (card.power == CardPower.exhaust) {
            if (guard.owner != s.active && guard.active) add(vertex: vertex);
          } else if (guard.owner == s.active &&
              guard.actedTurn != s.turnSerial) {
            if (card.power == CardPower.activate && !guard.active) {
              add(vertex: vertex);
            } else if (card.power == CardPower.promote &&
                guard.active &&
                guard.rank != GuardRank.champion) {
              add(vertex: vertex);
            }
          }
        }
      case CardPower.moveBandit:
        for (var tile = 0; tile < s.board.tiles.length; tile++) {
          if (tile != s.banditTile) add(tile: tile);
        }
      case CardPower.massRaid:
        if (s.players.asMap().entries.any(
          (entry) =>
              entry.key != s.active &&
              entry.value.stores.values.any((amount) => amount > 0),
        )) {
          add();
        }
      case CardPower.massExhaust:
        for (var tile = 0; tile < s.board.tiles.length; tile++) {
          if (s.topology.tileVertices[tile].any(
            (vertex) =>
                s.guards[vertex] != null &&
                s.guards[vertex]!.owner != s.active &&
                s.guards[vertex]!.active,
          )) {
            add(tile: tile);
          }
        }
      case CardPower.seizeGood:
        for (var target = 0; target < s.players.length; target++) {
          if (target == s.active) continue;
          for (final good in Resource.values) {
            if ((s.players[target].stores[good] ?? 0) > 0) {
              add(target: target, receive: good);
            }
          }
        }
      case CardPower.setRoll:
        for (var total = 2; total <= 12; total++) {
          if (total != 7) add(roll: total);
        }
      case CardPower.swapNumbers:
        bool movable(int tile) {
          final number = s.board.tiles[tile].productionNumber;
          return number != null && !StrategyCards.fixedNumbers.contains(number);
        }
        for (var a = 0; a < s.board.tiles.length; a++) {
          if (!movable(a)) continue;
          for (var b = 0; b < s.board.tiles.length; b++) {
            if (b == a ||
                !movable(b) ||
                s.board.tiles[a].productionNumber ==
                    s.board.tiles[b].productionNumber) {
              continue;
            }
            add(tile: a, otherTile: b);
          }
        }
      case CardPower.turncoat:
        if (s.guards.values.where((k) => k.owner == s.active).length >= 3) {
          break;
        }
        for (final vertex in (s.guards.keys.toList()..sort())) {
          final guard = s.guards[vertex]!;
          if (guard.owner != s.active &&
              s.topology.vertices[vertex].edges.any(
                (e) => s.roads[e] == s.active,
              )) {
            add(vertex: vertex, target: guard.owner);
          }
        }
      case CardPower.rallyAll:
        if (s.guards.values.any(
          (k) =>
              k.owner == s.active && !k.active && k.actedTurn != s.turnSerial,
        )) {
          add();
        }
      case CardPower.monopoly:
        // Every basic good is offered, so the choice never reveals what
        // rivals hold.
        for (final good in Resource.values.take(5)) {
          add(receive: good);
        }
    }
    return choices;
  }

  static MatchState _consumeCard(MatchState s, int handIndex) {
    final hand = List<HeldCard>.of(s.current.cards);
    final card = hand.removeAt(handIndex);
    final players = List<PlayerState>.of(s.players);
    players[s.active] = s.current.copyWith(cards: hand);
    return s.copyWith(
      players: players,
      discardPiles: {
        ...s.discardPiles,
        card.track: [...?s.discardPiles[card.track], card.index],
      },
    );
  }

  static MatchState _playStrategyCard(
    MatchState s,
    PlayStrategyCard event, {
    bool resolving = false,
  }) {
    final valid = legalCardPlays(s, event.handIndex, resolving: resolving).any(
      (option) => jsonEncode(option.toJson()) == jsonEncode(event.toJson()),
    );
    _require(valid, 'That Strategy Card or target is not legal.');
    final card = s.current.cards[event.handIndex].definition;
    final bank = Map<Resource, int>.of(s.bank);
    final players = List<PlayerState>.of(s.players);
    final stores = Map<Resource, int>.of(s.current.stores);
    final rewards = <Resource, int>{};
    switch (card.power) {
      case CardPower.sabotageRoad:
      case CardPower.razeVillage:
      case CardPower.siege:
      case CardPower.annex:
        for (final cost in StrategyCards.offensiveCost(card.power).entries) {
          stores[cost.key] = stores[cost.key]! - cost.value;
          bank[cost.key] = bank[cost.key]! + cost.value;
        }
        final v = event.vertex!;
        if (card.power == CardPower.sabotageRoad) {
          s = _recalculateRoads(s.copyWith(roads: {...s.roads}..remove(v)));
        } else {
          final sites = {...s.sites};
          if (card.power == CardPower.annex) {
            sites[v] = Site(s.active, sites[v]!.structure);
          } else {
            sites.remove(v);
          }
          s = _recalculateRoads(
            s.copyWith(
              sites: sites,
              fortified: {...s.fortified}..remove(v),
              reaverScars: {...s.reaverScars}..remove(v),
            ),
          );
        }
      case CardPower.fixedGoods:
        rewards.addAll(card.goods);
      case CardPower.chooseBasic:
      case CardPower.chooseCommodity:
        rewards[event.receive!] = card.amount;
      case CardPower.freeRoad:
        s = _recalculateRoads(
          s.copyWith(
            roads: {...s.roads, event.vertex!: s.active},
            builders: {...s.builders, s.active},
          ),
        );
      case CardPower.freeFort:
        s = s.copyWith(
          fortified: {...s.fortified, event.vertex!},
          builders: {...s.builders, s.active},
        );
      case CardPower.swap:
      case CardPower.portSwap:
      case CardPower.leverageSwap:
        final spent = card.power == CardPower.leverageSwap ? 2 : 1;
        stores[event.give!] = stores[event.give!]! - spent;
        bank[event.give!] = bank[event.give!]! + spent;
        rewards[event.receive!] = card.power == CardPower.portSwap ? 2 : 1;
      case CardPower.activate:
        s = s.copyWith(
          guards: {
            ...s.guards,
            event.vertex!: s.guards[event.vertex]!.copyWith(
              active: true,
              actedTurn: s.turnSerial,
            ),
          },
        );
      case CardPower.promote:
        final guard = s.guards[event.vertex]!;
        s = s.copyWith(
          guards: {
            ...s.guards,
            event.vertex!: guard.copyWith(
              rank: GuardRank.values[guard.rank.index + 1],
              actedTurn: s.turnSerial,
            ),
          },
        );
      case CardPower.exhaust:
        s = s.copyWith(
          guards: {
            ...s.guards,
            event.vertex!: s.guards[event.vertex]!.copyWith(active: false),
          },
        );
      case CardPower.moveBandit:
        s = s.copyWith(banditTile: event.tile!);
      case CardPower.massRaid:
        for (var victimSeat = 0; victimSeat < players.length; victimSeat++) {
          if (victimSeat == s.active) continue;
          final victim = players[victimSeat];
          final available = [
            for (final resource in Resource.values)
              for (var i = 0; i < (victim.stores[resource] ?? 0); i++) resource,
          ];
          if (available.isEmpty) continue;
          final stolen =
              available[_random(
                    s.seed ^ (s.events.length * 31) ^ (victimSeat * 131),
                  ) %
                  available.length];
          final remaining = Map<Resource, int>.of(victim.stores);
          remaining[stolen] = remaining[stolen]! - 1;
          players[victimSeat] = victim.copyWith(stores: remaining);
          stores[stolen] = (stores[stolen] ?? 0) + 1;
        }
      case CardPower.massExhaust:
        final guards = Map<int, GuardPiece>.of(s.guards);
        for (final vertex in s.topology.tileVertices[event.tile!]) {
          final guard = guards[vertex];
          if (guard != null && guard.owner != s.active && guard.active) {
            guards[vertex] = guard.copyWith(active: false);
          }
        }
        s = s.copyWith(guards: guards);
      case CardPower.seizeGood:
        final victim = players[event.target!];
        final lost = Map<Resource, int>.of(victim.stores);
        lost[event.receive!] = lost[event.receive!]! - 1;
        players[event.target!] = victim.copyWith(stores: lost);
        stores[event.receive!] = (stores[event.receive!] ?? 0) + 1;
      case CardPower.setRoll:
        s = s.copyWith(riggedRoll: event.roll!);
      case CardPower.swapNumbers:
        final tiles = s.board.tiles.toList();
        final a = tiles[event.tile!], b = tiles[event.otherTile!];
        tiles[event.tile!] = HexTile(a.position, a.land, b.productionNumber);
        tiles[event.otherTile!] = HexTile(
          b.position,
          b.land,
          a.productionNumber,
        );
        s = s.copyWith(board: Board(s.board.seed, tiles));
      case CardPower.turncoat:
        final guard = s.guards[event.vertex]!;
        s = _recalculateRoads(
          s.copyWith(
            guards: {
              ...s.guards,
              event.vertex!: GuardPiece(
                s.active,
                guard.rank,
                false,
                s.turnSerial,
              ),
            },
          ),
        );
      case CardPower.rallyAll:
        s = s.copyWith(
          guards: {
            for (final entry in s.guards.entries)
              entry.key:
                  entry.value.owner == s.active &&
                      !entry.value.active &&
                      entry.value.actedTurn != s.turnSerial
                  ? entry.value.copyWith(active: true, actedTurn: s.turnSerial)
                  : entry.value,
          },
        );
      case CardPower.monopoly:
        final good = event.receive!;
        for (var seat = 0; seat < players.length; seat++) {
          if (seat == s.active) continue;
          final have = players[seat].stores[good] ?? 0;
          final taken = have < 2 ? have : 2;
          if (taken == 0) continue;
          players[seat] = players[seat].copyWith(
            stores: {...players[seat].stores, good: have - taken},
          );
          stores[good] = (stores[good] ?? 0) + taken;
        }
    }
    for (final reward in rewards.entries) {
      bank[reward.key] = bank[reward.key]! - reward.value;
      stores[reward.key] = (stores[reward.key] ?? 0) + reward.value;
    }
    players[s.active] = s.current.copyWith(stores: stores);
    s = s.copyWith(players: players, bank: bank);
    if (StrategyCards.isOffensive(card.power)) s = _syncBuildings(s);
    return _consumeCard(s, event.handIndex);
  }

  static (int, int) expectedDice(MatchState s) {
    if (s.riggedRoll case final int total) return StrategyCards.diceFor(total);
    final a = _random(s.seed ^ 0x9e3779b9 ^ ((s.rollCount + 1) * 0x85ebca6b));
    final b = _random(a ^ 0xc2b2ae35);
    return (a % 6 + 1, b % 6 + 1);
  }

  static MatchState roll(MatchState s) {
    final (a, b) = expectedDice(s);
    return apply(s, RollDice(a, b));
  }

  static List<int> banditVictims(MatchState s, int tile) =>
      _banditVictims(s, tile);

  static List<int> _banditVictims(
    MatchState s,
    int tile, {
    bool replaying = false,
  }) {
    _require(tile >= 0 && tile < s.board.tiles.length, 'Unknown tile.');
    return [
      for (var i = 0; i < s.players.length; i++)
        if (i != s.active &&
            (replaying || s.builders.contains(i)) &&
            s.topology.tileVertices[tile].any((v) => s.sites[v]?.owner == i) &&
            s.players[i].stores.values.any((n) => n > 0))
          i,
    ];
  }

  /// Deterministic fallback for an expired turn. Reactions wait for a response.
  static MatchEvent? idleEvent(MatchState s) {
    if (s.blocksTurnForDiscard) {
      final seat = s.actingSeat;
      var remaining = s.pendingDiscards[seat]!;
      final goods = <Resource, int>{};
      final stores = Map<Resource, int>.of(s.players[seat].stores);
      while (remaining > 0) {
        final choices =
            Resource.values.where((r) => (stores[r] ?? 0) > 0).toList()
              ..sort((a, b) => (stores[b] ?? 0).compareTo(stores[a] ?? 0));
        if (choices.isEmpty) return null;
        final good = choices.first;
        goods[good] = (goods[good] ?? 0) + 1;
        stores[good] = stores[good]! - 1;
        remaining--;
      }
      return DiscardResources(seat, goods);
    }
    if (s.tactical != null) {
      return TimeoutTactical(s.tactical!.id, s.tactical!.responder);
    }
    if (s.phase == MatchPhase.bandit) {
      final tile = (s.banditTile + 1) % s.board.tiles.length;
      final victims = banditVictims(s, tile);
      return MoveBandit(tile, victim: victims.isEmpty ? null : victims.first);
    }
    return switch (s.phase) {
      MatchPhase.setupVillage => PlaceVillage(
        MatchEngine.legalVertices(s).first,
      ),
      MatchPhase.setupRoad => PlaceRoad(MatchEngine.legalEdges(s).first),
      MatchPhase.roll => RollDice(
        MatchEngine.expectedDice(s).$1,
        MatchEngine.expectedDice(s).$2,
      ),
      MatchPhase.bandit => MoveBandit(
        (s.banditTile + 1) % s.board.tiles.length,
      ),
      MatchPhase.actions => const EndTurn(),
      MatchPhase.invasion => const ResolveInvasion(),
      MatchPhase.finished => null,
    };
  }

  static int crownRoad(MatchState s, int player) {
    final owned = {
      for (final e in s.roads.keys)
        if (s.roads[e] == player) e,
    };
    if (owned.isEmpty) return 0;
    var best = 0;
    void walk(int vertex, Set<int> used, int length) {
      if (length > best) best = length;
      if (length > 0 &&
          s.sites[vertex] != null &&
          s.sites[vertex]!.owner != player) {
        return;
      }
      if (length > 0 &&
          s.events.length >= s.invasionInvitesFromEvent &&
          s.guards[vertex] != null &&
          s.guards[vertex]!.owner != player) {
        return;
      }
      for (final edge in s.topology.vertices[vertex].edges) {
        if (!owned.contains(edge) || used.contains(edge)) continue;
        final e = s.topology.edges[edge];
        used.add(edge);
        walk(e.a == vertex ? e.b : e.a, used, length + 1);
        used.remove(edge);
      }
    }

    for (final edge in owned) {
      final e = s.topology.edges[edge];
      walk(e.a, {}, 0);
      walk(e.b, {}, 0);
    }
    return best;
  }

  /// The exact continuous route awarded by crownRoad, in traversal order.
  /// Uses the same rival-site / guard blockers as the scoring algorithm.
  static List<int> crownRoadPath(MatchState s, int player) {
    final owned = {
      for (final edge in s.roads.keys)
        if (s.roads[edge] == player) edge,
    };
    var best = <int>[];
    void walk(int vertex, Set<int> used, List<int> path) {
      if (path.length > best.length) best = List<int>.of(path);
      if (path.isNotEmpty &&
          s.sites[vertex] != null &&
          s.sites[vertex]!.owner != player) {
        return;
      }
      if (path.isNotEmpty &&
          s.events.length >= s.invasionInvitesFromEvent &&
          s.guards[vertex] != null &&
          s.guards[vertex]!.owner != player) {
        return;
      }
      for (final edge in s.topology.vertices[vertex].edges) {
        if (!owned.contains(edge) || used.contains(edge)) continue;
        final link = s.topology.edges[edge];
        used.add(edge);
        path.add(edge);
        walk(link.a == vertex ? link.b : link.a, used, path);
        path.removeLast();
        used.remove(edge);
      }
    }

    for (final edge in owned) {
      final link = s.topology.edges[edge];
      walk(link.a, {}, []);
      walk(link.b, {}, []);
    }
    return best;
  }

  static MatchState _recalculateRoads(MatchState s) {
    final lengths = [
      for (var i = 0; i < s.players.length; i++) crownRoad(s, i),
    ];
    final largest = lengths.reduce((a, b) => a > b ? a : b);
    if (largest < 5) return s.copyWith(clearRoadHolder: true);
    final tied = [
      for (var i = 0; i < lengths.length; i++)
        if (lengths[i] == largest) i,
    ];
    final holder = switch (true) {
      _ when tied.length == 1 => tied.single,
      _ => tied.contains(s.crownRoadHolder) ? s.crownRoadHolder : null,
    };
    return holder == null
        ? s.copyWith(clearRoadHolder: true)
        : s.copyWith(crownRoadHolder: holder);
  }

  static MatchState _syncBuildings(MatchState s) => s.copyWith(
    players: [
      for (var i = 0; i < s.players.length; i++)
        s.players[i].copyWith(
          buildings: [
            for (final site in s.sites.values)
              if (site.owner == i) site.structure,
          ],
        ),
    ],
  );

  static MatchState _pay(MatchState s, Map<Resource, int> cost) {
    _require(affordable(s, cost), 'Not enough goods.');
    final stores = Map<Resource, int>.of(s.current.stores);
    final bank = Map<Resource, int>.of(s.bank);
    for (final e in cost.entries) {
      stores[e.key] = (stores[e.key] ?? 0) - e.value;
      bank[e.key] = (bank[e.key] ?? 0) + e.value;
    }
    final players = List<PlayerState>.of(s.players);
    players[s.active] = s.current.copyWith(stores: stores);
    return s.copyWith(
      players: players,
      bank: bank,
      builders: {...s.builders, s.active},
    );
  }

  static MatchState _produce(MatchState s, int number) {
    final claims = <Resource, Map<int, int>>{};
    void claim(Resource resource, int player, int count) {
      if (count == 0) return;
      final recipients = claims.putIfAbsent(resource, () => {});
      recipients[player] = (recipients[player] ?? 0) + count;
    }

    for (var tile = 0; tile < s.board.tiles.length; tile++) {
      final t = s.board.tiles[tile];
      if (tile == s.banditTile || t.productionNumber != number) continue;
      final good = t.land.produces;
      if (good == null) continue;
      for (final vertex in s.topology.tileVertices[tile]) {
        final site = s.sites[vertex];
        if (site == null) continue;
        var basic = switch (site.structure) {
          Structure.village => 1,
          Structure.town => 2,
          Structure.capital => 3,
        };
        if (site.structure != Structure.village) {
          for (final track in StrategyDeck.values) {
            final level = s.players[site.owner].level(track);
            if (level > 0 && track.sourceLand == t.land) {
              final converted = level == 5 && s.balance.capstoneBasicBonus == 0
                  ? 2
                  : 1;
              if (level == 5) basic += s.balance.capstoneBasicBonus;
              claim(track.commodity, site.owner, converted);
              basic -= converted;
              break;
            }
          }
        }
        claim(good, site.owner, basic);
      }
    }

    final bank = Map<Resource, int>.of(s.bank);
    final players = List<PlayerState>.of(s.players);
    final produced = List<int>.filled(players.length, 0);
    for (final entry in claims.entries) {
      final total = entry.value.values.fold<int>(0, (a, b) => a + b);
      // Shortage blocks everyone equally; never pay in seat order.
      if ((bank[entry.key] ?? 0) < total) continue;
      bank[entry.key] = bank[entry.key]! - total;
      for (final receipt in entry.value.entries) {
        final p = players[receipt.key];
        final stores = Map<Resource, int>.of(p.stores);
        stores[entry.key] = (stores[entry.key] ?? 0) + receipt.value;
        players[receipt.key] = p.copyWith(stores: stores);
        produced[receipt.key] += receipt.value;
      }
    }

    final dry = Map<int, int>.of(s.dryRolls);
    final relieved = Set<int>.of(s.reliefUsed);
    final leader = [for (var i = 0; i < s.players.length; i++) score(s, i)]
        .reduce((a, b) => a > b ? a : b);
    for (var i = 0; i < players.length; i++) {
      dry[i] = produced[i] > 0 ? 0 : (dry[i] ?? 0) + 1;
      final innovation = players[i].level(StrategyDeck.innovation);
      final threshold = innovation >= 3 ? 2 : s.balance.reliefRolls;
      if (dry[i]! < threshold ||
          relieved.contains(i) ||
          (leader - score(s, i) < 3 &&
              !(s.balance.reworkedRealmRewards && innovation >= 3))) {
        continue;
      }
      Resource? chosen;
      if (innovation >= 4) {
        final candidates =
            Resource.values.take(5).where((r) => bank[r]! > 0).toList()
              ..sort((a, b) {
                final byCount = (players[i].stores[a] ?? 0).compareTo(
                  players[i].stores[b] ?? 0,
                );
                return byCount != 0 ? byCount : a.index.compareTo(b.index);
              });
        if (candidates.isNotEmpty) chosen = candidates.first;
      } else if (bank[Resource.wheat]! > 0) {
        chosen = Resource.wheat;
      }
      if (chosen != null) {
        final stock = bank[chosen]!;
        final count =
            s.balance.reworkedRealmRewards && innovation >= 4 && stock >= 2
            ? 2
            : 1;
        bank[chosen] = stock - count;
        final stores = Map<Resource, int>.of(players[i].stores);
        stores[chosen] = (stores[chosen] ?? 0) + count;
        players[i] = players[i].copyWith(stores: stores);
        relieved.add(i);
        dry[i] = 0;
      }
    }
    return s.copyWith(
      players: players,
      bank: bank,
      dryRolls: dry,
      reliefUsed: relieved,
    );
  }

  /// Number of resource cards safe to hold before a seven forces a discard.
  /// This is separate from the four-card Strategy hand limit.
  static int handCapacity(MatchState s, int seat) {
    final p = s.players[seat];
    final forts = s.fortified.where((v) => s.sites[v]?.owner == seat).length;
    return s.balance.baseHandCapacity +
        forts * 2 +
        (p.level(StrategyDeck.governance) >= 3 ? 2 : 0) +
        (s.balance.realmRebalance && p.level(StrategyDeck.innovation) >= 3
            ? 2
            : 0) +
        (p.level(StrategyDeck.commerce) >= 3 ? 2 : 0);
  }

  static int resourceHandSize(MatchState s, int seat) =>
      s.players[seat].stores.values.fold<int>(0, (a, b) => a + b);

  static int discardCountOnSeven(MatchState s, int seat) {
    if (s.balance.discardConsecutiveSevenProtection &&
        s.lastSevenDiscarders.contains(seat)) {
      return 0;
    }
    final total = resourceHandSize(s, seat);
    return total > handCapacity(s, seat) ? total ~/ 2 : 0;
  }

  static Map<int, int> discardsOnSeven(MatchState s) {
    final result = <int, int>{};
    for (var i = 0; i < s.players.length; i++) {
      final discard = discardCountOnSeven(s, i);
      if (discard > 0) result[i] = discard;
    }
    return result;
  }

  /// Choose exactly the required discard, keeping scarce goods and useful
  /// building combinations rather than simply dropping the largest pile.
  static Map<Resource, int> suggestedDiscard(MatchState s, int seat) {
    final required = s.pendingDiscards[seat] ?? 0;
    final hand = Map<Resource, int>.of(s.players[seat].stores);
    final goods = <Resource, int>{};
    final produced = <Resource>{};
    for (final entry in s.sites.entries.where((e) => e.value.owner == seat)) {
      for (final tile in s.topology.vertices[entry.key].tiles) {
        final land = s.board.tiles[tile].land;
        if (land.produces case final Resource resource) produced.add(resource);
        for (final track in StrategyDeck.values) {
          if (entry.value.structure != Structure.village &&
              s.players[seat].level(track) > 0 &&
              track.sourceLand == land) {
            produced.add(track.commodity);
          }
        }
      }
    }
    const reserve = {
      Resource.wood: 1,
      Resource.brick: 1,
      Resource.wheat: 2,
      Resource.wool: 1,
      Resource.ore: 3,
      Resource.paper: 1,
      Resource.cloth: 1,
      Resource.coin: 1,
    };
    const builds = [villageCost, townCost, roadCost, recruitCost, capitalCost];
    bool affordable(Map<Resource, int> cost) =>
        cost.entries.every((e) => (hand[e.key] ?? 0) >= e.value);
    int discardScore(Resource r) {
      final count = hand[r]!;
      // Excess above a useful reserve is the first candidate to go.
      final excess = count - reserve[r]!;
      final brokenBuilds = builds
          .where((cost) => cost[r] == count && affordable(cost))
          .length;
      return excess * 4 + (produced.contains(r) ? 2 : 0) - brokenBuilds * 8;
    }

    for (var left = required; left > 0; left--) {
      final ranked = Resource.values.where((r) => (hand[r] ?? 0) > 0).toList()
        ..sort((a, b) {
          final score = discardScore(b).compareTo(discardScore(a));
          return score != 0 ? score : a.index.compareTo(b.index);
        });
      if (ranked.isEmpty) throw StateError('Not enough resources to discard.');
      final good = ranked.first;
      hand[good] = hand[good]! - 1;
      goods[good] = (goods[good] ?? 0) + 1;
    }
    return goods;
  }

  static MatchState _discardOnSeven(MatchState s) {
    final bank = Map<Resource, int>.of(s.bank);
    final players = List<PlayerState>.of(s.players);
    final discards = discardsOnSeven(s);
    for (var i = 0; i < players.length; i++) {
      if (!discards.containsKey(i)) continue;
      final p = players[i];
      final hand = Map<Resource, int>.of(p.stores);
      for (var count = discards[i] ?? 0; count > 0; count--) {
        final goods = Resource.values.where((r) => (hand[r] ?? 0) > 0).toList()
          ..sort((a, b) {
            final amount = (hand[b] ?? 0).compareTo(hand[a] ?? 0);
            return amount != 0 ? amount : a.index.compareTo(b.index);
          });
        final good = goods.first;
        hand[good] = hand[good]! - 1;
        bank[good] = bank[good]! + 1;
      }
      players[i] = p.copyWith(stores: hand);
    }
    return s.copyWith(players: players, bank: bank);
  }

  static MatchState _resolveInvasion(MatchState s, {bool preview = false}) {
    final strength = defenceStrength(s) + s.invasionAid,
        threat = invasionStrength(s);
    var report = '';
    var result = s;
    if (threat == 0) {
      report =
          'No damage: only Villages remain. '
          'The fleet raids Towns and Capitals; Villages are safe. No Honour awarded.';
    } else if (strength >= threat) {
      final contributions = <int, int>{
        for (var i = 0; i < s.players.length; i++)
          i: s.guards.values
              .where((k) => k.owner == i && k.active)
              .fold<int>(0, (total, k) => total + k.rank.strength),
      };
      final peak = contributions.values.reduce((a, b) => a > b ? a : b);
      final leaders = contributions.keys
          .where((i) => peak > 0 && contributions[i] == peak)
          .toList();
      if (leaders.length == 1 &&
          (s.balance.guardianHonourCap == 0 ||
              s.players[leaders.single].guardianHonour <
                  s.balance.guardianHonourCap)) {
        final index = leaders.single;
        final players = List<PlayerState>.of(s.players);
        players[index] = players[index].copyWith(
          guardianHonour: players[index].guardianHonour + 1,
        );
        result = result.copyWith(players: players);
        report =
            'Defended $strength–$threat. ${players[index].id} earns Guardian\'s Honour (+1 Renown).';
      } else if (leaders.length > 1 &&
          s.events.length >= s.raidTieCardsFromEvent) {
        report =
            'Defended $strength–$threat. Tied Guard leaders get a random Strategy Card if space and cards are available.';
        if (!preview) {
          final rewarded = <String>[];
          for (final seat in s.turnOrder.where(leaders.contains)) {
            final tracks = StrategyDeck.values
                .where(
                  (track) =>
                      (result.drawPiles[track]?.isNotEmpty ?? false) ||
                      (result.discardPiles[track]?.isNotEmpty ?? false),
                )
                .toList();
            if (tracks.isEmpty) break;
            final seed =
                s.seed ^
                ((s.invasions + 1) * 0x51ed270b) ^
                ((seat + 1) * 0x9e3779b9);
            final track = tracks[_random(seed) % tracks.length];
            final next = _dealStrategyCard(
              result,
              seat,
              track,
              seed ^ 0x72f4b619,
            );
            if (!identical(next, result)) rewarded.add(s.players[seat].id);
            result = next;
          }
          report =
              'Defended $strength–$threat. ${rewarded.isEmpty ? 'Tied Guard leaders drew no cards.' : '${rewarded.join(', ')} each drew a Strategy Card for tying for first.'}';
        }
      } else {
        report = leaders.length == 1
            ? 'Defended $strength–$threat. ${s.players[leaders.single].id} has reached the Guardian\'s Honour limit; no more Renown awarded.'
            : 'Defended $strength–$threat. No sole Guard leader; no Honour awarded.';
      }
    } else {
      // Rank eligible buildings by their owner's full current Renown. Keep
      // the lowest-junction tie-break stable for multiplayer and old replays.
      // Fortified sites remain eligible: the fort absorbs the failed defence.
      final targets =
          s.sites.keys
              .where((v) => s.sites[v]!.structure != Structure.village)
              .toList()
            ..sort((a, b) {
              final owners = score(
                s,
                s.sites[b]!.owner,
              ).compareTo(score(s, s.sites[a]!.owner));
              return owners != 0 ? owners : a.compareTo(b);
            });
      if (targets.isNotEmpty && s.events.length >= s.weightedRaidsFromEvent) {
        // Draw the raided owner by Renown weight. A forecast cannot know the
        // draw, so with rival owners it reports the odds, not a building.
        final weights = raidWeights(s);
        if (preview && weights.length > 1) {
          final odds = raidOdds(s).entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));
          report =
              'Invasion $threat–$strength. The fleet will raid one Town or '
              'Capital, likelier for higher Renown: '
              '${odds.map((e) => '${s.players[e.key].id} ${(e.value * 100).round()}%').join(', ')}.';
          return result.copyWith(lastInvasion: report);
        }
        final total = weights.values.fold<int>(0, (a, b) => a + b);
        var roll =
            _random(
              s.seed ^
                  0x3c6ef372 ^
                  ((s.invasions + 1) * 0x27d4eb2f) ^
                  (s.rollCount * 0x165667b1),
            ) %
            total;
        var chosen = weights.keys.first;
        for (final entry in weights.entries) {
          if (roll < entry.value) {
            chosen = entry.key;
            break;
          }
          roll -= entry.value;
        }
        targets.removeWhere((v) => s.sites[v]!.owner != chosen);
      }
      if (targets.isNotEmpty) {
        final vertex = targets.first, site = s.sites[vertex]!;
        if (s.fortified.contains(vertex)) {
          result = result.copyWith(fortified: {...s.fortified}..remove(vertex));
          report =
              'Invasion $threat–$strength. ${s.players[site.owner].id} lost the Fortification at junction $vertex. The ${site.structure.name} and hand goods are safe.';
        } else {
          final next = site.structure == Structure.capital
              ? Structure.town
              : Structure.village;
          result = _syncBuildings(
            result.copyWith(
              sites: {...s.sites, vertex: Site(site.owner, next)},
              reaverScars: {
                ...s.reaverScars,
                if (site.structure == Structure.town) vertex,
              },
            ),
          );
          if (s.players[site.owner].level(StrategyDeck.governance) < 3) {
            final bank = Map<Resource, int>.of(result.bank);
            final players = List<PlayerState>.of(result.players);
            final hand = Map<Resource, int>.of(players[site.owner].stores);
            for (var n = 0; n < 2; n++) {
              final goods = Resource.values
                  .where((r) => (hand[r] ?? 0) > 0)
                  .toList();
              if (goods.isEmpty) break;
              goods.sort((a, b) {
                final quantity = (hand[b] ?? 0).compareTo(hand[a] ?? 0);
                return quantity != 0 ? quantity : a.index.compareTo(b.index);
              });
              final good = goods.first;
              hand[good] = hand[good]! - 1;
              bank[good] = bank[good]! + 1;
            }
            players[site.owner] = players[site.owner].copyWith(stores: hand);
            result = result.copyWith(players: players, bank: bank);
          }
          report =
              'Invasion $threat–$strength. ${s.players[site.owner].id}: ${site.structure.name} downgraded to ${next.name} at junction $vertex '
              '(-${site.structure == Structure.capital ? 2 : 1} Renown). '
              '${s.players[site.owner].level(StrategyDeck.governance) >= 3 ? 'Governance III protected hand goods.' : 'Up to two hand goods were raided.'}';
        }
      } else {
        report =
            'Invasion $threat–$strength. No damage: only Villages remain. '
            'The fleet raids Towns and Capitals; Villages are safe. No Honour awarded.';
      }
    }
    return result.copyWith(
      phase: MatchPhase.roll,
      guards: {
        for (final entry in result.guards.entries)
          entry.key: entry.value.copyWith(active: false),
      },
      invasions: s.invasions + 1,
      reaverPressure: 0,
      invasionAid: 0,
      lastInvasion: report,
    );
  }

  static bool canIntercept(MatchState s, int player, {int? tile}) {
    final attackedTile = tile ?? s.tactical?.bandit?.tile;
    if (attackedTile == null ||
        attackedTile < 0 ||
        attackedTile >= s.board.tiles.length ||
        s.reactionsUsed.contains(player)) {
      return false;
    }
    final nearby = s.topology.tileVertices[attackedTile];
    return s.guards.entries.any(
      (entry) =>
          entry.value.owner == player &&
          entry.value.active &&
          nearby.contains(entry.key),
    );
  }

  static List<int> counterCards(
    MatchState s,
    int player,
    PlayStrategyCard attack,
  ) {
    if (s.reactionsUsed.contains(player)) return [];
    final required = counterCardId(s, attack);
    if (required.isEmpty) return [];
    return [
      for (var i = 0; i < s.players[player].cards.length; i++)
        if (s.players[player].cards[i].definition.id == required) i,
    ];
  }

  static String counterCardId(MatchState s, PlayStrategyCard attack) {
    if (attack.handIndex < 0 || attack.handIndex >= s.current.cards.length) {
      return s.tactical?.visibleCounterCardId ?? '';
    }
    final power = s.current.cards[attack.handIndex].definition.power;
    return switch (power) {
      CardPower.seizeGood => 'boundary-dispute',
      CardPower.exhaust ||
      CardPower.turncoat ||
      CardPower.sabotageRoad ||
      CardPower.razeVillage ||
      CardPower.siege ||
      CardPower.annex => 'defection',
      _ => '',
    };
  }

  static bool canAid(MatchState s, int player) =>
      !s.reactionsUsed.contains(player) &&
      ((s.players[player].stores[Resource.wheat] ?? 0) > 0 ||
          (s.players[player].stores[Resource.ore] ?? 0) > 0);

  static MatchState _consumeCardAt(MatchState s, int player, int index) {
    final cards = s.players[player].cards.toList();
    final used = cards.removeAt(index);
    final players = s.players.toList();
    players[player] = players[player].copyWith(cards: cards);
    return s.copyWith(
      players: players,
      discardPiles: {
        ...s.discardPiles,
        used.track: [...?s.discardPiles[used.track], used.index],
      },
    );
  }

  static MatchState _takeBandit(MatchState s, MoveBandit move) {
    final players = s.players.toList();
    if (move.victim case final int victim) {
      final target = players[victim];
      final goods = [
        for (final resource in Resource.values)
          for (var n = 0; n < (target.stores[resource] ?? 0); n++) resource,
      ];
      // A timeout/pass must always settle, even if a restored or externally
      // validated reaction target no longer has a stealable good.
      if (goods.isNotEmpty) {
        final index = _random(
          s.seed ^ s.rollCount ^ (move.tile << 16) ^ victim,
        );
        final stolen = goods[index % goods.length];
        final from = Map<Resource, int>.of(target.stores);
        final to = Map<Resource, int>.of(s.current.stores);
        from[stolen] = from[stolen]! - 1;
        to[stolen] = (to[stolen] ?? 0) + 1;
        players[victim] = target.copyWith(stores: from);
        players[s.active] = s.current.copyWith(stores: to);
      }
    }
    return s.copyWith(
      players: players,
      banditTile: move.tile,
      phase: MatchPhase.actions,
    );
  }

  static MatchState _react(
    MatchState s,
    MatchEvent event, {
    bool replaying = false,
  }) {
    final window = s.tactical;
    _require(window != null, 'No tactical window.');
    final w = window!;
    final timedOut = event is TimeoutTactical;
    final response = event is RespondTactical ? event : null;
    if (response != null) {
      _require(response.windowId == w.id, 'Stale tactical response.');
    }
    final player = event is TimeoutTactical ? event.player : response!.player;
    _require(player == w.responder, 'Wrong reaction seat.');
    if (event is TimeoutTactical) {
      _require(event.windowId == w.id, 'Stale reaction deadline.');
    }
    final choice = timedOut
        ? TacticalChoice.pass
        : (event as RespondTactical).choice;
    if (w.kind == TacticalKind.retreat) {
      final move = w.guardMove!;
      final choices = retreatChoices(s, move.from, move.to);
      final spot = choice == TacticalChoice.retreat ? response!.vertex : null;
      _require(
        choice == TacticalChoice.pass || choices.contains(spot),
        'Choose one of the highlighted junctions.',
      );
      return _pushGuard(
        s.copyWith(clearTactical: true),
        move,
        spot ?? choices.firstOrNull,
      );
    }
    var blocked = false;
    if (choice == TacticalChoice.intercept) {
      _require(
        w.kind == TacticalKind.bandit &&
            (replaying && s.events.length < s.invasionInvitesFromEvent
                ? !s.reactionsUsed.contains(player) &&
                      s.guards.values.any((k) => k.owner == player && k.active)
                : canIntercept(s, player)),
        'No active Guard or response allowance.',
      );
      final vertex =
          (s.guards.keys
                  .where(
                    (v) =>
                        s.guards[v]!.owner == player &&
                        s.guards[v]!.active &&
                        (replaying &&
                                s.events.length < s.invasionInvitesFromEvent ||
                            s.topology.tileVertices[w.bandit!.tile].contains(
                              v,
                            )),
                  )
                  .toList()
                ..sort())
              .first;
      s = s.copyWith(
        guards: {
          ...s.guards,
          vertex: s.guards[vertex]!.copyWith(active: false, blocks: 0),
        },
        reactionsUsed: {...s.reactionsUsed, player},
      );
      blocked = true;
    } else if (choice == TacticalChoice.counter) {
      _require(
        w.kind == TacticalKind.governance &&
            response?.cardIndex != null &&
            counterCards(s, player, w.card!).contains(response?.cardIndex),
        'No eligible Governance countercard.',
      );
      s = _consumeCardAt(s, player, response!.cardIndex!);
      s = _consumeCardAt(s, w.actor, w.card!.handIndex);
      s = s.copyWith(reactionsUsed: {...s.reactionsUsed, player});
      blocked = true;
    } else if (choice == TacticalChoice.aid) {
      _require(
        w.kind == TacticalKind.invasion &&
            canAid(s, player) &&
            response?.good != null &&
            {Resource.wheat, Resource.ore}.contains(response?.good) &&
            (s.players[player].stores[response?.good] ?? 0) > 0,
        'Cannot pledge that aid.',
      );
      final good = response!.good!;
      final pledged = s.invasionAid + (good == Resource.ore ? 2 : 1);
      final players = s.players.toList();
      final stores = Map<Resource, int>.of(players[player].stores);
      stores[good] = stores[good]! - 1;
      players[player] = players[player].copyWith(stores: stores);
      s = s.copyWith(
        players: players,
        bank: {...s.bank, good: s.bank[good]! + 1},
        invasionAid: s.balance.raidAidCap == 0
            ? pledged
            : pledged.clamp(0, s.balance.raidAidCap),
        reactionsUsed: {...s.reactionsUsed, player},
      );
    } else {
      _require(choice == TacticalChoice.pass, 'Invalid reaction.');
    }
    s = s.copyWith(clearTactical: true);
    if (w.kind == TacticalKind.bandit) {
      return _takeBandit(
        s,
        MoveBandit(w.bandit!.tile, victim: blocked ? null : w.bandit!.victim),
      );
    }
    if (w.kind == TacticalKind.governance) {
      return blocked ? s : _playStrategyCard(s, w.card!, resolving: true);
    }
    final remaining = w.responders.skip(1).toList();
    // Once the defenders can win, never solicit further resource pledges.
    if (w.kind == TacticalKind.invasion &&
        s.events.length >= s.raidPledgeFixFromEvent &&
        defenceStrength(s) + s.invasionAid >= invasionStrength(s)) {
      return s;
    }
    return remaining.isEmpty
        ? s
        : s.copyWith(
            tactical: TacticalWindow(w.id, w.kind, w.actor, remaining),
          );
  }

  static MatchState _awardSetupGoods(MatchState s, int vertex) {
    final supplies = <Resource, int>{};
    for (final tile in s.topology.vertices[vertex].tiles) {
      final good = s.board.tiles[tile].land.produces;
      if (good != null) supplies[good] = (supplies[good] ?? 0) + 1;
    }
    final bank = Map<Resource, int>.of(s.bank);
    final stores = Map<Resource, int>.of(s.current.stores);
    for (final e in supplies.entries) {
      final amount = e.value < (bank[e.key] ?? 0) ? e.value : bank[e.key] ?? 0;
      stores[e.key] = (stores[e.key] ?? 0) + amount;
      bank[e.key] = bank[e.key]! - amount;
    }
    final players = List<PlayerState>.of(s.players);
    players[s.active] = s.current.copyWith(stores: stores);
    return s.copyWith(players: players, bank: bank);
  }

  static MatchState apply(MatchState state, MatchEvent event) =>
      _apply(state, event);
}
