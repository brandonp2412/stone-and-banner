part of 'match.dart';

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
  const RollDice(
    this.first,
    this.second, {
    this.chooseDiscards = true,
    this.parallelDiscards = false,
  });
  final bool chooseDiscards, parallelDiscards;
  final int first, second;
  @override
  Map<String, Object?> toJson() => {
    'type': 'roll',
    'chooseDiscards': chooseDiscards,
    if (parallelDiscards) 'parallelDiscards': true,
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
  bool get wantsAny => wantBundle?.isEmpty == true;
  String get wantsText =>
      wantsAny ? '$wantCount of anything' : tradeBundleText(wants);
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
    this.vertex,
  });
  final int windowId, player;
  final TacticalChoice choice;
  final int? cardIndex;
  final Resource? good;

  /// The junction a pushed-off Guard retreats to.
  final int? vertex;
  @override
  Map<String, Object?> toJson() => {
    'type': 'tactical',
    'windowId': windowId,
    'player': player,
    'choice': choice.name,
    'cardIndex': cardIndex,
    'good': good?.name,
    if (vertex != null) 'vertex': vertex,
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
    this.otherTile,
    this.roll,
  });
  final int handIndex;
  final int? vertex, tile, target;
  final Resource? give, receive;

  /// The second hex of a number swap.
  final int? otherTile;

  /// The dice total that Loaded Dice sets for the coming roll.
  final int? roll;
  @override
  Map<String, Object?> toJson() => {
    'type': 'cardPlay',
    'hand': handIndex,
    'vertex': vertex,
    'tile': tile,
    'target': target,
    'give': give?.name,
    'receive': receive?.name,
    // Only written when used, so older card plays keep their exact payload.
    if (otherTile != null) 'otherTile': otherTile,
    if (roll != null) 'roll': roll,
  };
}

class DiscardStrategyCard extends MatchEvent {
  const DiscardStrategyCard(this.handIndex);
  final int handIndex;
  @override
  Map<String, Object?> toJson() => {'type': 'cardDiscard', 'hand': handIndex};
}

class EndTurn extends MatchEvent {
  const EndTurn({this.expiresOffers = true});

  /// False only for turns recorded while offers carried across turns.
  final bool expiresOffers;
  @override
  Map<String, Object?> toJson() => {
    'type': 'end',
    if (expiresOffers) 'expiresOffers': true,
  };
}

/// Private-history placeholder in a network view. Never replay or dispatch.
class RedactedNetworkEvent extends MatchEvent {
  const RedactedNetworkEvent();
  @override
  Map<String, Object?> toJson() => {'type': 'redacted'};
}
