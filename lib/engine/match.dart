import 'dart:convert';

import 'advanced.dart';
import 'balance.dart';
import 'board.dart';
import 'cards.dart';
import 'game.dart';

enum MatchPhase {
  setupVillage,
  setupRoad,
  roll,
  bandit,
  actions,
  invasion,
  finished,
}

class Site {
  const Site(this.owner, this.structure);
  final int owner;
  final Structure structure;
}

Map<String, int> encodeTradeBundle(Map<Resource, int> goods) => {
  for (final good in Resource.values)
    if (goods.containsKey(good)) good.name: goods[good]!,
};

Map<Resource, int>? decodeTradeBundle(Object? raw) => raw == null
    ? null
    : {
        for (final entry in (raw as Map).entries)
          Resource.values.byName(entry.key as String): entry.value as int,
      };

bool canPayTrade(Map<Resource, int> stores, Map<Resource, int> goods) =>
    goods.entries.every((e) => (stores[e.key] ?? 0) >= e.value);

String tradeBundleText(Map<Resource, int> goods) => [
  for (final good in Resource.values)
    if (goods.containsKey(good))
      '${goods[good]} ${good == Resource.wool ? 'sheep' : good.name}',
].join(' + ');

class TradeProposal {
  const TradeProposal(
    this.id,
    this.proposer,
    this.target,
    this.give,
    this.giveCount,
    this.want,
    this.wantCount, {
    this.isCounter = false,
    this.giveBundle,
    this.wantBundle,
    this.declinedBy = const <int>{},
  });

  /// A target of -1 means the first willing opponent can accept the offer.
  final int id, proposer, target, giveCount, wantCount;
  final Resource give, want;
  final bool isCounter;
  final Map<Resource, int>? giveBundle, wantBundle;
  final Set<int> declinedBy;
  bool canRespond(int seat) =>
      seat != proposer &&
      (target == -1 || target == seat) &&
      !declinedBy.contains(seat);
  Map<Resource, int> get gives => giveBundle ?? {give: giveCount};
  Map<Resource, int> get wants => wantBundle ?? {want: wantCount};
}

enum TacticalKind { bandit, governance, invasion }

enum TacticalChoice { pass, intercept, counter, aid }

/// A server may emit timeout events; no device clocks affect the reducer.
class TacticalWindow {
  TacticalWindow(
    this.id,
    this.kind,
    this.actor,
    List<int> responders, {
    this.bandit,
    this.card,
  }) : responders = List.unmodifiable(responders);
  final int id, actor;
  final TacticalKind kind;
  final List<int> responders;
  final MoveBandit? bandit;
  final PlayStrategyCard? card;
  int get responder => responders.first;
}

sealed class MatchEvent {
  const MatchEvent();
  Map<String, Object?> toJson();
}

class PlaceVillage extends MatchEvent {
  const PlaceVillage(this.vertex);
  final int vertex;
  @override
  Map<String, Object?> toJson() => {'type': 'village', 'vertex': vertex};
}

class PlaceRoad extends MatchEvent {
  const PlaceRoad(this.edge);
  final int edge;
  @override
  Map<String, Object?> toJson() => {'type': 'road', 'edge': edge};
}

class UpgradeSite extends MatchEvent {
  const UpgradeSite(this.vertex);
  final int vertex;
  @override
  Map<String, Object?> toJson() => {'type': 'upgrade', 'vertex': vertex};
}

class RollDice extends MatchEvent {
  const RollDice(this.first, this.second, {this.chooseDiscards = true});
  final bool chooseDiscards;
  final int first, second;
  @override
  Map<String, Object?> toJson() => {
    'type': 'roll',
    'chooseDiscards': chooseDiscards,
    'first': first,
    'second': second,
  };
}

class DiscardResources extends MatchEvent {
  DiscardResources(this.player, Map<Resource, int> goods)
    : goods = Map.unmodifiable(goods);
  final int player;
  final Map<Resource, int> goods;
  @override
  Map<String, Object?> toJson() => {
    'type': 'resourceDiscard',
    'player': player,
    'goods': {for (final entry in goods.entries) entry.key.name: entry.value},
  };
}

class MoveBandit extends MatchEvent {
  const MoveBandit(this.tile, {this.victim});
  final int tile;
  final int? victim;
  @override
  Map<String, Object?> toJson() => {
    'type': 'bandit',
    'tile': tile,
    'victim': victim,
  };
}

class BankExchange extends MatchEvent {
  const BankExchange(this.give, this.receive, {this.times = 1});
  final Resource give, receive;
  final int times;
  @override
  Map<String, Object?> toJson() => {
    'type': 'bank',
    'give': give.name,
    'receive': receive.name,
    if (times != 1) 'times': times,
  };
}

class ProposeTrade extends MatchEvent {
  const ProposeTrade(
    this.target,
    this.give,
    this.giveCount,
    this.want,
    this.wantCount, {
    this.counterOf,
    this.counterActor,
    this.giveBundle,
    this.wantBundle,
  });
  final int target, giveCount, wantCount;
  final int? counterOf, counterActor;
  final Resource give, want;
  final Map<Resource, int>? giveBundle, wantBundle;
  Map<Resource, int> get gives => giveBundle ?? {give: giveCount};
  Map<Resource, int> get wants => wantBundle ?? {want: wantCount};
  @override
  Map<String, Object?> toJson() => {
    'type': 'offer',
    'target': target,
    'give': give.name,
    'giveCount': giveCount,
    'want': want.name,
    'wantCount': wantCount,
    'counterOf': counterOf,
    if (counterActor != null) 'counterActor': counterActor,
    if (giveBundle != null) 'giveBundle': encodeTradeBundle(gives),
    if (wantBundle != null) 'wantBundle': encodeTradeBundle(wants),
  };
}

class RespondTrade extends MatchEvent {
  const RespondTrade(this.player, this.accept, {this.offerId});
  final int player;
  final bool accept;
  final int? offerId;
  @override
  Map<String, Object?> toJson() => {
    'type': 'answer',
    'player': player,
    'accept': accept,
    'offerId': offerId,
  };
}

class WithdrawTrade extends MatchEvent {
  const WithdrawTrade(this.offerId);
  final int offerId;
  @override
  Map<String, Object?> toJson() => {'type': 'withdraw', 'offerId': offerId};
}

class RespondTactical extends MatchEvent {
  const RespondTactical(
    this.windowId,
    this.player,
    this.choice, {
    this.cardIndex,
    this.good,
  });
  final int windowId, player;
  final TacticalChoice choice;
  final int? cardIndex;
  final Resource? good;
  @override
  Map<String, Object?> toJson() => {
    'type': 'tactical',
    'windowId': windowId,
    'player': player,
    'choice': choice.name,
    'cardIndex': cardIndex,
    'good': good?.name,
  };
}

class TimeoutTactical extends MatchEvent {
  const TimeoutTactical(this.windowId, this.player);
  final int windowId, player;
  @override
  Map<String, Object?> toJson() => {
    'type': 'tacticalTimeout',
    'windowId': windowId,
    'player': player,
  };
}

class DevelopTown extends MatchEvent {
  const DevelopTown(this.track);
  final StrategyDeck track;
  @override
  Map<String, Object?> toJson() => {'type': 'develop', 'track': track.name};
}

class FortifyTown extends MatchEvent {
  const FortifyTown(this.vertex);
  final int vertex;
  @override
  Map<String, Object?> toJson() => {'type': 'fortify', 'vertex': vertex};
}

class RecruitGuard extends MatchEvent {
  const RecruitGuard(this.vertex);
  final int vertex;
  @override
  Map<String, Object?> toJson() => {'type': 'recruit', 'vertex': vertex};
}

class ActivateGuard extends MatchEvent {
  const ActivateGuard(this.vertex);
  final int vertex;
  @override
  Map<String, Object?> toJson() => {'type': 'activate', 'vertex': vertex};
}

class PromoteGuard extends MatchEvent {
  const PromoteGuard(this.vertex);
  final int vertex;
  @override
  Map<String, Object?> toJson() => {'type': 'promote', 'vertex': vertex};
}

class MoveGuard extends MatchEvent {
  const MoveGuard(this.from, this.to);
  final int from, to;
  @override
  Map<String, Object?> toJson() => {
    // Preserve the v1 event token for saved replays and older room clients.
    'type': 'knightMove',
    'from': from,
    'to': to,
  };
}

class ResolveInvasion extends MatchEvent {
  const ResolveInvasion();
  @override
  Map<String, Object?> toJson() => {'type': 'invasion'};
}

class PlayStrategyCard extends MatchEvent {
  const PlayStrategyCard(
    this.handIndex, {
    this.vertex,
    this.tile,
    this.target,
    this.give,
    this.receive,
  });
  final int handIndex;
  final int? vertex, tile, target;
  final Resource? give, receive;
  @override
  Map<String, Object?> toJson() => {
    'type': 'cardPlay',
    'hand': handIndex,
    'vertex': vertex,
    'tile': tile,
    'target': target,
    'give': give?.name,
    'receive': receive?.name,
  };
}

class DiscardStrategyCard extends MatchEvent {
  const DiscardStrategyCard(this.handIndex);
  final int handIndex;
  @override
  Map<String, Object?> toJson() => {'type': 'cardDiscard', 'hand': handIndex};
}

class EndTurn extends MatchEvent {
  const EndTurn();
  @override
  Map<String, Object?> toJson() => {'type': 'end'};
}

/// Private-history placeholder in a network view. Never replay or dispatch.
class RedactedNetworkEvent extends MatchEvent {
  const RedactedNetworkEvent();
  @override
  Map<String, Object?> toJson() => {'type': 'redacted'};
}

class MatchState {
  MatchState({
    required this.seed,
    this.cardDeckVersion = 1,
    this.balance = MatchBalance.baseline,
    required this.board,
    required this.topology,
    required List<PlayerState> players,
    List<int>? turnOrder,
    Map<int, Site> sites = const {},
    Map<int, int> roads = const {},
    Map<Resource, int> bank = const {},
    this.phase = MatchPhase.setupVillage,
    this.active = 0,
    this.setupStep = 0,
    this.pendingVillage,
    this.dice,
    this.rollCount = 0,
    this.banditTile = 0,
    this.round = 1,
    this.crownRoadHolder,
    Map<int, GuardPiece> guards = const {},
    Set<int> fortified = const {},
    Set<int> reaverScars = const {},
    Map<int, int> dryRolls = const {},
    Set<int> reliefUsed = const {},
    this.reaverPressure = 0,
    this.raidInterval = 6,
    this.invasions = 0,
    this.turnSerial = 0,
    this.firstCapitalOwner,
    this.lastInvasion = '',
    Set<int> builders = const {},
    Set<int> catchupUsed = const {},
    Map<StrategyDeck, List<int>> drawPiles = const {},
    Map<StrategyDeck, List<int>> discardPiles = const {},
    this.lastCardEvent = '',
    List<TradeProposal> offers = const [],
    this.tactical,
    Set<int> reactionsUsed = const {},
    this.invasionAid = 0,
    this.invasionInvitesFromEvent = 0,
    this.raidPledgeFixFromEvent = 0,
    Map<int, int> pendingDiscards = const {},
    List<MatchEvent> events = const [],
  }) : pendingDiscards = Map.unmodifiable(pendingDiscards),
       players = List.unmodifiable(players),
       turnOrder = List.unmodifiable(
         turnOrder ?? List.generate(players.length, (i) => i),
       ),
       sites = Map.unmodifiable(sites),
       roads = Map.unmodifiable(roads),
       guards = Map.unmodifiable(guards),
       fortified = Set.unmodifiable(fortified),
       reaverScars = Set.unmodifiable(reaverScars),
       dryRolls = Map.unmodifiable(dryRolls),
       reliefUsed = Set.unmodifiable(reliefUsed),
       bank = Map.unmodifiable(bank),
       builders = Set.unmodifiable(builders),
       catchupUsed = Set.unmodifiable(catchupUsed),
       drawPiles = Map.unmodifiable(
         drawPiles.map(
           (track, pile) => MapEntry(track, List<int>.unmodifiable(pile)),
         ),
       ),
       discardPiles = Map.unmodifiable(
         discardPiles.map(
           (track, pile) => MapEntry(track, List<int>.unmodifiable(pile)),
         ),
       ),
       offers = List.unmodifiable(offers),
       reactionsUsed = Set.unmodifiable(reactionsUsed),
       events = List.unmodifiable(events);

  final int seed, active, setupStep, rollCount, banditTile, round;
  final int cardDeckVersion;
  final MatchBalance balance;
  final Board board;
  final BoardTopology topology;
  final List<PlayerState> players;

  /// Seat IDs in their actual playing sequence; stable across networking/replays.
  final List<int> turnOrder;
  final Map<int, Site> sites;
  final Map<int, int> roads;
  final Map<int, GuardPiece> guards;
  final Set<int> fortified, reaverScars, reliefUsed;
  final Map<int, int> dryRolls;
  final int reaverPressure, invasions, turnSerial, raidInterval;

  /// Earlier replays retain their original invasion response order.
  final int invasionInvitesFromEvent;

  /// Pre-fix replays may include now-unnecessary raid-response events.
  final int raidPledgeFixFromEvent;
  final int? firstCapitalOwner;
  final String lastInvasion;
  final Map<Resource, int> bank;
  final MatchPhase phase;
  final int? pendingVillage, dice, crownRoadHolder;

  /// Players who have built something after the free setup placements.
  final Set<int> builders;
  final Set<int> catchupUsed;
  final Map<StrategyDeck, List<int>> drawPiles, discardPiles;
  final String lastCardEvent;
  final List<TradeProposal> offers;
  final TacticalWindow? tactical;
  final Set<int> reactionsUsed;
  final int invasionAid;
  final Map<int, int> pendingDiscards;
  int get actingSeat => pendingDiscards.isNotEmpty
      ? pendingDiscards.keys.first
      : tactical?.responder ?? active;
  final List<MatchEvent> events;

  PlayerState get current => players[active];

  MatchState copyWith({
    List<PlayerState>? players,
    int? cardDeckVersion,
    Map<int, Site>? sites,
    Map<int, int>? roads,
    Map<int, GuardPiece>? guards,
    Set<int>? fortified,
    Set<int>? reaverScars,
    Set<int>? reliefUsed,
    Map<int, int>? dryRolls,
    int? reaverPressure,
    int? raidInterval,
    int? invasions,
    int? turnSerial,
    int? firstCapitalOwner,
    String? lastInvasion,
    Map<Resource, int>? bank,
    MatchPhase? phase,
    int? active,
    int? setupStep,
    int? pendingVillage,
    bool clearPendingVillage = false,
    int? dice,
    bool clearDice = false,
    int? rollCount,
    int? banditTile,
    int? round,
    int? crownRoadHolder,
    bool clearRoadHolder = false,
    Set<int>? builders,
    Set<int>? catchupUsed,
    Map<StrategyDeck, List<int>>? drawPiles,
    Map<StrategyDeck, List<int>>? discardPiles,
    String? lastCardEvent,
    List<TradeProposal>? offers,
    TacticalWindow? tactical,
    bool clearTactical = false,
    Set<int>? reactionsUsed,
    int? invasionAid,
    int? invasionInvitesFromEvent,
    int? raidPledgeFixFromEvent,
    Map<int, int>? pendingDiscards,
    List<MatchEvent>? events,
  }) => MatchState(
    seed: seed,
    cardDeckVersion: cardDeckVersion ?? this.cardDeckVersion,
    balance: balance,
    board: board,
    topology: topology,
    players: players ?? this.players,
    turnOrder: turnOrder,
    sites: sites ?? this.sites,
    roads: roads ?? this.roads,
    guards: guards ?? this.guards,
    fortified: fortified ?? this.fortified,
    reaverScars: reaverScars ?? this.reaverScars,
    reliefUsed: reliefUsed ?? this.reliefUsed,
    dryRolls: dryRolls ?? this.dryRolls,
    reaverPressure: reaverPressure ?? this.reaverPressure,
    raidInterval: raidInterval ?? this.raidInterval,
    invasions: invasions ?? this.invasions,
    turnSerial: turnSerial ?? this.turnSerial,
    firstCapitalOwner: firstCapitalOwner ?? this.firstCapitalOwner,
    lastInvasion: lastInvasion ?? this.lastInvasion,
    bank: bank ?? this.bank,
    phase: phase ?? this.phase,
    active: active ?? this.active,
    setupStep: setupStep ?? this.setupStep,
    pendingVillage: clearPendingVillage
        ? null
        : pendingVillage ?? this.pendingVillage,
    dice: clearDice ? null : dice ?? this.dice,
    rollCount: rollCount ?? this.rollCount,
    banditTile: banditTile ?? this.banditTile,
    round: round ?? this.round,
    crownRoadHolder: clearRoadHolder
        ? null
        : crownRoadHolder ?? this.crownRoadHolder,
    builders: builders ?? this.builders,
    catchupUsed: catchupUsed ?? this.catchupUsed,
    drawPiles: drawPiles ?? this.drawPiles,
    discardPiles: discardPiles ?? this.discardPiles,
    lastCardEvent: lastCardEvent ?? this.lastCardEvent,
    offers: offers ?? this.offers,
    tactical: clearTactical ? null : tactical ?? this.tactical,
    reactionsUsed: reactionsUsed ?? this.reactionsUsed,
    invasionAid: invasionAid ?? this.invasionAid,
    invasionInvitesFromEvent:
        invasionInvitesFromEvent ?? this.invasionInvitesFromEvent,
    raidPledgeFixFromEvent:
        raidPledgeFixFromEvent ?? this.raidPledgeFixFromEvent,
    pendingDiscards: pendingDiscards ?? this.pendingDiscards,
    events: events ?? this.events,
  );
}

/// Pure reducer: every state change is one validated event. Replay uses the
/// identical reducer, including seeded dice and Bandit theft selection.
class MatchEngine {
  static const bankSupply = 19;
  static const roadLimit = 15;
  static const roadCost = {Resource.wood: 1, Resource.brick: 1};
  static Map<Resource, int> effectiveRoadCost(MatchState s) =>
      s.current.level(StrategyDeck.innovation) >= s.balance.stoneworksTier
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
      cardDeckVersion: cardDeckVersion,
      raidInterval: raidInterval,
      turnOrder: turnOrder,
    );
    for (final event in events) {
      state = _apply(state, event, replaying: true);
    }
    return state;
  }

  static String exportReplay(MatchState s) => jsonEncode({
    'format': 'stone-and-banner-replay-v1',
    'invasionInvitesFromEvent': s.invasionInvitesFromEvent,
    'raidPledgeFixFromEvent': s.raidPledgeFixFromEvent,
    'cardDeckVersion': s.cardDeckVersion,
    'raidInterval': s.raidInterval,
    'turnOrder': s.turnOrder,
    'seed': s.seed,
    'boardSeed': s.board.seed,
    'balance': s.balance.toJson(),
    'names': [for (final p in s.players) p.id],
    'events': [for (final e in s.events) e.toJson()],
  });

  static MatchState importReplay(String json) {
    final value = jsonDecode(json) as Map<String, dynamic>;
    _require(
      value['format'] == 'stone-and-banner-replay-v1',
      'Unknown replay format.',
    );
    final names = (value['names'] as List).cast<String>();
    final events = (value['events'] as List).map((item) {
      final e = item as Map<String, dynamic>;
      final type = e['type'] as String;
      Resource resource(String key) => Resource.values.byName(e[key] as String);
      return switch (type) {
        'village' => PlaceVillage(e['vertex'] as int),
        'road' => PlaceRoad(e['edge'] as int),
        'upgrade' => UpgradeSite(e['vertex'] as int),
        'develop' => DevelopTown(
          StrategyDeck.values.byName(e['track'] as String),
        ),
        'fortify' => FortifyTown(e['vertex'] as int),
        'recruit' => RecruitGuard(e['vertex'] as int),
        'activate' => ActivateGuard(e['vertex'] as int),
        'promote' => PromoteGuard(e['vertex'] as int),
        'knightMove' => MoveGuard(e['from'] as int, e['to'] as int),
        'cardPlay' => PlayStrategyCard(
          e['hand'] as int,
          vertex: e['vertex'] as int?,
          tile: e['tile'] as int?,
          target: e['target'] as int?,
          give: e['give'] == null ? null : resource('give'),
          receive: e['receive'] == null ? null : resource('receive'),
        ),
        'cardDiscard' => DiscardStrategyCard(e['hand'] as int),
        'invasion' => const ResolveInvasion(),
        'roll' => RollDice(
          e['first'] as int,
          e['second'] as int,
          chooseDiscards: e['chooseDiscards'] == true,
        ),
        'resourceDiscard' => DiscardResources(e['player'] as int, {
          for (final entry in (e['goods'] as Map<String, dynamic>).entries)
            Resource.values.byName(entry.key): entry.value as int,
        }),
        'bandit' => MoveBandit(e['tile'] as int, victim: e['victim'] as int?),
        'bank' => BankExchange(
          resource('give'),
          resource('receive'),
          times: e['times'] as int? ?? 1,
        ),
        'offer' => ProposeTrade(
          e['target'] as int,
          resource('give'),
          e['giveCount'] as int,
          resource('want'),
          e['wantCount'] as int,
          counterOf: e['counterOf'] as int?,
          counterActor: e['counterActor'] as int?,
          giveBundle: decodeTradeBundle(e['giveBundle']),
          wantBundle: decodeTradeBundle(e['wantBundle']),
        ),
        'answer' => RespondTrade(
          e['player'] as int,
          e['accept'] as bool,
          offerId: e['offerId'] as int?,
        ),
        'withdraw' => WithdrawTrade(e['offerId'] as int),
        'tactical' => RespondTactical(
          e['windowId'] as int,
          e['player'] as int,
          TacticalChoice.values.byName(e['choice'] as String),
          cardIndex: e['cardIndex'] as int?,
          good: e['good'] == null ? null : resource('good'),
        ),
        'tacticalTimeout' => TimeoutTactical(
          e['windowId'] as int,
          e['player'] as int,
        ),
        'end' => const EndTurn(),
        _ => throw FormatException('Unknown event type.'),
      };
    });
    return replay(
      names,
      value['seed'] as int,
      events,
      boardSeed: value['boardSeed'] as int?,
      balance: MatchBalance.fromJson(value['balance'] as Map<String, dynamic>?),
      invasionInvitesFromEvent:
          value['invasionInvitesFromEvent'] as int? ?? events.length,
      // Preserve old recorded pledge responses; apply the fix after import.
      raidPledgeFixFromEvent:
          value['raidPledgeFixFromEvent'] as int? ?? events.length,
      cardDeckVersion: value['cardDeckVersion'] as int? ?? 1,
      // Missing on older replays: retain their original three-round rule.
      raidInterval: value['raidInterval'] as int? ?? 3,
      turnOrder: (value['turnOrder'] as List?)?.cast<int>(),
    );
  }

  static String snapshot(MatchState s) => jsonEncode({
    'pendingDiscards': {
      for (final entry in s.pendingDiscards.entries)
        '${entry.key}': entry.value,
    },
    'seed': s.seed,
    'balance': s.balance.toJson(),
    'phase': s.phase.name,
    'active': s.active,
    'turnOrder': s.turnOrder,
    'round': s.round,
    'step': s.setupStep,
    'pending': s.pendingVillage,
    'dice': s.dice,
    'rollCount': s.rollCount,
    'bandit': s.banditTile,
    'builders': s.builders.toList()..sort(),
    'holder': s.crownRoadHolder,
    'pressure': s.reaverPressure,
    'raidInterval': s.raidInterval,
    'invasions': s.invasions,
    'serial': s.turnSerial,
    'firstCapital': s.firstCapitalOwner,
    'lastInvasion': s.lastInvasion,
    'lastCardEvent': s.lastCardEvent,
    'drawPiles': {
      for (final track in StrategyDeck.values)
        track.name: s.drawPiles[track] ?? <int>[],
    },
    'discardPiles': {
      for (final track in StrategyDeck.values)
        track.name: s.discardPiles[track] ?? <int>[],
    },
    'forts': s.fortified.toList()..sort(),
    'scars': s.reaverScars.toList()..sort(),
    'reliefUsed': s.reliefUsed.toList()..sort(),
    'dryRolls': [for (var i = 0; i < s.players.length; i++) s.dryRolls[i] ?? 0],
    // Preserve the snapshot field consumed by older room clients.
    'knights': [
      for (final v in (s.guards.keys.toList()..sort()))
        [
          v,
          s.guards[v]!.owner,
          s.guards[v]!.rank.name,
          s.guards[v]!.active,
          s.guards[v]!.actedTurn,
        ],
    ],
    'catchup': s.catchupUsed.toList()..sort(),
    'bank': [for (final r in Resource.values) s.bank[r] ?? 0],
    'players': [
      for (final p in s.players)
        {
          'name': p.id,
          'resources': [for (final r in Resource.values) p.stores[r] ?? 0],
          'score': GameEngine.score(p),
          'honour': p.guardianHonour,
          'charters': p.charterPoints,
          'developments': [for (final t in StrategyDeck.values) p.level(t)],
          'cards': [
            for (final c in p.cards) [c.track.name, c.index],
          ],
        },
    ],
    'sites': [
      for (final key in (s.sites.keys.toList()..sort()))
        [key, s.sites[key]!.owner, s.sites[key]!.structure.name],
    ],
    'roads': [
      for (final key in (s.roads.keys.toList()..sort())) [key, s.roads[key]],
    ],
    'offers': [
      for (final o in s.offers)
        [
          o.id,
          o.proposer,
          o.target,
          o.give.name,
          o.giveCount,
          o.want.name,
          o.wantCount,
          o.isCounter,
          if (o.giveBundle != null ||
              o.wantBundle != null ||
              o.declinedBy.isNotEmpty) ...[
            encodeTradeBundle(o.gives),
            encodeTradeBundle(o.wants),
          ],
          if (o.declinedBy.isNotEmpty) o.declinedBy.toList()..sort(),
        ],
    ],
    'tactical': s.tactical == null
        ? null
        : [
            s.tactical!.id,
            s.tactical!.kind.name,
            s.tactical!.actor,
            s.tactical!.responders,
            s.tactical!.bandit?.toJson(),
            s.tactical!.card?.toJson(),
          ],
    'reactionsUsed': s.reactionsUsed.toList()..sort(),
    'invasionAid': s.invasionAid,
    'events': [for (final e in s.events) e.toJson()],
  });

  static int score(MatchState s, int player) =>
      GameEngine.score(s.players[player]) +
      (s.crownRoadHolder == player ? 2 : 0);

  static int? winner(MatchState s) {
    for (var i = 0; i < s.players.length; i++) {
      if (score(s, i) >= GameEngine.winningPoints) return i;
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
      final rate = dock.resource == null
          ? 3
          : give == dock.resource
          ? 2
          : 4;
      if (rate < dockRate) dockRate = rate;
    }
    final best = [for (var i = 0; i < s.players.length; i++) score(s, i)]
        .reduce((a, b) => a > b ? a : b);
    final commerce = s.players[player].level(StrategyDeck.commerce);
    if (commerce >= 4) {
      return dockRate < s.balance.guildRate ? dockRate : s.balance.guildRate;
    }
    if (commerce >= 2) {
      return dockRate < s.balance.marketRate ? dockRate : s.balance.marketRate;
    }
    final base = best - score(s, player) >= 3 && !s.catchupUsed.contains(player)
        ? s.balance.catchupRate
        : 4;
    return dockRate < base ? dockRate : base;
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
    return s.topology.vertices[vertex].edges.any((e) => s.roads[e] == s.active);
  }

  static bool legalRoad(MatchState s, int edge) {
    if (edge < 0 ||
        edge >= s.topology.edges.length ||
        s.roads.containsKey(edge)) {
      return false;
    }
    if (s.roads.values.where((p) => p == s.active).length >= roadLimit) {
      return false;
    }
    final e = s.topology.edges[edge];
    if (s.phase == MatchPhase.setupRoad) {
      return e.a == s.pendingVillage || e.b == s.pendingVillage;
    }
    if (s.phase != MatchPhase.actions || !affordable(s, effectiveRoadCost(s))) {
      return false;
    }
    bool linked(int vertex) {
      if (s.events.length >= s.invasionInvitesFromEvent) {
        if (s.guards[vertex] case final GuardPiece guard) {
          if (guard.owner != s.active) return false;
        }
      }
      if (s.sites[vertex] case final Site site) return site.owner == s.active;
      return s.topology.vertices[vertex].edges.any(
        (other) => s.roads[other] == s.active,
      );
    }

    return linked(e.a) || linked(e.b);
  }

  static bool legalUpgrade(MatchState s, int vertex) {
    if (s.phase != MatchPhase.actions) return false;
    final site = s.sites[vertex];
    if (site == null ||
        site.owner != s.active ||
        site.structure == Structure.capital) {
      return false;
    }
    return affordable(
      s,
      site.structure == Structure.village
          ? (s.reaverScars.contains(vertex) ? rebuildCost : townCost)
          : capitalCost,
    );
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
        affordable(s, activateCost);
  }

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

  static bool legalMoveGuard(MatchState s, int from, int to) {
    final guard = s.guards[from], occupant = s.guards[to];
    if (s.phase != MatchPhase.actions ||
        guard == null ||
        guard.owner != s.active ||
        !guard.active ||
        guard.actedTurn == s.turnSerial ||
        to < 0 ||
        to >= s.topology.vertices.length ||
        from == to ||
        s.sites.containsKey(to) ||
        (occupant != null &&
            (occupant.owner == s.active ||
                occupant.rank.strength >= guard.rank.strength))) {
      return false;
    }
    return s.topology.vertices[from].edges.any((id) {
      final edge = s.topology.edges[id];
      return s.roads[id] == s.active && (edge.a == to || edge.b == to);
    });
  }

  static List<int> legalGuardDestinations(MatchState s, int from) => [
    for (var v = 0; v < s.topology.vertices.length; v++)
      if (legalMoveGuard(s, from, v)) v,
  ];

  /// The fleet is as strong as the number of upgraded villages in play.
  /// Pressure determines *when* it attacks, not how hard it hits; a Village
  /// contributes nothing, and repeated invasions do not snowball its strength.
  static int invasionStrength(MatchState s) {
    final towns = s.sites.values
        .where((site) => site.structure != Structure.village)
        .length;
    // The first raid is the introductory difficulty. Subsequent raids need
    // stronger defence; no towns still means there is nothing to raid.
    return towns == 0
        ? 0
        : towns + (s.invasions > 0 ? s.balance.raidBonusAfterFirst : 0);
  }

  /// Uses the same immutable resolution as the recorded event. Aid may still
  /// change this forecast while a tactical window is open.
  static String invasionForecast(MatchState s) =>
      _resolveInvasion(s).lastInvasion;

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

  static List<int> legalEdges(MatchState s) => [
    for (var e = 0; e < s.topology.edges.length; e++)
      if (legalRoad(s, e)) e,
  ];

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
    final players = List<PlayerState>.of(s.players);
    var pile = List<int>.of(s.drawPiles[track] ?? []);
    var discards = List<int>.of(s.discardPiles[track] ?? []);
    var draws = 0;

    // Rotate the queue with the roller so an exhausted pile never privileges
    // a fixed seat index. Do not publish other players' private card names.
    for (var offset = 0; offset < players.length; offset++) {
      final seat = (s.active + offset) % players.length;
      final player = players[seat];
      if (player.level(track) < tier ||
          player.cards.length >= StrategyCards.handLimit) {
        continue;
      }
      if (pile.isEmpty && discards.isNotEmpty) {
        pile = _shuffle(
          discards,
          s.seed ^ (s.rollCount * 0x51ed270b) ^ track.index,
        );
        discards = [];
      }
      if (pile.isEmpty) break;
      final index = pile.removeLast();
      players[seat] = player.copyWith(
        cards: [
          ...player.cards,
          HeldCard(track, index, deckVersion: s.cardDeckVersion),
        ],
      );
      draws++;
    }
    final outcome = '$draws eligible draw(s)';
    return s.copyWith(
      players: players,
      drawPiles: {...s.drawPiles, track: pile},
      discardPiles: {...s.discardPiles, track: discards},
      lastCardEvent: '${track.name} · event $event · tier $tier: $outcome.',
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
      );
    }

    return linked(edge.a) || linked(edge.b);
  }

  /// UI presents these exact options; the reducer revalidates every event.
  /// Empty options never block End Turn or the explicit discard action.
  static List<PlayStrategyCard> legalCardPlays(MatchState s, int handIndex) {
    if (s.phase != MatchPhase.actions ||
        handIndex < 0 ||
        handIndex >= s.current.cards.length) {
      return [];
    }
    final card = s.current.cards[handIndex].definition;
    final choices = <PlayStrategyCard>[];
    void add({
      int? vertex,
      int? tile,
      int? target,
      Resource? give,
      Resource? receive,
    }) {
      choices.add(
        PlayStrategyCard(
          handIndex,
          vertex: vertex,
          tile: tile,
          target: target,
          give: give,
          receive: receive,
        ),
      );
    }

    switch (card.power) {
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

  static MatchState _playStrategyCard(MatchState s, PlayStrategyCard event) {
    final valid = legalCardPlays(s, event.handIndex).any(
      (option) => jsonEncode(option.toJson()) == jsonEncode(event.toJson()),
    );
    _require(valid, 'That Strategy Card or target is not legal.');
    final card = s.current.cards[event.handIndex].definition;
    final bank = Map<Resource, int>.of(s.bank);
    final players = List<PlayerState>.of(s.players);
    final stores = Map<Resource, int>.of(s.current.stores);
    final rewards = <Resource, int>{};
    switch (card.power) {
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
    }
    for (final reward in rewards.entries) {
      bank[reward.key] = bank[reward.key]! - reward.value;
      stores[reward.key] = (stores[reward.key] ?? 0) + reward.value;
    }
    players[s.active] = s.current.copyWith(stores: stores);
    s = s.copyWith(players: players, bank: bank);
    return _consumeCard(s, event.handIndex);
  }

  static (int, int) expectedDice(MatchState s) {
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
    if (s.pendingDiscards.isNotEmpty) {
      final seat = s.pendingDiscards.keys.first;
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
    final holder = tied.length == 1
        ? tied.single
        : tied.contains(s.crownRoadHolder)
        ? s.crownRoadHolder
        : null;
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
              final converted = level == 5 ? 2 : 1;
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
          leader - score(s, i) < 3) {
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
        bank[chosen] = bank[chosen]! - 1;
        final stores = Map<Resource, int>.of(players[i].stores);
        stores[chosen] = (stores[chosen] ?? 0) + 1;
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
    return 7 +
        forts * 2 +
        (p.level(StrategyDeck.governance) >= 3 ? 2 : 0) +
        (p.level(StrategyDeck.commerce) >= 3 ? 2 : 0);
  }

  static int resourceHandSize(MatchState s, int seat) =>
      s.players[seat].stores.values.fold<int>(0, (a, b) => a + b);

  static int discardCountOnSeven(MatchState s, int seat) {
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
    for (var i = 0; i < players.length; i++) {
      final p = players[i];
      final hand = Map<Resource, int>.of(p.stores);
      final total = Resource.values.fold<int>(
        0,
        (sum, r) => sum + (hand[r] ?? 0),
      );
      final forts = s.fortified.where((v) => s.sites[v]?.owner == i).length;
      final capacity =
          7 +
          forts * 2 +
          (p.level(StrategyDeck.governance) >= 3 ? 2 : 0) +
          (p.level(StrategyDeck.commerce) >= 3 ? 2 : 0);
      if (total <= capacity) continue;
      for (var count = total ~/ 2; count > 0; count--) {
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

  static MatchState _resolveInvasion(MatchState s) {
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
      } else {
        report = leaders.length == 1
            ? 'Defended $strength–$threat. ${s.players[leaders.single].id} has reached the Guardian\'s Honour limit; no more Renown awarded.'
            : 'Defended $strength–$threat. No sole Guard leader; no Honour awarded.';
      }
    } else {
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
    final power = s.current.cards[attack.handIndex].definition.power;
    final required = switch (power) {
      CardPower.seizeGood => 'boundary-dispute',
      CardPower.exhaust => 'defection',
      _ => '',
    };
    if (required.isEmpty) return [];
    return [
      for (var i = 0; i < s.players[player].cards.length; i++)
        if (s.players[player].cards[i].definition.id == required) i,
    ];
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
          vertex: s.guards[vertex]!.copyWith(active: false),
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
      return blocked ? s : _playStrategyCard(s, w.card!);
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

  static MatchState _apply(
    MatchState state,
    MatchEvent event, {
    bool replaying = false,
  }) {
    _require(
      state.phase != MatchPhase.finished && winner(state) == null,
      'Match is finished.',
    );
    _require(
      state.tactical == null ||
          event is RespondTactical ||
          event is TimeoutTactical,
      'Resolve or pass the tactical window first.',
    );
    _require(
      state.pendingDiscards.isEmpty || event is DiscardResources,
      'Choose resources to discard first.',
    );
    var s = state;

    if (event is DiscardResources) {
      final required = s.pendingDiscards[event.player];
      _require(
        required != null && event.player == s.actingSeat,
        'Not waiting for this player to discard.',
      );
      _require(
        event.goods.values.fold<int>(0, (a, b) => a + b) == required,
        'Discard exactly half your hand, rounded down.',
      );
      final hand = Map<Resource, int>.of(s.players[event.player].stores);
      final bank = Map<Resource, int>.of(s.bank);
      for (final entry in event.goods.entries) {
        _require(
          entry.value >= 0 && entry.value <= (hand[entry.key] ?? 0),
          'Invalid discard quantity.',
        );
        hand[entry.key] = (hand[entry.key] ?? 0) - entry.value;
        bank[entry.key] = (bank[entry.key] ?? 0) + entry.value;
      }
      final players = List<PlayerState>.of(s.players);
      players[event.player] = players[event.player].copyWith(stores: hand);
      s = s.copyWith(
        players: players,
        bank: bank,
        pendingDiscards: {...s.pendingDiscards}..remove(event.player),
      );
    } else if (event is RespondTactical || event is TimeoutTactical) {
      s = _react(s, event, replaying: replaying);
    } else if (event is PlaceVillage) {
      _require(
        legalVillage(s, event.vertex),
        'Village cannot be placed there.',
      );
      if (s.phase == MatchPhase.actions) s = _pay(s, villageCost);
      s = s.copyWith(
        sites: {
          ...s.sites,
          event.vertex: Site(
            s.active,
            s.phase == MatchPhase.setupVillage &&
                    s.setupStep >= s.players.length
                ? Structure.town
                : Structure.village,
          ),
        },
        phase: s.phase == MatchPhase.setupVillage
            ? MatchPhase.setupRoad
            : MatchPhase.actions,
        pendingVillage: s.phase == MatchPhase.setupVillage
            ? event.vertex
            : null,
        clearPendingVillage: s.phase != MatchPhase.setupVillage,
      );
      s = _recalculateRoads(_syncBuildings(s));
      if (state.phase == MatchPhase.setupVillage &&
          s.setupStep >= s.players.length) {
        s = _awardSetupGoods(s, event.vertex);
      }
    } else if (event is PlaceRoad) {
      _require(legalRoad(s, event.edge), 'Road must join your network.');
      final setup = s.phase == MatchPhase.setupRoad;
      if (!setup) s = _pay(s, effectiveRoadCost(s));
      s = s.copyWith(roads: {...s.roads, event.edge: s.active});
      s = _recalculateRoads(s);
      if (setup) {
        final next = s.setupStep + 1, count = s.players.length;
        final player =
            s.turnOrder[next >= count * 2
                ? 0
                : next < count
                ? next
                : count * 2 - 1 - next];
        s = s.copyWith(
          setupStep: next,
          active: player,
          clearPendingVillage: true,
          phase: next == count * 2 ? MatchPhase.roll : MatchPhase.setupVillage,
        );
      }
    } else if (event is UpgradeSite) {
      _require(legalUpgrade(s, event.vertex), 'Cannot upgrade that site.');
      final current = s.sites[event.vertex]!;
      final next = current.structure == Structure.village
          ? Structure.town
          : Structure.capital;
      s = _pay(
        s,
        next == Structure.town
            ? (s.reaverScars.contains(event.vertex) ? rebuildCost : townCost)
            : capitalCost,
      );
      final players = List<PlayerState>.of(s.players);
      var firstCapital = s.firstCapitalOwner;
      if (next == Structure.capital && firstCapital == null) {
        firstCapital = s.active;
        players[s.active] = s.current.copyWith(
          charterPoints: s.current.charterPoints + 1,
        );
      }
      s = _syncBuildings(
        s.copyWith(
          players: players,
          firstCapitalOwner: firstCapital,
          reaverScars: {...s.reaverScars}..remove(event.vertex),
          sites: {...s.sites, event.vertex: Site(s.active, next)},
        ),
      );
    } else if (event is DevelopTown) {
      _require(
        _canPayForDevelopment(s, event.track),
        'Cannot develop that track.',
      );
      // Recorded developments used to allow any owned Town or Capital.
      _require(
        replaying || developmentHexes(s, event.track, s.active).isNotEmpty,
        'Your Town or Capital must border the matching terrain.',
      );
      final level = s.current.level(event.track) + 1;
      s = _pay(s, developmentCost(s, event.track, level));
      final players = List<PlayerState>.of(s.players);
      players[s.active] = s.current.copyWith(
        developments: {...s.current.developments, event.track: level},
      );
      s = s.copyWith(players: players);
    } else if (event is FortifyTown) {
      _require(legalFort(s, event.vertex), 'Cannot fortify that Town.');
      s = _pay(s, fortCost);
      s = s.copyWith(fortified: {...s.fortified, event.vertex});
    } else if (event is RecruitGuard) {
      _require(legalRecruit(s, event.vertex), 'Cannot recruit there.');
      s = _pay(
        s,
        s.current.level(StrategyDeck.governance) >= 4
            ? {Resource.wool: 1}
            : recruitCost,
      );
      s = _recalculateRoads(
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
      _require(legalActivate(s, event.vertex), 'Cannot activate that Guard.');
      s = _pay(s, activateCost);
      s = s.copyWith(
        guards: {
          ...s.guards,
          event.vertex: s.guards[event.vertex]!.copyWith(active: true),
        },
      );
    } else if (event is PromoteGuard) {
      _require(legalPromote(s, event.vertex), 'Cannot promote that Guard.');
      final guard = s.guards[event.vertex]!;
      s = _pay(s, promotionCost(guard.rank));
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
      _require(
        legalMoveGuard(s, event.from, event.to),
        'Guard movement is not legal.',
      );
      final moving = s.guards[event.from]!;
      final guards = Map<int, GuardPiece>.of(s.guards)..remove(event.from);
      final displaced = guards.remove(event.to);
      if (displaced != null) {
        final choices =
            s.topology.vertices[event.to].edges
                .where((e) => s.roads[e] == displaced.owner)
                .map((e) {
                  final side = s.topology.edges[e];
                  return side.a == event.to ? side.b : side.a;
                })
                .where(
                  (v) =>
                      !guards.containsKey(v) &&
                      v != event.from &&
                      !s.sites.containsKey(v),
                )
                .toList()
              ..sort();
        if (choices.isNotEmpty) {
          guards[choices.first] = displaced.copyWith(active: false);
        }
      }
      guards[event.to] = moving.copyWith(actedTurn: s.turnSerial);
      s = _recalculateRoads(s.copyWith(guards: guards));
    } else if (event is ResolveInvasion) {
      _require(s.phase == MatchPhase.invasion, 'No Invasion to resolve.');
      s = _resolveInvasion(s);
      s = _recalculateRoads(s);
    } else if (event is RollDice) {
      _require(
        s.phase == MatchPhase.roll,
        'You can roll only once at turn start.',
      );
      final expected = expectedDice(s);
      _require(
        event.first == expected.$1 && event.second == expected.$2,
        'Dice must match the saved seed and roll index.',
      );
      final value = event.first + event.second;
      s = s.copyWith(
        dice: value,
        rollCount: s.rollCount + 1,
        phase: value == 7 ? MatchPhase.bandit : MatchPhase.actions,
      );
      if (value != 7) {
        s = _produce(s, value);
      } else {
        s =
            (event.chooseDiscards
                    ? s.copyWith(pendingDiscards: discardsOnSeven(s))
                    : _discardOnSeven(s))
                .copyWith(
                  reaverPressure:
                      s.reaverPressure + (s.raidInterval == 3 ? 1 : 0),
                );
      }
      s = _drawStrategy(s);
    } else if (event is MoveBandit) {
      _require(s.phase == MatchPhase.bandit, 'Bandit moves only after seven.');
      _require(
        event.tile >= 0 &&
            event.tile < s.board.tiles.length &&
            event.tile != s.banditTile,
        'Choose another tile.',
      );
      // Historical thefts remain valid when restoring older saved matches.
      final eligible = _banditVictims(s, event.tile, replaying: replaying);
      _require(
        replaying || eligible.isEmpty || event.victim != null,
        'Choose a player to rob.',
      );
      _require(
        event.victim == null || eligible.contains(event.victim),
        'Victim must have built after setup, have goods, and border the selected tile.',
      );
      s =
          event.victim != null &&
              (replaying && s.events.length < s.invasionInvitesFromEvent
                  ? !s.reactionsUsed.contains(event.victim!) &&
                        s.guards.values.any(
                          (k) => k.owner == event.victim && k.active,
                        )
                  : canIntercept(s, event.victim!, tile: event.tile))
          ? s.copyWith(
              tactical: TacticalWindow(
                s.events.length,
                TacticalKind.bandit,
                s.active,
                [event.victim!],
                bandit: event,
              ),
            )
          : _takeBandit(s, event);
    } else if (event is BankExchange) {
      _require(s.phase == MatchPhase.actions, 'Trade after rolling.');
      _require(event.give != event.receive, 'Choose different goods.');
      _require(
        event.receive.index < Resource.values.length &&
            event.give.index < Resource.values.length,
        'Unknown goods.',
      );
      _require(event.times >= 1 && event.times <= 99, 'Invalid bundle count.');
      final unitRate = tradeRate(s, s.active, event.give);
      final rate = unitRate * event.times;
      _require(
        (s.current.stores[event.give] ?? 0) >= rate,
        'Not enough goods.',
      );
      final commerce = s.current.level(StrategyDeck.commerce);
      final count = commerce >= 5
          ? s.balance.bazaarGoods
          : commerce >= 3 && event.receive == Resource.cloth
          ? 2
          : 1;
      final received = count * event.times;
      _require(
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
      final proposer = original == null
          ? s.active
          : original.target == -1
          ? (event.counterActor ?? -2)
          : original.target;
      _require(
        original == null ||
            original.proposer == s.active ||
            original.target == s.active ||
            // A standing broadcast may be countered on a recipient's own turn,
            // even when its original proposer is no longer active.
            (original.target == -1 && original.canRespond(proposer)),
        'Cannot counter an unrelated turn.',
      );
      _require(s.phase == MatchPhase.actions, 'Offer during your actions.');
      _require(
        proposer >= 0 &&
            proposer < s.players.length &&
            ((event.target == -1 && original == null) ||
                (event.target >= 0 &&
                    event.target < s.players.length &&
                    event.target != proposer)),
        'Choose another player.',
      );
      _require(
        event.gives.isNotEmpty &&
            event.wants.isNotEmpty &&
            [
              ...event.gives.values,
              ...event.wants.values,
            ].every((n) => n > 0) &&
            event.gives.keys.every((good) => !event.wants.containsKey(good)),
        'Invalid offer.',
      );
      _require(
        s.offers.every((o) => o.proposer != proposer),
        'One standing offer per player.',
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
        _require(originals.length == 1, 'Cannot counter this offer.');
        s = s.copyWith(offers: s.offers.where((o) => o.id != id).toList());
        counter = true;
      }
      _require(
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
      _require(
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
      _require(choices.isNotEmpty, 'Offer expired or was already answered.');
      final offer = choices.first;
      if (event.accept) {
        final seller = s.players[event.player];
        _require(
          canPayTrade(seller.stores, offer.wants),
          'Requested goods are no longer available. Decline instead.',
        );
        final buyers = s.players.toList();
        final proposer = buyers[offer.proposer];
        _require(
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
        s = s.copyWith(
          offers: s.offers.where((o) => o.id != offer.id).toList(),
        );
      }
    } else if (event is WithdrawTrade) {
      _require(s.phase == MatchPhase.actions, 'Withdraw on your turn.');
      final matches = s.offers
          .where((o) => o.id == event.offerId && o.proposer == s.active)
          .toList();
      _require(matches.length == 1, 'Not your outstanding offer.');
      s = s.copyWith(
        offers: s.offers.where((o) => o.id != event.offerId).toList(),
      );
    } else if (event is PlayStrategyCard) {
      final validated = _playStrategyCard(s, event);
      final power = s.current.cards[event.handIndex].definition.power;
      final target = power == CardPower.seizeGood
          ? event.target
          : power == CardPower.exhaust
          ? s.guards[event.vertex]?.owner
          : null;
      s = target != null && counterCards(s, target, event).isNotEmpty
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
      _require(s.phase == MatchPhase.actions, 'Discard after rolling.');
      _require(
        event.handIndex >= 0 && event.handIndex < s.current.cards.length,
        'Unknown card.',
      );
      s = _consumeCard(s, event.handIndex);
    } else if (event is EndTurn) {
      _require(s.phase == MatchPhase.actions, 'Roll and resolve Bandit first.');
      final next =
          s.turnOrder[(s.turnOrder.indexOf(s.active) + 1) % s.players.length];
      // Expire any offer when its proposer next receives the action turn.
      // Its target has necessarily had a full opportunity to accept.
      s = s.copyWith(
        offers: s.offers.where((o) => o.proposer != next).toList(),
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
          (aidCap == 0 || invasionStrength(s) - defenceStrength(s) <= aidCap) &&
          (s.events.length < s.raidPledgeFixFromEvent ||
              defenceStrength(s) + s.invasionAid < invasionStrength(s))) {
        // Include the current/human seat. No resources? They may pass.
        // Preserve the original response order for imported replay events.
        final inclusive = s.events.length >= s.invasionInvitesFromEvent;
        final responders = [
          for (
            var offset = inclusive ? 0 : 1;
            offset < s.players.length;
            offset++
          )
            if (inclusive || canAid(s, (s.active + offset) % s.players.length))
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
    if (winner(s) != null) s = s.copyWith(phase: MatchPhase.finished);
    return s.copyWith(events: [...s.events, event]);
  }
}
