import 'board.dart';
import 'game.dart';

enum CardPower {
  fixedGoods,
  chooseBasic,
  chooseCommodity,
  freeRoad,
  freeFort,
  swap,
  portSwap,
  leverageSwap,
  activate,
  promote,
  exhaust,
  moveBandit,
  seizeGood,
  massRaid,
  massExhaust,
  sabotageRoad,
  razeVillage,
  siege,
  annex,
  setRoll,
  swapNumbers,
  turncoat,
  rallyAll,
  monopoly,
}

class StrategyCard {
  const StrategyCard(
    this.id,
    this.name,
    this.track,
    this.power,
    this.description, {
    this.copies = 2,
    this.amount = 1,
    this.goods = const {},
  });

  final String id, name, description;
  final StrategyDeck track;
  final CardPower power;
  final int copies, amount;
  final Map<Resource, int> goods;
}

class HeldCard {
  const HeldCard(this.track, this.index, {this.deckVersion = 2});
  final StrategyDeck track;
  final int index;
  final int deckVersion;

  StrategyCard get definition =>
      StrategyCards.deckForVersion(track, deckVersion)[index];
}

abstract final class StrategyCards {
  static const handLimit = 4;
  static const currentVersion = 5;
  static const definitions = <StrategyCard>[
    StrategyCard(
      'forecast',
      'Forecast',
      StrategyDeck.innovation,
      CardPower.chooseBasic,
      'Study the next harvest: claim one available basic good.',
    ),
    StrategyCard(
      'surveyor',
      'Surveyor',
      StrategyDeck.innovation,
      CardPower.freeRoad,
      'Lay one connected road without paying its building cost.',
    ),
    StrategyCard(
      'efficient-plans',
      'Efficient Plans',
      StrategyDeck.innovation,
      CardPower.fixedGoods,
      'Recover one wood and one brick from the bank.',
      goods: {Resource.wood: 1, Resource.brick: 1},
    ),
    StrategyCard(
      'public-health',
      'Public Health',
      StrategyDeck.innovation,
      CardPower.fixedGoods,
      'Distribute one wheat and one sheep from shared stock.',
      goods: {Resource.wheat: 1, Resource.wool: 1},
    ),
    StrategyCard(
      'bountiful-harvest',
      'Bountiful Harvest',
      StrategyDeck.innovation,
      CardPower.chooseBasic,
      'Gather two of one basic good while stock lasts.',
      amount: 2,
    ),
    StrategyCard(
      'prospecting',
      'Prospecting',
      StrategyDeck.innovation,
      CardPower.fixedGoods,
      'Extract two ore from the bank.',
      goods: {Resource.ore: 2},
    ),
    StrategyCard(
      'fortification-plans',
      'Fortification Plans',
      StrategyDeck.innovation,
      CardPower.freeFort,
      'Reinforce one of your Towns or Capitals without cost.',
    ),
    StrategyCard(
      'master-smith',
      'Master Smith',
      StrategyDeck.innovation,
      CardPower.fixedGoods,
      'Reclaim one ore and one brick for construction.',
      goods: {Resource.ore: 1, Resource.brick: 1},
    ),
    StrategyCard(
      'chronicle',
      'Chronicle',
      StrategyDeck.innovation,
      CardPower.fixedGoods,
      'Collect one paper and one coin.',
      copies: 1,
      goods: {Resource.paper: 1, Resource.coin: 1},
    ),
    StrategyCard(
      'trailblazers',
      'Trailblazers',
      StrategyDeck.innovation,
      CardPower.freeRoad,
      'Extend your road network by one connected edge.',
      copies: 1,
    ),

    StrategyCard(
      'caravan-expedition',
      'Caravan Expedition',
      StrategyDeck.commerce,
      CardPower.chooseBasic,
      'Bring two of one basic good home from market.',
      amount: 2,
    ),
    StrategyCard(
      'open-routes',
      'Open Routes',
      StrategyDeck.commerce,
      CardPower.swap,
      'Exchange one of your goods for a different bank good.',
    ),
    StrategyCard(
      'port-exchange',
      'Port Exchange',
      StrategyDeck.commerce,
      CardPower.portSwap,
      'Exchange one commodity for two basic goods of one kind.',
    ),
    StrategyCard(
      'trade-leverage',
      'Trade Leverage',
      StrategyDeck.commerce,
      CardPower.leverageSwap,
      'Exchange two basic goods of one kind for one commodity.',
    ),
    StrategyCard(
      'resource-levy',
      'Resource Levy',
      StrategyDeck.commerce,
      CardPower.chooseBasic,
      'Collect one available basic good.',
    ),
    StrategyCard(
      'commodity-levy',
      'Commodity Levy',
      StrategyDeck.commerce,
      CardPower.chooseCommodity,
      'Collect one paper, cloth or coin from the bank.',
    ),
    StrategyCard(
      'market-festival',
      'Market Festival',
      StrategyDeck.commerce,
      CardPower.fixedGoods,
      'Receive one wheat and one sheep.',
      goods: {Resource.wheat: 1, Resource.wool: 1},
    ),
    StrategyCard(
      'crossroads',
      'Crossroads',
      StrategyDeck.commerce,
      CardPower.fixedGoods,
      'Receive one wood and one brick.',
      goods: {Resource.wood: 1, Resource.brick: 1},
    ),
    StrategyCard(
      'ledger-house',
      'Ledger House',
      StrategyDeck.commerce,
      CardPower.fixedGoods,
      'Receive one cloth and one wheat.',
      goods: {Resource.cloth: 1, Resource.wheat: 1},
    ),

    StrategyCard(
      'marshal',
      'Marshal',
      StrategyDeck.governance,
      CardPower.activate,
      'Activate one rested friendly Guard at no cost.',
    ),
    StrategyCard(
      'founding-charter',
      'Founding Charter',
      StrategyDeck.governance,
      CardPower.fixedGoods,
      'Secure one coin and one brick for the frontier.',
      goods: {Resource.coin: 1, Resource.brick: 1},
    ),
    StrategyCard(
      'defection',
      'Defection',
      StrategyDeck.governance,
      CardPower.exhaust,
      'Stand down an opposing active Guard.',
    ),
    StrategyCard(
      'boundary-dispute',
      'Boundary Dispute',
      StrategyDeck.governance,
      CardPower.moveBandit,
      'Reassign the Bandit to any other tile without theft.',
    ),
    StrategyCard(
      'political-pressure',
      'Political Pressure',
      StrategyDeck.governance,
      CardPower.seizeGood,
      'Compel another player to surrender one chosen good.',
    ),
    StrategyCard(
      'supply-raid',
      'Supply Raid',
      StrategyDeck.governance,
      CardPower.seizeGood,
      'Intercept one good from a rival store.',
    ),
    StrategyCard(
      'informant',
      'Informant',
      StrategyDeck.governance,
      CardPower.chooseCommodity,
      'Procure one available commodity.',
    ),
    StrategyCard(
      'rally',
      'Rally',
      StrategyDeck.governance,
      CardPower.promote,
      'Promote an active friendly Guard without cost.',
    ),
    StrategyCard(
      'tribute',
      'Tribute',
      StrategyDeck.governance,
      CardPower.fixedGoods,
      'Claim one coin and one wood from stock.',
      goods: {Resource.coin: 1, Resource.wood: 1},
    ),
  ];

  // Additions are appended AFTER every legacy card per track, preserving
  // historical hand indexes and the deterministic shuffle in v1 replays.
  // New local/LAN games opt in through cardDeckVersion=2.
  static const extraDefinitions = <StrategyCard>[
    StrategyCard(
      'road-to-nowhere',
      'Road to Nowhere',
      StrategyDeck.innovation,
      CardPower.freeRoad,
      'Build one connected road on a glowing map edge for free. A government project, somehow under budget.',
      copies: 1,
    ),
    StrategyCard(
      'castle-of-spite',
      'Spite Castle',
      StrategyDeck.innovation,
      CardPower.freeFort,
      'Fortify one of your Towns or Capitals for free. Your rivals will hate the view.',
      copies: 1,
    ),
    StrategyCard(
      'hostile-takeover',
      'Hostile Takeover',
      StrategyDeck.commerce,
      CardPower.seizeGood,
      'Choose a rival and steal one good of your choice from their stores.',
      copies: 1,
    ),
    StrategyCard(
      'royal-audit',
      'The Royal Audit',
      StrategyDeck.governance,
      CardPower.massRaid,
      'The tax office is furious: seize one random good from EVERY rival.',
      copies: 1,
    ),
    StrategyCard(
      'mass-suspension',
      'Mass Suspension',
      StrategyDeck.governance,
      CardPower.massExhaust,
      'Choose a map hex to exhaust every opposing Guard on its corners.',
      copies: 1,
    ),
    StrategyCard(
      'sheep-napping',
      'The Great Sheep-Napping',
      StrategyDeck.governance,
      CardPower.seizeGood,
      'Choose a rival and one resource to steal from them. Sheep may be involved.',
      copies: 1,
    ),
  ];

  static final Map<StrategyDeck, List<StrategyCard>> _decks = {
    for (final track in StrategyDeck.values)
      track: List.unmodifiable([
        for (final definition in definitions)
          if (definition.track == track)
            for (var i = 0; i < definition.copies; i++) definition,
      ]),
  };

  static final Map<StrategyDeck, List<StrategyCard>> _expandedDecks = {
    for (final track in StrategyDeck.values)
      track: List.unmodifiable([
        ..._decks[track]!,
        for (final definition in extraDefinitions)
          if (definition.track == track)
            for (var i = 0; i < definition.copies; i++) definition,
      ]),
  };

  // Preserve physical card indexes and keep old matches on their original rules.
  static const _redesigns = <String, (String, String, CardPower?)>{
    'forecast': (
      'Weather by Committee',
      'Take one available basic good from the bank. The committee predicts it with absolute confidence.',
      null,
    ),
    'efficient-plans': (
      'It Was Like That When We Got Here',
      'Take one wood and one brick from the bank. The missing materials were never there.',
      null,
    ),
    'fortification-plans': (
      'The Neighbours Can Cope',
      'Reinforce one of your Towns or Capitals for free. The objections have been filed under landscaping.',
      null,
    ),
    'road-to-nowhere': (
      'Failed Inspection',
      'Exhaust one active rival Guard. The helmet was on backwards.',
      CardPower.exhaust,
    ),
    'castle-of-spite': (
      'Spite Castle',
      'Reinforce one of your Towns or Capitals for free. Put the ugliest wall on the side they can see.',
      null,
    ),
    'open-routes': (
      'No Receipt, No Problem',
      'Swap one good for a different bank good. Apparently it was a gift.',
      null,
    ),
    'resource-levy': (
      'They Moved the Tollbooth',
      'Move the Bandit to another hex without stealing. The new location was chosen after extensive consultation with nobody.',
      CardPower.moveBandit,
    ),
    'hostile-takeover': (
      'Everything Must Go',
      'Steal one good of your choice from a rival. Their closing-down sale starts with you.',
      null,
    ),
    'defection': (
      'Mandatory Nap',
      'Exhaust one active rival Guard. Tuck them in before you leave.',
      null,
    ),
    'boundary-dispute': (
      'Forwarding Address',
      'Move the Bandit to another hex without stealing. The neighbours can sign for him.',
      null,
    ),
    'political-pressure': (
      'Show Us the Receipts',
      'Steal one good of your choice from a rival. It was a very short inquiry.',
      null,
    ),
    'supply-raid': (
      'Emergency Snack Fund',
      'Take two of one basic good from the bank. Put it down as a matter of national security.',
      CardPower.chooseBasic,
    ),
    'royal-audit': (
      'The Royal Audit',
      'Steal one random good from every rival who has one. Everyone gets a commemorative receipt.',
      null,
    ),
    'mass-suspension': (
      'The Whole Squad Is Grounded',
      'Choose a hex and exhaust every active rival Guard on its corners. Nobody is getting their sword back until Monday.',
      null,
    ),
    'sheep-napping': (
      'The Great Sheep-Napping',
      'Steal one good of your choice from a rival. The sheep have asked for a lawyer.',
      null,
    ),
  };

  static StrategyCard _redesigned(StrategyCard original) {
    final redesign = _redesigns[original.id];
    if (redesign == null) return original;
    final (name, description, power) = redesign;
    return StrategyCard(
      original.id,
      name,
      original.track,
      power ?? original.power,
      description,
      copies: original.copies,
      amount: original.id == 'supply-raid' ? 2 : original.amount,
      goods: original.goods,
    );
  }

  static final _redesignedDefinitions = {
    for (final card in [...definitions, ...extraDefinitions])
      card.id: _redesigned(card),
  };

  static final _redesignedDecks = {
    for (final track in StrategyDeck.values)
      track: List<StrategyCard>.unmodifiable(
        expandedDeck(track).map((card) => _redesignedDefinitions[card.id]!),
      ),
  };

  static const offensiveDefinitions = <StrategyCard>[
    StrategyCard(
      'road-sabotage',
      'Road Sabotage',
      StrategyDeck.innovation,
      CardPower.sabotageRoad,
      'From round 5, remove a rival road. Protected roads, roads supporting a lone Guard, and a rival’s last two roads are immune. Cost: one brick. Nearby active Guards and Fortifications protect targets. One attack per turn; Mandatory Nap can counter without charging the attacker’s goods.',
      copies: 2,
    ),
    StrategyCard(
      'village-raid',
      'Village Raid',
      StrategyDeck.governance,
      CardPower.razeVillage,
      'From round 8, destroy an unprotected rival village. The rival must retain two settlements. Cost: one ore. Nearby active Guards and Fortifications protect targets. One attack per turn; Mandatory Nap can counter without charging the attacker’s goods.',
      copies: 2,
    ),
    StrategyCard(
      'siege-engine',
      'Siege Engine',
      StrategyDeck.governance,
      CardPower.siege,
      'From round 15, destroy an unprotected rival town or capital. The rival must retain two settlements. Cost: two ore and one coin. Nearby active Guards and Fortifications protect targets. One attack per turn; Mandatory Nap can counter without charging the attacker’s goods.',
      copies: 1,
    ),
    StrategyCard(
      'annexation',
      'Annexation',
      StrategyDeck.commerce,
      CardPower.annex,
      'From round 12, take an unprotected rival village or town on or one junction away from your road. The rival must retain two settlements. Cost: one cloth and one coin. Nearby active Guards and Fortifications protect targets. One attack per turn; Mandatory Nap can counter without charging the attacker’s goods.',
      copies: 1,
    ),
  ];

  /// Version 5 adds cards inspired by classic tabletop favourites. They are
  /// appended after every older card of their track, so earlier hands and
  /// replays keep their indexes.
  static const funDefinitions = <StrategyCard>[
    StrategyCard(
      'loaded-dice',
      'Loaded Dice',
      StrategyDeck.innovation,
      CardPower.setRoll,
      'Play before you roll and pick the total the dice will show. Nobody in this kingdom checks the dice.',
      copies: 2,
    ),
    StrategyCard(
      'clerical-error',
      'Clerical Error',
      StrategyDeck.innovation,
      CardPower.swapNumbers,
      'Swap the numbers on two hexes. The 2, 6, 8 and 12 are nailed down. The map office regrets nothing.',
      copies: 1,
    ),
    StrategyCard(
      'cornered-market',
      'Cornered Market',
      StrategyDeck.commerce,
      CardPower.monopoly,
      'Name a basic good. Every rival hands you up to two of it. You call it a fair price.',
      copies: 1,
    ),
    StrategyCard(
      'turncoat',
      'Turncoat',
      StrategyDeck.governance,
      CardPower.turncoat,
      'A rival Guard beside your roads joins you with its rank and starts rested. The pay is better, apparently.',
      copies: 1,
    ),
    StrategyCard(
      'everybody-up',
      'Everybody Up',
      StrategyDeck.governance,
      CardPower.rallyAll,
      'Activate all of your rested Guards for free. The bugle is very loud.',
      copies: 1,
    ),
  ];

  /// Numbers a Clerical Error may not move.
  static const fixedNumbers = {2, 6, 8, 12};

  /// The dice that show [total] when Loaded Dice sets it.
  static (int, int) diceFor(int total) {
    final first = total > 7 ? total - 6 : 1;
    return (first, total - first);
  }

  static bool isOffensive(CardPower power) => const {
    CardPower.sabotageRoad,
    CardPower.razeVillage,
    CardPower.siege,
    CardPower.annex,
  }.contains(power);

  static Map<Resource, int> offensiveCost(CardPower power) => switch (power) {
    CardPower.sabotageRoad => {Resource.brick: 1},
    CardPower.razeVillage => {Resource.ore: 1},
    CardPower.siege => {Resource.ore: 2, Resource.coin: 1},
    CardPower.annex => {Resource.cloth: 1, Resource.coin: 1},
    _ => const {},
  };

  static final _offensiveDecks = {
    for (final track in StrategyDeck.values)
      track: List<StrategyCard>.unmodifiable([
        ..._redesignedDecks[track]!,
        for (final card in offensiveDefinitions)
          if (card.track == track)
            for (var i = 0; i < card.copies; i++) card,
      ]),
  };

  static final _funDecks = {
    for (final track in StrategyDeck.values)
      track: List<StrategyCard>.unmodifiable([
        ..._offensiveDecks[track]!,
        for (final card in funDefinitions)
          if (card.track == track)
            for (var i = 0; i < card.copies; i++) card,
      ]),
  };

  static List<StrategyCard> deck(StrategyDeck track) => _decks[track]!;
  static List<StrategyCard> expandedDeck(StrategyDeck track) =>
      _expandedDecks[track]!;
  static List<StrategyCard> deckForVersion(StrategyDeck track, int version) =>
      switch (version) {
        >= 5 => _funDecks[track]!,
        4 => _offensiveDecks[track]!,
        3 => _redesignedDecks[track]!,
        2 => expandedDeck(track),
        _ => deck(track),
      };
}
