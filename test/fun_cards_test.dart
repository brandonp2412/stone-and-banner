import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/advanced.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/cards.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/heuristic_ai.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/network/room_protocol.dart';

import 'strategy_cards_test.dart' as fixtures;

StrategyCard _card(String id) =>
    StrategyCards.funDefinitions.firstWhere((card) => card.id == id);

MatchState _holding(String id, {MatchState? from}) =>
    fixtures.holding(from ?? fixtures.prepared(cardDeckVersion: 5), _card(id));

MatchState _roundTrip(MatchState s) =>
    MatchEngine.importReplay(MatchEngine.exportReplay(s));

void main() {
  test('v5 keeps every v4 card position and adds the new cards', () {
    for (final track in StrategyDeck.values) {
      final old = StrategyCards.deckForVersion(track, 4);
      final deck = StrategyCards.deckForVersion(track, 5);
      expect(deck.take(old.length), old);
      expect(deck.skip(old.length).map((card) => card.id), [
        for (final card in StrategyCards.funDefinitions)
          if (card.track == track)
            for (var i = 0; i < card.copies; i++) card.id,
      ]);
    }
    expect(StrategyCards.currentVersion, 5);
    expect(StrategyCards.diceFor(2), (1, 1));
    expect(StrategyCards.diceFor(9), (3, 6));
    expect(StrategyCards.diceFor(12), (6, 6));
  });

  test('Loaded Dice is played before the roll and sets the total', () {
    var s = _holding('loaded-dice');
    expect(MatchEngine.legalCardPlays(s, 0), isEmpty, reason: 'after roll');
    s = s.copyWith(phase: MatchPhase.roll);
    final options = MatchEngine.legalCardPlays(s, 0);
    expect(options.map((o) => o.roll), [2, 3, 4, 5, 6, 8, 9, 10, 11, 12]);
    expect(
      (RoomProtocol.view(s, 0)['options'] as Map)['0'],
      contains(equals(options.first.toJson())),
    );
    s = MatchEngine.apply(s, options.firstWhere((o) => o.roll == 11));
    expect(s.current.cards, isEmpty);
    expect(s.riggedRoll, 11);
    expect(MatchEngine.legalCardPlays(s, 0), isEmpty);
    final (a, b) = MatchEngine.expectedDice(s);
    expect(a + b, 11);
    s = MatchEngine.roll(s);
    expect(s.dice, 11);
    expect(s.riggedRoll, isNull);
    expect(s.phase, MatchPhase.actions);
    fixtures.checkConservation(s);
  });

  test('Loaded Dice survives a replay round trip', () {
    var s = MatchEngine.newGame(['Ada', 'Ben', 'Cora'], 77, cardDeckVersion: 5);
    for (var i = 0; i < 6; i++) {
      s = MatchEngine.apply(
        s,
        PlaceVillage(MatchEngine.legalVertices(s).first),
      );
      s = MatchEngine.apply(s, PlaceRoad(MatchEngine.legalEdges(s).first));
    }
    // Give the first player a Loaded Dice by its deck position.
    final index = StrategyCards.deckForVersion(
      StrategyDeck.innovation,
      5,
    ).indexWhere((card) => card.id == 'loaded-dice');
    final players = s.players.toList();
    players[s.active] = s.current.copyWith(
      cards: [HeldCard(StrategyDeck.innovation, index, deckVersion: 5)],
    );
    final seeded = s.copyWith(players: players);
    final play = MatchEngine.legalCardPlays(seeded, 0).last;
    final played = MatchEngine.roll(MatchEngine.apply(seeded, play));
    expect(played.dice, play.roll);
    expect(RoomProtocol.eventFromJson(play.toJson()).toJson(), play.toJson());
  });

  test('Clerical Error swaps two movable numbers', () {
    var s = _holding('clerical-error');
    final options = MatchEngine.legalCardPlays(s, 0);
    expect(options, isNotEmpty);
    for (final option in options) {
      for (final tile in [option.tile!, option.otherTile!]) {
        final number = s.board.tiles[tile].productionNumber;
        expect(number, isNotNull);
        expect(StrategyCards.fixedNumbers, isNot(contains(number)));
      }
      expect(
        s.board.tiles[option.tile!].productionNumber,
        isNot(s.board.tiles[option.otherTile!].productionNumber),
      );
    }
    final play = options.first;
    final before = s.board.tiles;
    s = MatchEngine.apply(s, play);
    expect(
      s.board.tiles[play.tile!].productionNumber,
      before[play.otherTile!].productionNumber,
    );
    expect(
      s.board.tiles[play.otherTile!].productionNumber,
      before[play.tile!].productionNumber,
    );
    expect(s.board.tiles[play.tile!].land, before[play.tile!].land);
    final view = RoomProtocol.readView(RoomProtocol.view(s, 1));
    expect(
      view.board.tiles[play.tile!].productionNumber,
      before[play.otherTile!].productionNumber,
    );
    expect(RoomProtocol.eventFromJson(play.toJson()).toJson(), play.toJson());
  });

  test('Turncoat takes over a rival Guard next to your roads', () {
    var s = _holding('turncoat');
    final ownRoad = s.roads.entries.firstWhere((e) => e.value == 0).key;
    final edge = s.topology.edges[ownRoad];
    final spot = [edge.a, edge.b].firstWhere((v) => !s.sites.containsKey(v));
    final far = s.topology.vertices.firstWhere(
      (v) =>
          !s.sites.containsKey(v.id) &&
          !s.guards.containsKey(v.id) &&
          !v.edges.any((e) => s.roads[e] == 0),
    );
    s = s.copyWith(
      guards: {
        for (final entry in s.guards.entries)
          if (entry.value.owner != 1) entry.key: entry.value,
        spot: const GuardPiece(1, GuardRank.champion, true, -1),
        far.id: const GuardPiece(1, GuardRank.warden, true, -1),
      },
    );
    final options = MatchEngine.legalCardPlays(s, 0);
    expect(options.map((o) => (o.vertex, o.target)), [(spot, 1)]);
    s = MatchEngine.apply(s, options.single);
    final guard = s.guards[spot]!;
    expect(guard.owner, 0);
    expect(guard.rank, GuardRank.champion);
    expect(guard.active, isFalse);
    expect(s.guards[far.id]!.owner, 1);
  });

  test('Turncoat respects the three Guard limit', () {
    var s = _holding('turncoat');
    final free = [
      for (final v in s.topology.vertices)
        if (!s.sites.containsKey(v.id) &&
            !s.guards.containsKey(v.id) &&
            v.edges.any((e) => s.roads[e] == 0))
          v.id,
    ];
    s = s.copyWith(
      guards: {
        ...s.guards,
        free.first: const GuardPiece(0, GuardRank.sentinel, true, -1),
        free.last: const GuardPiece(1, GuardRank.sentinel, true, -1),
      },
    );
    expect(s.guards.values.where((g) => g.owner == 0).length, 3);
    expect(MatchEngine.legalCardPlays(s, 0), isEmpty);
  });

  test('Everybody Up activates every rested Guard', () {
    var s = _holding('everybody-up');
    expect(s.guards.values.any((g) => g.owner == 0 && !g.active), isTrue);
    final play = MatchEngine.legalCardPlays(s, 0).single;
    s = MatchEngine.apply(s, play);
    expect(
      s.guards.values.where((g) => g.owner == 0).every((g) => g.active),
      isTrue,
    );
    final allActive = fixtures.prepared(cardDeckVersion: 5);
    expect(
      MatchEngine.legalCardPlays(
        _holding(
          'everybody-up',
          from: allActive.copyWith(
            guards: {
              for (final entry in allActive.guards.entries)
                entry.key: entry.value.copyWith(active: true),
            },
          ),
        ),
        0,
      ),
      isEmpty,
    );
  });

  test('Cornered Market takes up to two of a good from every rival', () {
    var s = _holding('cornered-market');
    final players = s.players.toList();
    final bank = Map<Resource, int>.of(s.bank);
    // Cora keeps exactly one wool; the bank takes the rest back.
    final coraWool = players[2].stores[Resource.wool] ?? 0;
    players[2] = players[2].copyWith(
      stores: {...players[2].stores, Resource.wool: 1},
    );
    bank[Resource.wool] = bank[Resource.wool]! + coraWool - 1;
    s = s.copyWith(players: players, bank: bank);
    final benWool = s.players[1].stores[Resource.wool]!;
    expect(benWool, greaterThanOrEqualTo(2));
    final options = MatchEngine.legalCardPlays(s, 0);
    expect(options.map((o) => o.receive), Resource.values.take(5));
    final before = s.players[0].stores[Resource.wool]!;
    s = MatchEngine.apply(
      s,
      options.firstWhere((o) => o.receive == Resource.wool),
    );
    expect(s.players[0].stores[Resource.wool], before + 3);
    expect(s.players[1].stores[Resource.wool], benWool - 2);
    expect(s.players[2].stores[Resource.wool], 0);
    fixtures.checkConservation(s);
  });

  test('Mandatory Nap can counter a Turncoat', () {
    var s = _holding('turncoat');
    final ownRoad = s.roads.entries.firstWhere((e) => e.value == 0).key;
    final edge = s.topology.edges[ownRoad];
    final spot = [edge.a, edge.b].firstWhere((v) => !s.sites.containsKey(v));
    s = s.copyWith(
      guards: {
        ...s.guards,
        spot: const GuardPiece(1, GuardRank.warden, true, -1),
      },
    );
    final players = s.players.toList();
    final napIndex = StrategyCards.deckForVersion(
      StrategyDeck.governance,
      5,
    ).indexWhere((card) => card.id == 'defection');
    players[1] = players[1].copyWith(
      cards: [HeldCard(StrategyDeck.governance, napIndex, deckVersion: 5)],
    );
    s = s.copyWith(players: players);
    final play = MatchEngine.legalCardPlays(
      s,
      0,
    ).firstWhere((o) => o.vertex == spot);
    s = MatchEngine.apply(s, play);
    expect(s.tactical, isNotNull);
    expect(s.guards[spot]!.owner, 1);
  });

  test('bots play whole v5 matches with the new cards', () {
    const ai = HeuristicAi();
    var played = <String>{};
    for (final seed in [5, 12, 31]) {
      var s = MatchEngine.newGame(
        ['A', 'B', 'C', 'D'],
        seed,
        cardDeckVersion: 5,
      );
      for (
        var step = 0;
        step < 3000 && s.phase != MatchPhase.finished;
        step++
      ) {
        final event = ai.choose(s);
        if (event == null) break;
        if (event is PlayStrategyCard) {
          final hand = s.players[s.active].cards;
          if (event.handIndex < hand.length) {
            played.add(hand[event.handIndex].definition.id);
          }
        }
        s = MatchEngine.apply(s, event);
      }
      fixtures.checkConservation(s);
      expect(_roundTrip(s).events.length, s.events.length);
    }
    expect(
      played.intersection({
        for (final card in StrategyCards.funDefinitions) card.id,
      }),
      isNotEmpty,
    );
  });
}
