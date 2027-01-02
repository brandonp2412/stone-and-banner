part of 'match.dart';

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
  bool get wantsAny => wantBundle?.isEmpty == true;
  String get wantsText =>
      wantsAny ? '$wantCount of anything' : tradeBundleText(wants);
}

enum TacticalKind { bandit, governance, invasion, retreat }

enum TacticalChoice { pass, intercept, counter, aid, retreat }

/// A server may emit timeout events; no device clocks affect the reducer.
class TacticalWindow {
  TacticalWindow(
    this.id,
    this.kind,
    this.actor,
    List<int> responders, {
    this.bandit,
    this.card,
    this.visibleCounterCardId,
    this.guardMove,
  }) : responders = List.unmodifiable(responders);
  final int id, actor;
  final TacticalKind kind;
  final List<int> responders;
  final MoveBandit? bandit;
  final PlayStrategyCard? card;

  /// The Guard move waiting for its pushed-off rival to pick a retreat.
  final MoveGuard? guardMove;
  // Derived by the host for the responder’s redacted network view only.
  final String? visibleCounterCardId;
  int get responder => responders.first;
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
    this.riggedRoll,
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
    Set<int> lastSevenDiscarders = const {},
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
    this.raidTieCardsFromEvent = 0,
    this.knightIsolationFromEvent = 0,
    this.weightedRaidsFromEvent = 0,
    this.guardRulesFromEvent = 0,
    Map<int, int> pendingDiscards = const {},
    this.parallelDiscards = false,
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
       lastSevenDiscarders = Set.unmodifiable(lastSevenDiscarders),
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

  /// Older recorded raids resolve without the tie reward.
  final int raidTieCardsFromEvent;

  /// Earlier replays may include construction beyond hostile guards or structures.
  final int knightIsolationFromEvent;

  /// Older recorded raids always hit the top-scoring Town or Capital owner.
  final int weightedRaidsFromEvent;

  /// Older recorded Guard pushes retreated without a choice, and Guards
  /// above Sentinel stopped a single theft.
  final int guardRulesFromEvent;
  final int? firstCapitalOwner;
  final String lastInvasion;
  final Map<Resource, int> bank;
  final MatchPhase phase;
  final int? pendingVillage, dice, crownRoadHolder;

  /// The dice total that a played Loaded Dice fixes for the next roll.
  final int? riggedRoll;

  /// Players who have built something after the free setup placements.
  final Set<int> builders;
  final Set<int> lastSevenDiscarders;
  final Set<int> catchupUsed;
  final Map<StrategyDeck, List<int>> drawPiles, discardPiles;
  final String lastCardEvent;
  final List<TradeProposal> offers;
  final TacticalWindow? tactical;
  final Set<int> reactionsUsed;
  final int invasionAid;
  final Map<int, int> pendingDiscards;
  final bool parallelDiscards;

  /// Nobody else plays until every owed discard is in. [parallelDiscards]
  /// only lets those players choose in any order.
  bool get blocksTurnForDiscard => pendingDiscards.isNotEmpty;
  bool canDiscard(int seat) =>
      pendingDiscards.containsKey(seat) &&
      (parallelDiscards || actingSeat == seat);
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
    int? riggedRoll,
    bool clearRiggedRoll = false,
    Board? board,
    int? rollCount,
    int? banditTile,
    int? round,
    int? crownRoadHolder,
    bool clearRoadHolder = false,
    Set<int>? builders,
    Set<int>? lastSevenDiscarders,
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
    int? raidTieCardsFromEvent,
    int? knightIsolationFromEvent,
    int? weightedRaidsFromEvent,
    int? guardRulesFromEvent,
    Map<int, int>? pendingDiscards,
    bool? parallelDiscards,
    List<MatchEvent>? events,
  }) => MatchState(
    seed: seed,
    cardDeckVersion: cardDeckVersion ?? this.cardDeckVersion,
    balance: balance,
    board: board ?? this.board,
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
    riggedRoll: clearRiggedRoll ? null : riggedRoll ?? this.riggedRoll,
    rollCount: rollCount ?? this.rollCount,
    banditTile: banditTile ?? this.banditTile,
    round: round ?? this.round,
    crownRoadHolder: clearRoadHolder
        ? null
        : crownRoadHolder ?? this.crownRoadHolder,
    builders: builders ?? this.builders,
    lastSevenDiscarders: lastSevenDiscarders ?? this.lastSevenDiscarders,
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
    raidTieCardsFromEvent: raidTieCardsFromEvent ?? this.raidTieCardsFromEvent,
    knightIsolationFromEvent:
        knightIsolationFromEvent ?? this.knightIsolationFromEvent,
    weightedRaidsFromEvent:
        weightedRaidsFromEvent ?? this.weightedRaidsFromEvent,
    guardRulesFromEvent: guardRulesFromEvent ?? this.guardRulesFromEvent,
    pendingDiscards: pendingDiscards ?? this.pendingDiscards,
    parallelDiscards: parallelDiscards ?? this.parallelDiscards,
    events: events ?? this.events,
  );
}
