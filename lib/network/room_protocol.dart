import '../engine/advanced.dart';
import '../engine/balance.dart';
import '../engine/board.dart';
import '../engine/cards.dart';
import '../engine/game.dart';
import '../engine/match.dart';

/// Wire format is a view, never a canonical reducer state or replay.
abstract final class RoomProtocol {
  /// Show public actions without leaking random seeds, concealed card indices,
  /// opponents' discarded goods, or private strategy-card details.
  static Map<String, Object?> _visibleEvent(MatchEvent event, int viewer) {
    return switch (event) {
      RollDice() ||
      PlaceVillage() ||
      PlaceRoad() ||
      UpgradeSite() ||
      MoveBandit() ||
      BankExchange() ||
      DevelopTown() ||
      FortifyTown() ||
      RecruitGuard() ||
      ActivateGuard() ||
      PromoteGuard() ||
      MoveGuard() ||
      ResolveInvasion() ||
      EndTurn() ||
      RespondTrade() ||
      WithdrawTrade() ||
      TimeoutTactical() => event.toJson(),
      // Trade proposals are already present in the shared offers snapshot.
      // Keep their event details so both proposer and recipient receive cues.
      ProposeTrade() => event.toJson(),
      RespondTactical() => {
        'type': 'tactical',
        'windowId': event.windowId,
        'player': event.player,
        'choice': event.choice.name,
        'cardIndex': null,
        'good': null,
        // Where a pushed Guard retreats is public, like the move itself.
        if (event.vertex != null) 'vertex': event.vertex,
      },
      PlayStrategyCard() => {
        'type': 'cardPlay',
        'hand': -1,
        'vertex': null,
        'tile': null,
        'target': event.target,
        'give': null,
        'receive': null,
        // A loaded roll is announced to the table.
        if (event.roll != null) 'roll': event.roll,
      },
      DiscardStrategyCard() => {'type': 'cardDiscard', 'hand': -1},
      DiscardResources() when event.player == viewer => event.toJson(),
      _ => {'type': 'redacted'},
    };
  }

  static Map<String, dynamic> view(MatchState state, int seat) {
    final data = MatchEngine.roomSnapshotData(state);
    data['seed'] = 0; // The secret seed governs dice, theft and hidden decks.
    data['cardDeckVersion'] = state.cardDeckVersion;
    final pendingAttack = state.tactical?.card;
    if (pendingAttack != null && state.tactical!.responder == seat) {
      data['counterCardId'] = MatchEngine.counterCardId(state, pendingAttack);
    }
    data['boardTiles'] = [
      for (final t in state.board.tiles)
        [t.position.q, t.position.r, t.land.name, t.productionNumber],
    ];
    data['events'] = <Object>[]; // Never transmit the private replay.
    // A bounded public event tail drives multiplayer animations and feedback.
    // Keep the original sequence count so UI deltas preserve event ordering.
    data['publicEvents'] = [
      for (final event in state.events.skip(
        state.events.length > 96 ? state.events.length - 96 : 0,
      ))
        _visibleEvent(event, seat),
    ];
    data['drawPiles'] = <String, Object>{};
    data['discardPiles'] = <String, Object>{};
    data['eventCount'] = state.events.length;
    data['handCounts'] = [for (final p in state.players) p.cards.length];
    final players = data['players'] as List;
    for (var i = 0; i < players.length; i++) {
      if (i == seat) continue;
      final other = players[i] as Map<String, dynamic>;
      other['resources'] = List.filled(Resource.values.length, 0);
      other['cards'] = <Object>[];
    }
    data['victims'] = <String, Object>{
      if (seat == state.active && state.phase == MatchPhase.bandit)
        for (var t = 0; t < state.board.tiles.length; t++)
          '$t': MatchEngine.banditVictims(state, t),
    };
    data['options'] = <String, Object>{
      if (seat == state.active &&
          (state.phase == MatchPhase.actions ||
              state.phase == MatchPhase.roll) &&
          state.tactical == null)
        for (var i = 0; i < state.current.cards.length; i++)
          '$i': [
            for (final event in MatchEngine.legalCardPlays(state, i))
              event.toJson(),
          ],
    };
    return data;
  }

  static MatchState readView(
    Map<String, dynamic> data, {
    MatchState? previous,
  }) {
    List<dynamic> list(String key) => data[key] as List<dynamic>;
    int number(String key) => data[key] as int;
    final tiles = [
      for (final item in list('boardTiles'))
        HexTile(
          HexCoord((item as List)[0] as int, item[1] as int),
          Land.values.byName(item[2] as String),
          item[3] as int?,
        ),
    ];
    // The wire board is immutable for the lifetime of a match. Reuse the
    // exact decoded board and topology when all public tiles still match:
    // otherwise each update invalidates expensive terrain/token GPU caches.
    final priorBoard = previous?.board;
    final unchanged =
        priorBoard != null &&
        priorBoard.seed == 0 &&
        priorBoard.tiles.length == tiles.length &&
        Iterable<int>.generate(tiles.length)
            .every((index) => priorBoard.tiles[index] == tiles[index]);
    final board = unchanged ? priorBoard : Board(0, tiles);
    final topology = unchanged ? previous!.topology : BoardTopology(board);
    final publicTail = (data['publicEvents'] as List? ?? const []);
    final publicCount = data['eventCount'] as int? ?? 0;
    final redactedPrefix = publicCount > publicTail.length
        ? publicCount - publicTail.length
        : 0;
    final initialPlayers = [
      for (final raw in list('players'))
        PlayerState(
          id: (raw as Map)['name'] as String,
          stores: {
            for (var i = 0; i < Resource.values.length; i++)
              Resource.values[i]: (raw['resources'] as List)[i] as int,
          },
          guardianHonour: raw['honour'] as int,
          charterPoints: raw['charters'] as int,
          developments: {
            for (var i = 0; i < StrategyDeck.values.length; i++)
              StrategyDeck.values[i]: (raw['developments'] as List)[i] as int,
          },
          cards: [
            for (final c in raw['cards'] as List)
              HeldCard(
                StrategyDeck.values.byName((c as List)[0] as String),
                c[1] as int,
                deckVersion: data['cardDeckVersion'] as int? ?? 1,
              ),
          ],
        ),
    ];
    // Keep unchanged public pieces identical as well. The passive board's
    // repaint predicate can then distinguish inventory/clock updates from
    // actual map edits without weakening equality elsewhere in the engine.
    Site readSite(List raw) {
      final vertex = raw[0] as int;
      final owner = raw[1] as int;
      final structure = Structure.values.byName(raw[2] as String);
      final prior = unchanged ? previous!.sites[vertex] : null;
      if (prior != null &&
          prior.owner == owner &&
          prior.structure == structure) {
        return prior;
      }
      return Site(owner, structure);
    }

    GuardPiece readGuard(List raw) {
      final vertex = raw[0] as int;
      final owner = raw[1] as int;
      final rank = GuardRank.values.byName(raw[2] as String);
      final active = raw[3] as bool;
      final actedTurn = raw[4] as int;
      final blocks = raw.length > 5 ? raw[5] as int : 0;
      final prior = unchanged ? previous!.guards[vertex] : null;
      if (prior != null &&
          prior.owner == owner &&
          prior.rank == rank &&
          prior.active == active &&
          prior.actedTurn == actedTurn &&
          prior.blocks == blocks) {
        return prior;
      }
      return GuardPiece(owner, rank, active, actedTurn, blocks: blocks);
    }

    final sites = <int, Site>{
      for (final raw in list('sites')) (raw as List)[0] as int: readSite(raw),
    };
    final players = [
      for (var i = 0; i < initialPlayers.length; i++)
        initialPlayers[i].copyWith(
          buildings: [
            for (final site in sites.values)
              if (site.owner == i) site.structure,
          ],
        ),
    ];
    final tacticalData = data['tactical'] as List?;
    final tactical = switch (true) {
      _ when tacticalData == null => null,
      _ => TacticalWindow(
        tacticalData[0] as int,
        TacticalKind.values.byName(tacticalData[1] as String),
        tacticalData[2] as int,
        (tacticalData[3] as List).cast<int>(),
        bandit: tacticalData[4] == null
            ? null
            : eventFromJson(Map<String, dynamic>.from(tacticalData[4] as Map))
                  as MoveBandit,
        visibleCounterCardId: data['counterCardId'] as String?,
        card: tacticalData[5] == null
            ? null
            : eventFromJson(Map<String, dynamic>.from(tacticalData[5] as Map))
                  as PlayStrategyCard,
        guardMove: tacticalData.length < 7 || tacticalData[6] == null
            ? null
            : eventFromJson(Map<String, dynamic>.from(tacticalData[6] as Map))
                  as MoveGuard,
      ),
    };
    return MatchState(
      events: [
        for (var i = 0; i < redactedPrefix; i++) const RedactedNetworkEvent(),
        for (final raw in publicTail)
          if ((raw as Map)['type'] == 'redacted')
            const RedactedNetworkEvent()
          else
            eventFromJson(Map<String, dynamic>.from(raw)),
      ],
      parallelDiscards: data['parallelDiscards'] == true,
      pendingDiscards: {
        for (final entry
            in ((data['pendingDiscards'] as Map<String, dynamic>?) ?? {})
                .entries)
          int.parse(entry.key): entry.value as int,
      },
      seed: 0,
      balance: data['balance'] is Map<String, dynamic>
          ? MatchBalance.fromJson(data['balance'] as Map<String, dynamic>)
          : const MatchBalance(),
      cardDeckVersion: data['cardDeckVersion'] as int? ?? 1,
      builders: (data['builders'] as List? ?? const []).cast<int>().toSet(),
      lastSevenDiscarders: (data['lastSevenDiscarders'] as List? ?? const [])
          .cast<int>()
          .toSet(),
      board: board,
      topology: topology,
      players: players,
      sites: sites,
      roads: {
        for (final r in list('roads')) (r as List)[0] as int: r[1] as int,
      },
      bank: {
        for (var i = 0; i < Resource.values.length; i++)
          Resource.values[i]: list('bank')[i] as int,
      },
      phase: MatchPhase.values.byName(data['phase'] as String),
      active: number('active'),
      turnOrder: (data['turnOrder'] as List?)?.cast<int>(),
      setupStep: number('step'),
      pendingVillage: data['pending'] as int?,
      dice: data['dice'] as int?,
      rollCount: number('rollCount'),
      banditTile: number('bandit'),
      round: number('round'),
      crownRoadHolder: data['holder'] as int?,
      guards: {
        for (final k in list('knights')) (k as List)[0] as int: readGuard(k),
      },
      fortified: list('forts').cast<int>().toSet(),
      reaverScars: list('scars').cast<int>().toSet(),
      dryRolls: {
        for (var i = 0; i < players.length; i++) i: list('dryRolls')[i] as int,
      },
      reliefUsed: list('reliefUsed').cast<int>().toSet(),
      reaverPressure: number('pressure'),
      raidInterval: data['raidInterval'] as int? ?? 3,
      invasions: number('invasions'),
      turnSerial: number('serial'),
      firstCapitalOwner: data['firstCapital'] as int?,
      lastInvasion: data['lastInvasion'] as String,
      lastCardEvent: data['lastCardEvent'] as String,
      catchupUsed: list('catchup').cast<int>().toSet(),
      offers: [
        for (final o in list('offers'))
          TradeProposal(
            (o as List)[0] as int,
            o[1] as int,
            o[2] as int,
            Resource.values.byName(o[3] as String),
            o[4] as int,
            Resource.values.byName(o[5] as String),
            o[6] as int,
            isCounter: o[7] as bool,
            giveBundle: o.length > 8 ? decodeTradeBundle(o[8]) : null,
            wantBundle: o.length > 9 ? decodeTradeBundle(o[9]) : null,
            declinedBy: o.length > 10
                ? (o[10] as List).cast<int>().toSet()
                : const <int>{},
          ),
      ],
      tactical: tactical,
      reactionsUsed: list('reactionsUsed').cast<int>().toSet(),
      invasionAid: number('invasionAid'),
    );
  }

  static MatchEvent eventFromJson(Map<String, dynamic> e) {
    Resource good(String key) => Resource.values.byName(e[key] as String);
    int intAt(String key) => e[key] as int;
    return switch (e['type']) {
      'village' => PlaceVillage(intAt('vertex')),
      'road' => PlaceRoad(intAt('edge')),
      'upgrade' => UpgradeSite(intAt('vertex')),
      'roll' => RollDice(
        intAt('first'),
        intAt('second'),
        parallelDiscards: e['parallelDiscards'] == true,
      ),
      'resourceDiscard' => DiscardResources(intAt('player'), {
        for (final entry in (e['goods'] as Map<String, dynamic>).entries)
          Resource.values.byName(entry.key): entry.value as int,
      }),
      'bandit' => MoveBandit(intAt('tile'), victim: e['victim'] as int?),
      'bank' => BankExchange(
        good('give'),
        good('receive'),
        times: e['times'] as int? ?? 1,
      ),
      'offer' => ProposeTrade(
        intAt('target'),
        good('give'),
        intAt('giveCount'),
        good('want'),
        intAt('wantCount'),
        counterOf: e['counterOf'] as int?,
        counterActor: e['counterActor'] as int?,
        giveBundle: decodeTradeBundle(e['giveBundle']),
        wantBundle: decodeTradeBundle(e['wantBundle']),
      ),
      'answer' => RespondTrade(
        intAt('player'),
        e['accept'] as bool,
        offerId: e['offerId'] as int?,
      ),
      'withdraw' => WithdrawTrade(intAt('offerId')),
      'tactical' => RespondTactical(
        intAt('windowId'),
        intAt('player'),
        TacticalChoice.values.byName(e['choice'] as String),
        cardIndex: e['cardIndex'] as int?,
        good: e['good'] == null ? null : good('good'),
        vertex: e['vertex'] as int?,
      ),
      'tacticalTimeout' => TimeoutTactical(intAt('windowId'), intAt('player')),
      'develop' => DevelopTown(
        StrategyDeck.values.byName(e['track'] as String),
      ),
      'fortify' => FortifyTown(intAt('vertex')),
      'recruit' => RecruitGuard(intAt('vertex')),
      'activate' => ActivateGuard(intAt('vertex')),
      'promote' => PromoteGuard(intAt('vertex')),
      'knightMove' => MoveGuard(intAt('from'), intAt('to')),
      'invasion' => const ResolveInvasion(),
      'cardPlay' => PlayStrategyCard(
        intAt('hand'),
        vertex: e['vertex'] as int?,
        tile: e['tile'] as int?,
        target: e['target'] as int?,
        give: e['give'] == null ? null : good('give'),
        receive: e['receive'] == null ? null : good('receive'),
        otherTile: e['otherTile'] as int?,
        roll: e['roll'] as int?,
      ),
      'cardDiscard' => DiscardStrategyCard(intAt('hand')),
      'end' => EndTurn(expiresOffers: e['expiresOffers'] == true),
      _ => throw const FormatException('Unknown room event.'),
    };
  }
}
