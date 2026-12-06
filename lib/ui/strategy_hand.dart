import '../network/room_protocol.dart';

import 'package:flutter/material.dart';

import 'game_colors.dart';
import 'strategy_card_art.dart';

import '../engine/cards.dart';
import '../engine/game.dart';
import '../engine/match.dart';

const _trackColors = <StrategyDeck, Color>{
  StrategyDeck.innovation: Color(0xff2c8063),
  StrategyDeck.commerce: Color(0xffad8121),
  StrategyDeck.governance: Color(0xff4279b9),
};

class StrategyHand extends StatelessWidget {
  const StrategyHand({
    super.key,
    required this.state,
    this.onOpenCard,
    this.onOpenRealm,
    this.selectedMapHandIndex,
    this.onCancelMapTarget,
  });
  final MatchState state;

  /// Opens the card composer above the resource tray.
  final ValueChanged<int>? onOpenCard;
  final VoidCallback? onOpenRealm;
  final int? selectedMapHandIndex;
  final VoidCallback? onCancelMapTarget;

  static bool usesMap(CardPower power) => {
    CardPower.freeRoad,
    CardPower.sabotageRoad,
    CardPower.razeVillage,
    CardPower.siege,
    CardPower.annex,
    CardPower.freeFort,
    CardPower.activate,
    CardPower.promote,
    CardPower.exhaust,
    CardPower.moveBandit,
    CardPower.seizeGood,
    CardPower.massExhaust,
  }.contains(power);

  /// The legal plays of the card at [handIndex], from the reducer offline or
  /// from the host's view online.
  static List<PlayStrategyCard> legalOptions(
    MatchState state,
    int handIndex, {
    Map? onlineOptions,
  }) => onlineOptions == null
      ? MatchEngine.legalCardPlays(state, handIndex)
      : [
          for (final e in (onlineOptions['$handIndex'] as List? ?? []))
            RoomProtocol.eventFromJson(Map<String, dynamic>.from(e as Map))
                as PlayStrategyCard,
        ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final cards = state.current.cards;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  identifier: 'strategy-hand',
                  child: Text(
                    'Strategy hand',
                    key: const ValueKey('strategy-hand'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ),
              Text(
                '${cards.length} / ${StrategyCards.handLimit}',
                semanticsLabel:
                    '${cards.length} of ${StrategyCards.handLimit} cards held',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Divider(height: 1, color: colors.outlineVariant),
          if (state.lastCardEvent.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                state.lastCardEvent,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          if (cards.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 22, bottom: 8),
              child: Column(
                children: [
                  Icon(Icons.style_outlined, color: colors.primary, size: 32),
                  const SizedBox(height: 10),
                  Text(
                    'No strategy cards yet',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Develop Town tracks to unlock card draws.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  if (onOpenRealm != null) ...[
                    const SizedBox(height: 10),
                    FilledButton.tonal(
                      key: ValueKey('card-open-realm'),
                      onPressed: onOpenRealm,
                      child: const Text('Develop'),
                    ),
                  ],
                ],
              ),
            ),
          if (cards.isNotEmpty && cards.length < StrategyCards.handLimit)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                'Play a card during your turn. Develop Town tracks in Realm to draw more.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          for (final (index, held) in cards.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _HandCard(
                key: ValueKey('hand-card-${held.definition.id}-$index'),
                card: held.definition,
                onTap:
                    selectedMapHandIndex == index && onCancelMapTarget != null
                    ? onCancelMapTarget!
                    : () => onOpenCard?.call(index),
              ),
            ),
        ],
      ),
    );
  }
}

class _HandCard extends StatelessWidget {
  const _HandCard({super.key, required this.card, required this.onTap});

  final StrategyCard card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final trackColor = _trackColors[card.track]!;
    final dark = theme.brightness == Brightness.dark;
    final deckInk = dark
        ? Color.lerp(trackColor, const Color(0xfffff1d9), .48)!
        : gameColor(context, trackColor);
    return Semantics(
      button: true,
      child: Material(
        color: Color.alphaBlend(
          trackColor.withValues(alpha: dark ? .13 : .08),
          colors.surfaceContainer,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: trackColor.withValues(alpha: dark ? .55 : .4),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                SizedBox(
                  width: 45,
                  height: 60,
                  child: StrategyCardArt(card: card),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        card.track.name.toUpperCase(),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: deckInk,
                          fontWeight: FontWeight.w700,
                          letterSpacing: .6,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        card.name,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        card.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
