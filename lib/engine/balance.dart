/// Immutable, replayed rule parameters for controlled balance experiments.
class MatchBalance {
  const MatchBalance({
    this.reworkedRealmRewards = false,
    this.realmRebalance = false,
    this.capstoneBasicBonus = 1,
    this.catchupRate = 3,
    this.reliefRolls = 3,
    this.stoneworksTier = 2,
    this.innovationTier2Paper = 1,
    this.marketRate = 3,
    this.guildRate = 2,
    this.bazaarGoods = 2,
    this.raidBonusAfterFirst = 1,
    this.guardianHonourCap = 2,
    this.raidAidCap = 2,
    this.discardConsecutiveSevenProtection = false,
    this.baseHandCapacity = 7,
    this.renownTarget = 15,
  }) : assert(catchupRate >= 2 && catchupRate <= 4),
       assert(reliefRolls >= 2 && reliefRolls <= 4),
       assert(stoneworksTier >= 2 && stoneworksTier <= 3),
       assert(innovationTier2Paper >= 0 && innovationTier2Paper <= 1),
       assert(marketRate >= 3 && marketRate <= 4),
       assert(guildRate >= 2 && guildRate <= 3),
       assert(bazaarGoods >= 1 && bazaarGoods <= 2),
       assert(raidBonusAfterFirst >= 0 && raidBonusAfterFirst <= 2),
       assert(guardianHonourCap >= 0 && guardianHonourCap <= 5),
       assert(raidAidCap >= 0 && raidAidCap <= 2),
       assert(baseHandCapacity >= 7 && baseHandCapacity <= 9),
       assert(renownTarget >= 15 && renownTarget <= 17);

  final bool reworkedRealmRewards;

  /// Innovation III safe hand, Innovation V and Governance V Renown, and free
  /// Guard activation at Governance IV. Older replays keep the old rules.
  final bool realmRebalance;

  /// 0 preserves historical conversion; 1 rewards basic goods at max tier.
  final int capstoneBasicBonus;
  final int catchupRate;
  final int reliefRolls;
  final int stoneworksTier;
  final int innovationTier2Paper;
  final int marketRate, guildRate, bazaarGoods;

  /// Extra raid strength after the first invasion; zero means old rules.
  final int raidBonusAfterFirst;

  /// Max Honour points from defences; zero means old unlimited rules.
  final int guardianHonourCap;

  /// Shared emergency defence per raid. Zero preserves uncapped aid.
  final int raidAidCap;

  /// Players who discarded on the previous seven skip the next discard.
  final bool discardConsecutiveSevenProtection;
  final int baseHandCapacity, renownTarget;

  static const previousBaseline = MatchBalance(reworkedRealmRewards: true);
  static const baseline = MatchBalance(
    reworkedRealmRewards: true,
    discardConsecutiveSevenProtection: true,
    baseHandCapacity: 8,
    renownTarget: 17,
    realmRebalance: true,
  );
  static const legacy = MatchBalance(
    capstoneBasicBonus: 0,
    raidBonusAfterFirst: 0,
    guardianHonourCap: 0,
    raidAidCap: 0,
  );
  static const enhancedTrade = MatchBalance(
    reworkedRealmRewards: true,
    catchupRate: 2,
  );
  static const earlierRelief = MatchBalance(
    reworkedRealmRewards: true,
    reliefRolls: 2,
  );
  static const slowerStoneworks = MatchBalance(
    reworkedRealmRewards: true,
    stoneworksTier: 3,
  );
  static const cheaperStoneworks = MatchBalance(
    reworkedRealmRewards: true,
    innovationTier2Paper: 0,
  );
  static const slowerGuild = MatchBalance(
    reworkedRealmRewards: true,
    guildRate: 3,
  );
  static const slowerMarket = MatchBalance(
    reworkedRealmRewards: true,
    marketRate: 4,
  );

  Map<String, int> toJson() => {
    if (reworkedRealmRewards) 'reworkedRealmRewards': 1,
    if (realmRebalance) 'realmRebalance': 1,
    'capstoneBasicBonus': capstoneBasicBonus,
    'catchupRate': catchupRate,
    'reliefRolls': reliefRolls,
    'stoneworksTier': stoneworksTier,
    'innovationTier2Paper': innovationTier2Paper,
    'marketRate': marketRate,
    'guildRate': guildRate,
    'bazaarGoods': bazaarGoods,
    'raidBonusAfterFirst': raidBonusAfterFirst,
    'guardianHonourCap': guardianHonourCap,
    if (raidAidCap > 0) 'raidAidCap': raidAidCap,
    if (discardConsecutiveSevenProtection)
      'discardConsecutiveSevenProtection': 1,
    if (baseHandCapacity != 7) 'baseHandCapacity': baseHandCapacity,
    if (renownTarget != 15) 'renownTarget': renownTarget,
  };

  factory MatchBalance.fromJson(Map<String, dynamic>? json) {
    // Older saved games predate these rules; keep their replays deterministic.
    if (json == null) return legacy;
    int read(String key, int fallback, int minimum, int maximum) {
      final value = json[key] ?? fallback;
      if (value is! int || value < minimum || value > maximum) {
        throw FormatException('Invalid balance parameter: $key');
      }
      return value;
    }

    return MatchBalance(
      reworkedRealmRewards: read('reworkedRealmRewards', 0, 0, 1) == 1,
      realmRebalance: read('realmRebalance', 0, 0, 1) == 1,
      capstoneBasicBonus: read('capstoneBasicBonus', 0, 0, 1),
      catchupRate: read('catchupRate', 3, 2, 4),
      reliefRolls: read('reliefRolls', 3, 2, 4),
      stoneworksTier: read('stoneworksTier', 2, 2, 3),
      innovationTier2Paper: read('innovationTier2Paper', 1, 0, 1),
      marketRate: read('marketRate', 3, 3, 4),
      guildRate: read('guildRate', 2, 2, 3),
      bazaarGoods: read('bazaarGoods', 2, 1, 2),
      raidBonusAfterFirst: read('raidBonusAfterFirst', 0, 0, 2),
      guardianHonourCap: read('guardianHonourCap', 0, 0, 5),
      raidAidCap: read('raidAidCap', 0, 0, 2),
      discardConsecutiveSevenProtection:
          read('discardConsecutiveSevenProtection', 0, 0, 1) == 1,
      baseHandCapacity: read('baseHandCapacity', 7, 7, 9),
      renownTarget: read('renownTarget', 15, 15, 17),
    );
  }
}
