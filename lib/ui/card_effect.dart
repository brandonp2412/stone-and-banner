import 'package:material_ui/material_ui.dart';

import '../engine/board.dart';
import '../engine/cards.dart';
import '../engine/match.dart';
import 'card_summary.dart';
import 'game_colors.dart';
import 'resource_icon.dart';

const _basics = [
  Resource.wood,
  Resource.brick,
  Resource.wheat,
  Resource.wool,
  Resource.ore,
];
const _commodities = [Resource.paper, Resource.cloth, Resource.coin];

/// What a strategy card does, drawn as icons and amounts with a short plain
/// sentence under them, plus what it means right now: how many legal targets
/// it has, or why it cannot be played yet.
class CardEffect extends StatelessWidget {
  const CardEffect({
    super.key,
    required this.card,
    required this.state,
    this.options,
    this.size = 18,
  });

  final StrategyCard card;

  /// The match as seen by the card's holder (the holder is the active seat).
  final MatchState state;

  /// The card's legal plays now, or null when it cannot be played this moment
  /// (for example off turn), which hides the target count.
  final List<PlayStrategyCard>? options;
  final double size;

  @override
  Widget build(BuildContext context) {
    final gain = gameColor(context, const Color(0xff73d9c0));
    final spend = gameColor(context, const Color(0xffe5c183));
    final muted = gameColor(context, const Color(0xffabbfc2));
    final warn = gameColor(context, const Color(0xffff9a8a));
    final text = TextStyle(
      fontSize: size * .78,
      fontWeight: FontWeight.w800,
      height: 1.1,
    );

    Widget amount(String value, Color color) =>
        Text(value, style: text.copyWith(color: color));
    Widget word(String value, [Color? color]) => Text(
      value,
      style: text.copyWith(color: color ?? muted, fontWeight: FontWeight.w600),
    );
    Widget icon(IconData data, [Color? color]) =>
        Icon(data, size: size, color: color);
    Widget good(Resource resource) => ResourceIcon(resource, size: size);
    Widget anyOf(List<Resource> goods) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final good in goods) ResourceIcon(good, size: size * .72),
      ],
    );
    Widget art(String name) => Image.asset(
      'assets/art/tabletop/$name.webp',
      width: size * 1.35,
      height: size * 1.35,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
    );
    Widget arrow() =>
        Icon(Icons.arrow_forward_rounded, size: size * .8, color: muted);
    Widget group(List<Widget> children) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: 3),
          children[i],
        ],
      ],
    );
    final guard = Icons.person_rounded;

    final parts = <Widget>[
      ...switch (card.power) {
        CardPower.fixedGoods => [
          for (final entry in card.goods.entries)
            group([amount('+${entry.value}', gain), good(entry.key)]),
        ],
        CardPower.chooseBasic => [
          group([amount('+${card.amount}', gain), anyOf(_basics)]),
        ],
        CardPower.chooseCommodity => [
          group([amount('+${card.amount}', gain), anyOf(_commodities)]),
        ],
        CardPower.freeRoad => [
          group([art('road'), word('Free', gain)]),
        ],
        CardPower.freeFort => [
          group([art('defense'), word('Free', gain)]),
        ],
        CardPower.swap => [
          group([
            amount('−1', spend),
            word('any'),
            arrow(),
            amount('+1', gain),
            word('any'),
          ]),
        ],
        CardPower.portSwap => [
          group([
            amount('−1', spend),
            anyOf(_commodities),
            arrow(),
            amount('+2', gain),
            anyOf(_basics),
          ]),
        ],
        CardPower.leverageSwap => [
          group([
            amount('−2', spend),
            anyOf(_basics),
            arrow(),
            amount('+1', gain),
            anyOf(_commodities),
          ]),
        ],
        CardPower.activate => [
          group([icon(Icons.bolt, gain), icon(guard), word('Free', gain)]),
        ],
        CardPower.promote => [
          group([icon(Icons.upgrade, gain), icon(guard), word('Free', gain)]),
        ],
        CardPower.exhaust => [
          group([icon(Icons.bedtime_outlined, warn), icon(guard, warn)]),
        ],
        CardPower.moveBandit => [
          group([
            art('bandit'),
            icon(Icons.open_with, muted),
            word('No theft'),
          ]),
        ],
        CardPower.seizeGood => [
          group([
            icon(Icons.back_hand_outlined, warn),
            amount('+1', gain),
            word('any'),
          ]),
        ],
        CardPower.massRaid => [
          group([
            icon(Icons.back_hand_outlined, warn),
            amount('+1', gain),
            icon(Icons.casino_outlined, muted),
            word('each rival'),
          ]),
        ],
        CardPower.massExhaust => [
          group([
            icon(Icons.bedtime_outlined, warn),
            icon(Icons.groups_outlined, warn),
            word('on one hex'),
          ]),
        ],
        CardPower.setRoll => [
          group([
            icon(Icons.casino_outlined, gain),
            word('Pick the roll', gain),
          ]),
        ],
        CardPower.swapNumbers => [
          group([icon(Icons.swap_horiz_rounded, gain), word('2 numbers')]),
        ],
        CardPower.turncoat => [
          group([icon(guard, warn), arrow(), icon(guard, gain)]),
        ],
        CardPower.rallyAll => [
          group([
            icon(Icons.bolt, gain),
            icon(Icons.groups_outlined),
            word('Free', gain),
          ]),
        ],
        CardPower.monopoly => [
          group([
            icon(Icons.back_hand_outlined, warn),
            amount('+2', gain),
            anyOf(_basics),
            word('each rival'),
          ]),
        ],
        CardPower.sabotageRoad ||
        CardPower.razeVillage ||
        CardPower.siege ||
        CardPower.annex => [
          group([
            for (final entry in StrategyCards.offensiveCost(
              card.power,
            ).entries) ...[amount('−${entry.value}', spend), good(entry.key)],
            arrow(),
            icon(
              card.power == CardPower.annex
                  ? Icons.flag_outlined
                  : Icons.local_fire_department_outlined,
              warn,
            ),
            art(switch (card.power) {
              CardPower.sabotageRoad => 'road',
              CardPower.siege => 'town',
              _ => 'village',
            }),
          ]),
        ],
      },
    ];

    final context0 = _context(muted: muted, warn: warn);
    if (context0 != null) {
      final (data, label, color) = context0;
      parts.add(
        group([Icon(data, size: size * .85, color: color), word(label, color)]),
      );
    }

    final summary = cardSummary(card);
    final theme = Theme.of(context);
    return Semantics(
      label: summary,
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: parts,
            ),
            const SizedBox(height: 4),
            Text(
              summary,
              key: const ValueKey('card-summary'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.3,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// What playing the card would mean on this board right now.
  (IconData, String, Color)? _context({
    required Color muted,
    required Color warn,
  }) {
    final earliest = MatchEngine.offensiveEarliestRound(card.power);
    if (state.round < earliest) {
      return (Icons.lock_outline, 'Round $earliest', muted);
    }
    if (card.power == CardPower.setRoll && state.phase != MatchPhase.roll) {
      return (Icons.schedule, 'Next turn', muted);
    }
    final plays = options;
    if (plays == null) return null;
    if (state.phase == MatchPhase.roll && card.power != CardPower.setRoll) {
      return (Icons.schedule, 'Roll first', muted);
    }
    if (plays.isEmpty) return (Icons.block, 'No target', warn);
    final active = state.active;
    switch (card.power) {
      case CardPower.freeRoad:
      case CardPower.freeFort:
      case CardPower.activate:
      case CardPower.promote:
      case CardPower.exhaust:
      case CardPower.turncoat:
      case CardPower.sabotageRoad:
      case CardPower.razeVillage:
      case CardPower.siege:
      case CardPower.annex:
        final spots = {for (final play in plays) play.vertex}.length;
        return (Icons.place_outlined, '$spots', muted);
      case CardPower.seizeGood:
        final rivals = {for (final play in plays) play.target}.length;
        return (
          Icons.person_outline,
          '$rivals ${rivals == 1 ? 'rival' : 'rivals'}',
          muted,
        );
      case CardPower.massRaid:
        final rivals = [
          for (var seat = 0; seat < state.players.length; seat++)
            if (seat != active &&
                state.players[seat].stores.values.any((n) => n > 0))
              seat,
        ].length;
        return (Icons.add_circle_outline, '+$rivals now', muted);
      case CardPower.massExhaust:
        var most = 0;
        for (final play in plays) {
          final tile = play.tile;
          if (tile == null) continue;
          final guards = state.topology.tileVertices[tile].where((vertex) {
            final guard = state.guards[vertex];
            return guard != null && guard.owner != active && guard.active;
          }).length;
          if (guards > most) most = guards;
        }
        return (Icons.groups_outlined, 'up to $most', muted);
      case CardPower.fixedGoods:
      case CardPower.chooseBasic:
      case CardPower.chooseCommodity:
      case CardPower.swap:
      case CardPower.portSwap:
      case CardPower.leverageSwap:
      case CardPower.swapNumbers:
        final hexes = {for (final play in plays) play.tile}.length;
        return (Icons.hexagon_outlined, '$hexes', muted);
      case CardPower.rallyAll:
        final rested = state.guards.values
            .where(
              (guard) =>
                  guard.owner == active &&
                  !guard.active &&
                  guard.actedTurn != state.turnSerial,
            )
            .length;
        return (Icons.groups_outlined, '$rested', muted);
      case CardPower.moveBandit:
      case CardPower.setRoll:
      case CardPower.monopoly:
        return null;
    }
  }
}
