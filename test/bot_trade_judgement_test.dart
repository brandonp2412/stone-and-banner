import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/ai.dart';
import 'package:stone_and_banner/engine/ai_turn_coordinator.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/heuristic_ai.dart';
import 'package:stone_and_banner/engine/match.dart';

const _seeds = [117, 203, 305, 411, 523, 631, 733, 859];
const _wood = Resource.wood,
    _brick = Resource.brick,
    _wheat = Resource.wheat,
    _wool = Resource.wool,
    _ore = Resource.ore,
    _coin = Resource.coin;

MatchState _hand(MatchState state, int seat, Map<Resource, int> goods) {
  final bank = Map<Resource, int>.of(state.bank);
  final old = state.players[seat].stores;
  for (final good in Resource.values) {
    bank[good] = bank[good]! + (old[good] ?? 0) - (goods[good] ?? 0);
  }
  final players = state.players.toList();
  players[seat] = players[seat].copyWith(stores: goods);
  return state.copyWith(players: players, bank: bank);
}

/// The first action phase of a three-bot game on [seed].
MatchState _actions(int seed) {
  const ai = HeuristicAi();
  var state = MatchEngine.newGame(
    ['Ada', 'Ben', 'Cora'],
    seed,
    boardSeed: seed * 7 + 11,
  );
  while (state.phase != MatchPhase.roll) {
    state = MatchEngine.apply(state, ai.choose(state)!);
  }
  final (a, b) = MatchEngine.expectedDice(state);
  state = MatchEngine.apply(state, RollDice(a, b));
  while (state.phase != MatchPhase.actions ||
      state.tactical != null ||
      state.blocksTurnForDiscard) {
    state = MatchEngine.apply(state, ai.choose(state)!);
  }
  return state;
}

/// How many of the seeded boards have the next seat take the offer.
int _takers(
  Map<Resource, int> responderHand,
  Map<Resource, int> gives,
  Map<Resource, int> wants, {
  bool skipping = false,
  bool fromPerson = true,
}) {
  var yes = 0;
  for (final seed in _seeds) {
    var state = _actions(seed);
    final proposer = state.active;
    final responder = (proposer + 1) % state.players.length;
    state = _hand(state, proposer, gives);
    state = _hand(state, responder, responderHand);
    state = MatchEngine.apply(
      state,
      ProposeTrade(
        responder,
        gives.keys.first,
        gives.values.first,
        wants.keys.first,
        wants.values.first,
        giveBundle: gives,
        wantBundle: wants,
      ),
    );
    final ai = HeuristicAi(
      trades: !skipping,
      humanSeats: fromPerson ? {proposer} : const {},
    );
    if (ai.answerOffer(state, responder, state.offers.single).accept) yes++;
  }
  return yes;
}

void main() {
  // Offers like these were refused in Brandon's match history.
  final good =
      <String, (Map<Resource, int>, Map<Resource, int>, Map<Resource, int>)>{
        '3 wood for one of two wheat': (
          {_brick: 2, _wheat: 2, _ore: 1},
          {_wood: 3},
          {_wheat: 1},
        ),
        '2 coin for one of four wheat': (
          {_wheat: 4, _ore: 2, _brick: 1},
          {_coin: 2},
          {_wheat: 1},
        ),
        '2 brick for the only wood': (
          {_ore: 4, _wood: 1, _wheat: 2, _coin: 2},
          {_brick: 2},
          {_wood: 1},
        ),
        'brick and 2 wool for one of two wheat': (
          {_ore: 1, _wood: 1, _wheat: 2, _coin: 2},
          {_brick: 1, _wool: 2},
          {_wheat: 1},
        ),
        'paper for a fourth wheat': (
          {_brick: 2, _wool: 3, _ore: 1, _wheat: 4},
          {Resource.paper: 1},
          {_wheat: 1},
        ),
      };
  final bad =
      <String, (Map<Resource, int>, Map<Resource, int>, Map<Resource, int>)>{
        'one wool for two ore': ({_ore: 2, _wheat: 1}, {_wool: 1}, {_ore: 2}),
        'a coin for wheat a town needs': (
          {_wheat: 2, _ore: 3},
          {_coin: 1},
          {_wheat: 1},
        ),
        'a cloth for the last wheat': (
          {_wheat: 1, _wood: 1, _brick: 1, _wool: 1},
          {Resource.cloth: 1},
          {_wheat: 1},
        ),
      };

  group('bots take offers that clearly help them', () {
    for (final entry in good.entries) {
      test(entry.key, () {
        final (hand, gives, wants) = entry.value;
        expect(_takers(hand, gives, wants), greaterThanOrEqualTo(7));
      });
    }
  });

  group('bots refuse offers that cost them', () {
    for (final entry in bad.entries) {
      test(entry.key, () {
        final (hand, gives, wants) = entry.value;
        expect(_takers(hand, gives, wants), 0);
      });
    }
  });

  test('skipping bot turns still answers a person, but not another bot', () {
    final (hand, gives, wants) = good['2 coin for one of four wheat']!;
    expect(_takers(hand, gives, wants, skipping: true), _seeds.length);
    expect(_takers(hand, gives, wants, skipping: true, fromPerson: false), 0);
  });

  test('while skipping, a bot can only offer to the people at the table', () {
    var state = _actions(117);
    state = _hand(state, state.active, {_wheat: 4, _ore: 3, _wood: 2});
    final view = AiActionAdapter.observe(
      state,
      state.active,
      trades: false,
      partners: {(state.active + 1) % 3},
    );
    final offers = view.legalActions.whereType<ProposeTrade>().toList();
    expect(offers, isNotEmpty);
    expect(
      offers.every((offer) => offer.target == (state.active + 1) % 3),
      isTrue,
    );
  });

  test('skipped bots rarely offer the person, and only generous trades', () {
    const person = HeuristicAi();
    const quiet = HeuristicAi(trades: false, humanSeats: {0});
    var botTurns = 0, offers = 0, botTrades = 0;
    for (final seed in [7100, 7141, 7182, 7223, 7264, 7305]) {
      var s = MatchEngine.newGame(
        ['Pat', 'Ben', 'Cora', 'Dee'],
        seed,
        boardSeed: seed * 5 + 3,
      );
      var serial = -1;
      for (
        var step = 0;
        step < 6000 && s.phase != MatchPhase.finished;
        step++
      ) {
        if (s.phase == MatchPhase.actions && s.turnSerial != serial) {
          serial = s.turnSerial;
          if (s.active != 0) botTurns++;
        }
        final acting = AiTurnCoordinator.actingSeat(s, (_) => true);
        MatchEvent event;
        if (acting != s.actingSeat) {
          final offer = s.offers.firstWhere(
            (o) => o.proposer == s.active && o.canRespond(acting),
          );
          event = AiActionAdapter.settleTradeResponse(
            s,
            (acting == 0 ? person : quiet).answerOffer(s, acting, offer),
          );
          if ((event as RespondTrade).accept &&
              acting != 0 &&
              offer.proposer != 0) {
            botTrades++;
          }
        } else {
          event = (s.actingSeat == 0 ? person : quiet).choose(s)!;
        }
        if (event is ProposeTrade && event.counterOf == null && s.active != 0) {
          offers++;
          expect(event.target, 0);
          expect(
            event.gives.values.fold<int>(0, (a, b) => a + b),
            greaterThan(event.wants.values.fold<int>(0, (a, b) => a + b)),
          );
        }
        s = MatchEngine.apply(s, event);
      }
    }
    expect(botTrades, 0);
    expect(offers, greaterThan(0));
    expect(offers / botTurns, lessThan(.05));
  });
}
