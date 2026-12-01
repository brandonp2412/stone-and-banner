import 'dart:math';

import 'game.dart';

/// One stable personality per board seed and seat, shared by gameplay and emotes.
/// These are strategic preferences, not skill levels or changes to legality.
enum BotTemperament {
  friendly,
  playful,
  reserved,
  competitive;

  static BotTemperament seeded(int boardSeed, int seat) =>
      values[Random(boardSeed ^ ((seat + 1) * 7919)).nextInt(values.length)];

  double get rivalry => switch (this) {
    friendly => .35,
    playful => .85,
    reserved => .20,
    competitive => 1.35,
  };
  double get defence => switch (this) {
    friendly => 1.15,
    playful => .85,
    reserved => 1.35,
    competitive => 1.0,
  };
  double get tradeAppeal => switch (this) {
    friendly => 1.8,
    playful => 1.25,
    reserved => .85,
    competitive => .85,
  };
  int get tradeChance => switch (this) {
    friendly => 55,
    playful => 35,
    reserved => 15,
    competitive => 25,
  };
  double get tradeMinimum => switch (this) {
    friendly => .5,
    playful => .75,
    reserved => 1.25,
    competitive => 1.5,
  };
  double get offensiveCardWeight => switch (this) {
    friendly => .8,
    playful => 1.25,
    reserved => .65,
    competitive => 1.35,
  };
  double get expansion => switch (this) {
    friendly => 1.0,
    playful => 1.15,
    reserved => .85,
    competitive => 1.1,
  };
  StrategyDeck get preferredTrack => switch (this) {
    friendly => StrategyDeck.commerce,
    playful => StrategyDeck.innovation,
    reserved || competitive => StrategyDeck.governance,
  };
}
