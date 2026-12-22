import '../engine/board.dart';
import '../engine/cards.dart';
import '../engine/match.dart';
import 'labels.dart';

/// One or two plain sentences on what a strategy card does, written from its
/// power and numbers so every name and deck version reads the same way.
String cardSummary(StrategyCard card) {
  String goods(Map<Resource, int> goods) => [
    for (final entry in goods.entries)
      '${entry.value} ${entry.key.displayName}',
  ].join(' and ');
  final round = MatchEngine.offensiveEarliestRound(card.power);
  final cost = goods(StrategyCards.offensiveCost(card.power));
  return switch (card.power) {
    CardPower.fixedGoods => 'Take ${goods(card.goods)} from the bank.',
    CardPower.chooseBasic =>
      card.amount == 1
          ? 'Take 1 basic good of your choice from the bank.'
          : 'Pick a basic good and take ${card.amount} of it from the bank.',
    CardPower.chooseCommodity => 'Take 1 paper, cloth or coin from the bank.',
    CardPower.freeRoad => 'Build a road connected to your network for free.',
    CardPower.freeFort => 'Fortify one of your Towns or Capitals for free.',
    CardPower.swap =>
      'Give the bank 1 of your goods and take 1 different good back.',
    CardPower.portSwap =>
      'Give the bank 1 paper, cloth or coin and take 2 of one basic good.',
    CardPower.leverageSwap =>
      'Give the bank 2 of one basic good and take 1 paper, cloth or coin.',
    CardPower.activate => 'Activate one of your inactive Guards for free.',
    CardPower.promote => 'Promote one of your active Guards a rank for free.',
    CardPower.exhaust => 'Make one active rival Guard inactive.',
    CardPower.moveBandit =>
      'Move the Bandit to another hex without stealing anything.',
    CardPower.seizeGood =>
      'Pick a rival and take 1 good of your choice from them.',
    CardPower.massRaid => 'Take 1 random good from every rival who has one.',
    CardPower.massExhaust =>
      'Pick a hex. Every active rival Guard on its corners becomes inactive.',
    CardPower.sabotageRoad =>
      'From round $round, pay $cost to remove a rival road. Roads next to '
          'their active Guards or Fortifications are safe, and they always '
          'keep two roads.',
    CardPower.razeVillage =>
      'From round $round, pay $cost to destroy a rival village. Villages '
          'next to their active Guards are safe, and they always keep two '
          'settlements.',
    CardPower.siege =>
      'From round $round, pay $cost to destroy a rival Town or Capital. '
          'Fortified ones and those next to their active Guards are safe.',
    CardPower.setRoll =>
      'Play before you roll. Pick the total the dice will show, from 2 to 12 '
          'but not 7.',
    CardPower.swapNumbers =>
      'Swap the numbers on two hexes. The 2, 6, 8 and 12 cannot move.',
    CardPower.turncoat =>
      'Take over a rival Guard next to one of your roads. It keeps its rank '
          'and starts inactive.',
    CardPower.rallyAll => 'Activate all of your inactive Guards for free.',
    CardPower.monopoly =>
      'Name a basic good. Every rival gives you up to 2 of it.',
    CardPower.annex =>
      'From round $round, pay $cost to take a rival village or Town near '
          'your road. Fortified ones and those next to their active Guards '
          'are safe.',
  };
}
