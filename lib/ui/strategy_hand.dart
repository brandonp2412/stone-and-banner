import 'resource_label.dart';
import '../network/room_protocol.dart';
import 'labels.dart';

import 'dart:math' as math;

import 'compact_layout.dart';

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
    required this.onEvent,
    this.onlineOptions,
    this.allowActions = true,
    this.onBlocked,
    this.onOpenRealm,
    this.onChooseOnMap,
    this.selectedMapHandIndex,
    this.onCancelMapTarget,
  });
  final MatchState state;
  final ValueChanged<MatchEvent> onEvent;
  final Map? onlineOptions;
  final bool allowActions;
  final void Function(BuildContext context, String message)? onBlocked;

  bool get _canAct =>
      allowActions &&
      state.phase == MatchPhase.actions &&
      state.tactical == null;
  final VoidCallback? onOpenRealm;
  final void Function(StrategyCard card, List<PlayStrategyCard> legalOptions)?
  onChooseOnMap;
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

  String _optionLabel(StrategyCard card, PlayStrategyCard option) {
    switch (card.power) {
      case CardPower.sabotageRoad:
        return 'Remove rival road on edge ${option.vertex! + 1}';
      case CardPower.razeVillage:
      case CardPower.siege:
        return 'Destroy ${state.sites[option.vertex]!.structure.name} at junction ${option.vertex! + 1}';
      case CardPower.annex:
        return 'Annex ${state.sites[option.vertex]!.structure.name} at junction ${option.vertex! + 1}';
      case CardPower.fixedGoods:
        return 'Collect listed supplies';
      case CardPower.chooseBasic:
      case CardPower.chooseCommodity:
        return 'Collect ${card.amount} ${option.receive!.displayName}';
      case CardPower.freeRoad:
        return 'Build road on edge ${option.vertex! + 1}';
      case CardPower.freeFort:
        return 'Fortify junction ${option.vertex! + 1}';
      case CardPower.swap:
      case CardPower.portSwap:
      case CardPower.leverageSwap:
        final give = card.power == CardPower.leverageSwap ? 2 : 1;
        final receive = card.power == CardPower.portSwap ? 2 : 1;
        return 'Give $give ${option.give!.displayName} · receive $receive ${option.receive!.displayName}';
      case CardPower.activate:
        return 'Activate Guard at junction ${option.vertex! + 1}';
      case CardPower.promote:
        return 'Promote Guard at junction ${option.vertex! + 1}';
      case CardPower.exhaust:
        return 'Stand down rival Guard at junction ${option.vertex! + 1}';
      case CardPower.moveBandit:
        return 'Move Bandit to hex ${option.tile! + 1} '
            '(${terrainLabel(state.board.tiles[option.tile!].land)})';
      case CardPower.massRaid:
        return 'Collect one stolen resource from each rival';
      case CardPower.massExhaust:
        return 'Dismiss Guards around hex ${option.tile! + 1}';
      case CardPower.seizeGood:
        return 'Take ${option.receive!.displayName} from '
            '${state.players[option.target!].id}';
    }
  }

  Future<void> _showCard(
    BuildContext context,
    int handIndex, {
    bool forceDetails = false,
  }) async {
    final card = state.current.cards[handIndex].definition;
    final options = switch (true) {
      _ when !_canAct => <PlayStrategyCard>[],
      _ =>
        onlineOptions == null
            ? MatchEngine.legalCardPlays(state, handIndex)
            : [
                for (final e in (onlineOptions!['$handIndex'] as List? ?? []))
                  RoomProtocol.eventFromJson(
                    Map<String, dynamic>.from(e as Map),
                  ) as PlayStrategyCard,
              ],
    };

    final boardTargeted = usesMap(card.power) && onChooseOnMap != null;
    if (boardTargeted && !forceDetails && options.isNotEmpty) {
      onChooseOnMap!(card, options);
      return;
    }
    // Large trade/raid choice sets are split into one decision per screen.
    // Only a confirmed option is sent to the deterministic reducer.
    final groups = <String, List<PlayStrategyCard>>{};
    String groupId(PlayStrategyCard option) => card.power == CardPower.seizeGood
        ? 'player-${option.target}'
        : 'give-${option.give!.name}';
    String groupTitle(PlayStrategyCard option) => switch (true) {
      _ when card.power == CardPower.seizeGood =>
        'Player ${state.players[option.target!].id}',
      _ =>
        'Give ${card.power == CardPower.leverageSwap ? 2 : 1} ${option.give!.displayName}',
    };
    final grouped = {
      CardPower.swap,
      CardPower.portSwap,
      CardPower.leverageSwap,
      CardPower.seizeGood,
    }.contains(card.power);
    if (grouped) {
      for (final option in options) {
        groups.putIfAbsent(groupId(option), () => []).add(option);
      }
    }
    String? selectedGroup;
    PlayStrategyCard? selectedOption;

    await showDialog<void>(
      context: context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refresh) {
          final visible = switch (true) {
            _ when grouped =>
              (selectedGroup == null
                  ? <PlayStrategyCard>[]
                  : groups[selectedGroup]!),
            _ => options,
          };
          final heading = switch (true) {
            _ when grouped && selectedGroup == null =>
              (card.power == CardPower.seizeGood
                  ? 'Choose a rival'
                  : 'Choose what to give'),
            _ =>
              card.power == CardPower.fixedGoods
                  ? 'Effect'
                  : 'Choose a legal target or exchange',
          };
          final detail = SingleChildScrollView(
            padding: EdgeInsets.all(isCompactLandscape(sheetContext) ? 8 : 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: isCompactLandscape(sheetContext) ? 56 : 92,
                  width: isCompactLandscape(sheetContext) ? 46 : 72,
                  child: StrategyCardArt(card: card),
                ),
                SizedBox(height: isCompactLandscape(sheetContext) ? 4 : 12),
                Text(
                  card.track.name.toUpperCase(),
                  style: TextStyle(
                    color: gameColor(context, _trackColors[card.track]!),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: isCompactLandscape(sheetContext) ? 2 : 8),
                Text(card.description, style: const TextStyle(fontSize: 13)),
              ],
            ),
          );
          final decisions = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (options.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: Text(
                    heading,
                    style: Theme.of(sheetContext).textTheme.titleSmall,
                  ),
                ),
              if (selectedGroup != null)
                TextButton.icon(
                  onPressed: () => refresh(() {
                    selectedGroup = null;
                    selectedOption = null;
                  }),
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: ResourceLabel(
                    groupTitle(groups[selectedGroup]!.first),
                    showNames: true,
                  ),
                ),
              if (options.isNotEmpty)
                Expanded(
                  child: switch (true) {
                    _ when boardTargeted => Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.map_outlined, size: 48),
                            const SizedBox(height: 12),
                            const Text(
                              'Choose the highlighted location on the realm map.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            Semantics(
                              identifier: 'card-choose-map',
                              child: FilledButton.icon(
                                key: ValueKey('card-choose-map'),
                                onPressed: () {
                                  Navigator.pop(sheetContext);
                                  onChooseOnMap!(card, options);
                                },
                                icon: const Icon(Icons.place_outlined),
                                label: const Text('Choose on map'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    _ => switch (true) {
                      _ when grouped && selectedGroup == null => ListView(
                        children: [
                          for (final entry in groups.entries)
                            ListTile(
                              key: ValueKey('card-group-${entry.key}'),
                              title: ResourceLabel(
                                groupTitle(entry.value.first),
                                showNames: true,
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => refresh(() {
                                selectedGroup = entry.key;
                                selectedOption = null;
                              }),
                            ),
                        ],
                      ),
                      _ => ListView.builder(
                        key: const ValueKey('card-options-list'),
                        itemCount: visible.length,
                        itemBuilder: (_, i) {
                          final option = visible[i];
                          final selected = identical(selectedOption, option);
                          return ListTile(
                            key: ValueKey(
                              'card-option-${option.vertex ?? '-'}-${option.tile ?? '-'}-${option.target ?? '-'}-${option.give?.name ?? '-'}-${option.receive?.name ?? '-'}',
                            ),
                            selected: selected,
                            leading: Icon(
                              selected
                                  ? Icons.check_circle
                                  : Icons.radio_button_unchecked,
                            ),
                            title: ResourceLabel(
                              _optionLabel(card, option),
                              adaptive: true,
                            ),
                            onTap: () => refresh(() => selectedOption = option),
                          );
                        },
                      ),
                    },
                  },
                ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  children: [
                    Semantics(
                      identifier: 'card-discard',
                      child: TextButton.icon(
                        key: ValueKey('card-discard'),
                        onPressed: () async {
                          if (!_canAct) {
                            onBlocked?.call(
                              sheetContext,
                              'You can discard cards during your action phase.',
                            );
                            return;
                          }
                          final confirmed = await showDialog<bool>(
                            context: sheetContext,
                            builder: (dialogContext) => CompactAlertDialog(
                              title: const Text('Discard this card?'),
                              content: Text(
                                '${card.name} will leave your hand without using its effect.',
                              ),
                              actions: [
                                TextButton(
                                  key: ValueKey('card-keep'),
                                  onPressed: () =>
                                      Navigator.pop(dialogContext, false),
                                  child: const Text('Keep card'),
                                ),
                                FilledButton(
                                  key: ValueKey('card-confirm-discard'),
                                  onPressed: () =>
                                      Navigator.pop(dialogContext, true),
                                  child: const Text('Discard'),
                                ),
                              ],
                            ),
                          );
                          if (confirmed == true && sheetContext.mounted) {
                            Navigator.pop(sheetContext);
                            onEvent(DiscardStrategyCard(handIndex));
                          }
                        },
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Discard this card'),
                      ),
                    ),
                    if (options.isEmpty || !boardTargeted)
                      Semantics(
                        identifier: 'card-play',
                        child: FilledButton.icon(
                          key: ValueKey('card-play'),
                          onPressed: () {
                            final confirmed = selectedOption;
                            if (confirmed == null || !_canAct) {
                              onBlocked?.call(
                                sheetContext,
                                options.isEmpty
                                    ? 'This card has no legal play right now.'
                                    : 'Choose a card target first.',
                              );
                              return;
                            }
                            Navigator.pop(sheetContext);
                            onEvent(confirmed);
                          },
                          icon: const Icon(Icons.check),
                          label: const Text('Play selected card'),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
          return Dialog(
            insetPadding: EdgeInsets.all(
              isCompactLandscape(sheetContext) ? 4 : 12,
            ),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: isCompactLandscape(sheetContext)
                  ? MediaQuery.sizeOf(sheetContext).width - 8
                  : 760,
              height: switch (true) {
                _ when isCompactLandscape(sheetContext) =>
                  MediaQuery.sizeOf(sheetContext).height - 8,
                _ => math.min(
                  MediaQuery.sizeOf(sheetContext).height * .94,
                  switch (true) {
                    _ when MediaQuery.sizeOf(sheetContext).width >= 800 =>
                      math.max(
                        360.0,
                        (boardTargeted
                                ? 400.0
                                : 150.0 +
                                      math.max(groups.length, options.length) *
                                          56) *
                            MediaQuery.textScalerOf(sheetContext).scale(14) /
                            14,
                      ),
                    _ => double.infinity,
                  },
                ),
              },
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      isCompactLandscape(sheetContext) ? 10 : 16,
                      0,
                      4,
                      0,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            card.name,
                            style: isCompactLandscape(sheetContext)
                                ? Theme.of(sheetContext).textTheme.titleMedium
                                : Theme.of(sheetContext).textTheme.titleLarge,
                          ),
                        ),
                        IconButton(
                          key: ValueKey('card-close'),
                          tooltip: 'Close card',
                          onPressed: () => Navigator.pop(sheetContext),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (_, bounds) => switch (true) {
                        _ when options.isEmpty => Column(
                          children: [
                            Expanded(child: detail),
                            decisions,
                          ],
                        ),
                        _ =>
                          bounds.maxWidth >= 560
                              ? Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(flex: 2, child: detail),
                                    const VerticalDivider(width: 1),
                                    Expanded(flex: 3, child: decisions),
                                  ],
                                )
                              : Column(
                                  children: [
                                    Expanded(child: detail),
                                    Expanded(flex: 2, child: decisions),
                                  ],
                                ),
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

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
          for (final (index, held) in cards.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _HandCard(
                key: ValueKey('hand-card-${held.definition.id}-$index'),
                card: held.definition,
                onTap:
                    selectedMapHandIndex == index && onCancelMapTarget != null
                    ? onCancelMapTarget!
                    : () => _showCard(context, index, forceDetails: true),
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
