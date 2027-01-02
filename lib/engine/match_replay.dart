part of 'match.dart';

final _replayEventJson = Expando<String>();

String _encodeReplayEvent(MatchEvent event) {
  // A bundled proposal can reference caller-owned maps.
  if (event is ProposeTrade &&
      (event.giveBundle != null || event.wantBundle != null)) {
    return jsonEncode(event.toJson());
  }
  return _replayEventJson[event] ??= jsonEncode(event.toJson());
}

String _exportReplay(MatchState s) {
  final header = jsonEncode({
    'format': 'stone-and-banner-replay-v1',
    'invasionInvitesFromEvent': s.invasionInvitesFromEvent,
    'raidPledgeFixFromEvent': s.raidPledgeFixFromEvent,
    'raidTieCardsFromEvent': s.raidTieCardsFromEvent,
    'knightIsolationFromEvent': s.knightIsolationFromEvent,
    'weightedRaidsFromEvent': s.weightedRaidsFromEvent,
    'guardRulesFromEvent': s.guardRulesFromEvent,
    'cardDeckVersion': s.cardDeckVersion,
    'raidInterval': s.raidInterval,
    'turnOrder': s.turnOrder,
    'seed': s.seed,
    'boardSeed': s.board.seed,
    'balance': s.balance.toJson(),
    'names': [for (final p in s.players) p.id],
  });
  // Autosave writes the full replay. Encode each immutable event once while
  // preserving the JSON payload and order used by existing shares and saves.
  return (StringBuffer(header.substring(0, header.length - 1))
        ..write(',"events":[')
        ..writeAll(s.events.map(_encodeReplayEvent), ',')
        ..write(']}'))
      .toString();
}

MatchState _importReplay(String json) {
  final value = jsonDecode(json) as Map<String, dynamic>;
  MatchEngine._require(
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
        otherTile: e['otherTile'] as int?,
        roll: e['roll'] as int?,
      ),
      'cardDiscard' => DiscardStrategyCard(e['hand'] as int),
      'invasion' => const ResolveInvasion(),
      'roll' => RollDice(
        e['first'] as int,
        e['second'] as int,
        chooseDiscards: e['chooseDiscards'] == true,
        parallelDiscards: e['parallelDiscards'] == true,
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
        vertex: e['vertex'] as int?,
      ),
      'tacticalTimeout' => TimeoutTactical(
        e['windowId'] as int,
        e['player'] as int,
      ),
      'end' => EndTurn(expiresOffers: e['expiresOffers'] == true),
      _ => throw FormatException('Unknown event type.'),
    };
  });
  return MatchEngine.replay(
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
    raidTieCardsFromEvent:
        value['raidTieCardsFromEvent'] as int? ?? events.length,
    knightIsolationFromEvent:
        value['knightIsolationFromEvent'] as int? ?? events.length,
    weightedRaidsFromEvent:
        value['weightedRaidsFromEvent'] as int? ?? events.length,
    // Older saves keep their recorded pushes and thefts; new rules apply on.
    guardRulesFromEvent: value['guardRulesFromEvent'] as int? ?? events.length,
    cardDeckVersion: value['cardDeckVersion'] as int? ?? 1,
    // Missing on older replays: retain their original three-round rule.
    raidInterval: value['raidInterval'] as int? ?? 3,
    turnOrder: (value['turnOrder'] as List?)?.cast<int>(),
  );
}

String _snapshot(MatchState s) => jsonEncode(_snapshotData(s));

Map<String, dynamic> _snapshotData(
  MatchState s, {
  bool includeEvents = true,
}) => {
  if (s.parallelDiscards) 'parallelDiscards': true,
  'pendingDiscards': {
    for (final entry in s.pendingDiscards.entries) '${entry.key}': entry.value,
  },
  'seed': s.seed,
  'balance': s.balance.toJson(),
  'phase': s.phase.name,
  'active': s.active,
  'turnOrder': s.turnOrder.toList(),
  'round': s.round,
  'step': s.setupStep,
  'pending': s.pendingVillage,
  'dice': s.dice,
  if (s.riggedRoll != null) 'riggedRoll': s.riggedRoll,
  'tileNumbers': [for (final tile in s.board.tiles) tile.productionNumber],
  'rollCount': s.rollCount,
  'bandit': s.banditTile,
  'builders': s.builders.toList()..sort(),
  if (s.balance.discardConsecutiveSevenProtection)
    'lastSevenDiscarders': s.lastSevenDiscarders.toList()..sort(),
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
        if (s.guards[v]!.blocks > 0) s.guards[v]!.blocks,
      ],
  ],
  'catchup': s.catchupUsed.toList()..sort(),
  'bank': [for (final r in Resource.values) s.bank[r] ?? 0],
  'players': [
    for (final p in s.players)
      {
        'name': p.id,
        'resources': [for (final r in Resource.values) p.stores[r] ?? 0],
        'score': MatchEngine._scoreWithoutCrownRoad(s, p),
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
          s.tactical!.responders.toList(),
          s.tactical!.bandit?.toJson(),
          s.tactical!.card?.toJson(),
          if (s.tactical!.guardMove != null) s.tactical!.guardMove!.toJson(),
        ],
  'reactionsUsed': s.reactionsUsed.toList()..sort(),
  'invasionAid': s.invasionAid,
  'events': [
    if (includeEvents)
      for (final e in s.events) e.toJson(),
  ],
};
