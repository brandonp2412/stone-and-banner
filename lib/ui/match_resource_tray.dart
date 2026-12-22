part of 'match_screen.dart';

extension _MatchResourceTray on _MatchViewState {
  double _resourceTrayHeight({
    required bool portrait,
    required bool tight,
    required bool horizontal,
  }) =>
      math.max(
        switch (true) {
          _ when horizontal => 58,
          _ => (tight ? 49 : 66),
        },
        MediaQuery.textScalerOf(context).scale(tight ? 14 : 17) * 1.2 +
            (switch (true) {
              _ when horizontal => 0,
              _ => (tight ? 20 : 27),
            }) +
            (tight ? 13 : 19),
      ) *
      (portrait ? 2 : 1);

  Widget _resourceTray({bool anchorHarvest = false}) =>
      ValueListenableBuilder<RollDice?>(
        valueListenable: _diceRoll,
        builder: (context, dice, _) => _buildResourceTray(
          anchorHarvest: anchorHarvest,
          deferAnimation: dice != null,
        ),
      );

  Widget _buildResourceTray({
    required bool anchorHarvest,
    required bool deferAnimation,
  }) {
    final tight = _compact || MediaQuery.sizeOf(context).width < 900;
    final horizontal = anchorHarvest && MediaQuery.sizeOf(context).width >= 900;
    final portrait =
        MediaQuery.sizeOf(context).height > MediaQuery.sizeOf(context).width &&
        MediaQuery.sizeOf(context).width < 600;
    final draft = _tradeDraft;
    final discarding = _discardComposerOpen;
    final card = _cardComposerOpen ? _cardDraft : null;
    final cardPreview = card?.preview;
    late final tradeState = _tradeState;
    final stores = inventoryOwner.stores;
    final give = draft?.gives(tradeState);
    final take = draft?.wants(tradeState);
    int actual(Resource good) => stores[good] ?? 0;
    int delta(Resource good) => switch (true) {
      _ when discarding => -(_discardSelection[good] ?? 0),
      _ when cardPreview != null => cardPreview[good] ?? 0,
      _ => (take?[good] ?? 0) - (give?[good] ?? 0),
    };
    bool canRemove(Resource good) => switch (true) {
      _ when discarding => (_discardSelection[good] ?? 0) > 0,
      _ when card != null => card.give == good,
      _ => (give?[good] ?? 0) > 0,
    };
    final removeId = switch (true) {
      _ when discarding => 'discard-remove',
      _ when card != null => 'card-remove-give',
      _ => 'trade-remove-give',
    };
    void remove(Resource good) {
      if (discarding) {
        _removeDiscard(good);
      } else if (card != null) {
        _cardGive(good);
      } else if (draft != null) {
        _updateView(() => draft.removeGive(good));
      }
    }

    TextStyle countStyle() => TextStyle(
      fontSize: tight ? 14 : 17,
      height: 1.2,
      fontWeight: FontWeight.w800,
    );
    Widget changeLabel(int change) => Text(
      change > 0 ? '+$change' : '$change',
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        color: gameColor(
          context,
          change > 0 ? const Color(0xff73d9c0) : const Color(0xffe5c183),
        ),
      ),
    );
    Widget quantity(Resource good) {
      final change = delta(good);
      final preview = Text(
        '${actual(good) + change}',
        key: ValueKey('resource-preview-${good.name}'),
        style: actual(good) == 0 && change == 0
            ? countStyle().copyWith(
                color: gameColor(context, const Color(0xff8fa9ac)),
              )
            : countStyle(),
      );
      if (horizontal && change == 0) return preview;
      if (horizontal) {
        // Preserve the exact intrinsic tray width; the draft never reflows it.
        return Stack(
          alignment: Alignment.center,
          children: [
            ExcludeSemantics(
              child: Text(
                '${actual(good)}',
                style: countStyle().copyWith(color: Colors.transparent),
              ),
            ),
            Positioned.fill(
              child: FittedBox(fit: BoxFit.scaleDown, child: preview),
            ),
          ],
        );
      }
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            preview,
            if (change != 0) ...[const SizedBox(width: 3), changeLabel(change)],
          ],
        ),
      );
    }

    VoidCallback? tapFor(Resource r) {
      if (discarding) {
        return _canSelectDiscard(r) ? () => _selectDiscard(r) : null;
      }
      if (_cardDraft != null) {
        return card != null && card.canGive(r) ? () => _cardGive(r) : null;
      }
      if (draft != null) {
        if (draft.canGive(tradeState, r) ||
            (!draft.bank && (give?[r] ?? 0) > 0)) {
          return () => _tradeGive(r);
        }
        return null;
      }
      return _canOpenTrade ? () => _resourceTrade(r) : null;
    }

    Color deltaColor(Resource r) =>
        delta(r) > 0 ? const Color(0xff73d9c0) : const Color(0xffe5c183);
    Widget tile(Resource r) {
      final onTap = tapFor(r);
      // Goods you have none of recede so the ones you hold stand out.
      final empty = actual(r) == 0 && delta(r) == 0;
      final icon = Opacity(
        opacity: empty ? .4 : 1,
        child: ResourceIcon(r, size: tight ? 20 : 27),
      );
      return Tooltip(
        waitDuration: const Duration(milliseconds: 500),
        message: switch (true) {
          _ when discarding =>
            '${r.displayName}: ${actual(r)} → ${actual(r) + delta(r)}. Tap to discard; use minus to return.',
          _ when card != null && card.choosesGive =>
            '${r.displayName}: ${actual(r)} → ${actual(r) + delta(r)}. Tap to give; use minus to change.',
          _ when draft == null && delta(r) == 0 =>
            '${r.displayName}: ${actual(r)}',
          _ when draft == null =>
            '${r.displayName}: ${actual(r)} → ${actual(r) + delta(r)}',
          _ =>
            '${r.displayName}: ${actual(r)} → ${actual(r) + delta(r)}. Tap to give; use minus to remove.',
        },
        child: Semantics(
          identifier: 'resource-tile-${r.name}',
          label: '${r.displayName}: ${actual(r)}',
          button: onTap != null,
          child: GestureDetector(
            onTap: onTap,
            onLongPress: canRemove(r) ? () => remove(r) : null,
            child: ResourceRewardPulse(
              key: ValueKey('resource-tile-${r.name}'),
              deferAnimation: deferAnimation,
              suppressAnimation:
                  widget.autoSkipBots && widget.fastForwardingBots,
              anchor: anchorHarvest ? _resourceAnchors[r] : null,
              count: actual(r),
              seat: widget.viewingSeat ?? viewerSeat,
              color: gameColor(context, _goodColor(r)),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: EdgeInsets.symmetric(
                  horizontal: horizontal ? 8 : 4,
                  vertical: horizontal ? 4 : 0,
                ),
                decoration: BoxDecoration(
                  color: empty
                      ? gameColor(
                          context,
                          const Color(0xff16262d),
                          light: const Color(0xfff6f3ed),
                        )
                      : gameColor(
                          context,
                          const Color(0xff20323a),
                          light: const Color(0xffeee9df),
                        ),
                  borderRadius: BorderRadius.circular(8),
                  border: Border(
                    top: BorderSide(
                      color: gameColor(
                        context,
                        _goodColor(r),
                      ).withValues(alpha: empty ? .4 : 1),
                      width: 3,
                    ),
                  ),
                ),
                foregroundDecoration: delta(r) == 0
                    ? null
                    : BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: gameColor(context, deltaColor(r)),
                        ),
                      ),
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    Flex(
                      direction: horizontal ? Axis.horizontal : Axis.vertical,
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: horizontal
                          ? MainAxisSize.min
                          : MainAxisSize.max,
                      children: [
                        if (horizontal) ...[icon, const SizedBox(width: 8)],
                        quantity(r),
                        if (!horizontal) icon,
                      ],
                    ),
                    if (horizontal && delta(r) != 0)
                      Positioned(
                        top: -3,
                        right: -4,
                        child: changeLabel(delta(r)),
                      ),
                    if (canRemove(r))
                      Positioned(
                        top: 0,
                        left: 0,
                        child: Semantics(
                          button: true,
                          identifier: '$removeId-${r.name}',
                          label: discarding
                              ? 'Return ${r.displayName}'
                              : 'Remove ${r.displayName} from offer',
                          child: Tooltip(
                            message: discarding
                                ? 'Return ${r.displayName}'
                                : 'Remove ${r.displayName} from offer',
                            waitDuration: const Duration(milliseconds: 1200),
                            child: GestureDetector(
                              key: ValueKey('$removeId-${r.name}'),
                              behavior: HitTestBehavior.opaque,
                              onTap: () => remove(r),
                              child: SizedBox(
                                width: discarding ? 18 : 24,
                                height: discarding ? 18 : 24,
                                child: Align(
                                  alignment: Alignment.topLeft,
                                  child: Transform.translate(
                                    offset: horizontal
                                        ? const Offset(-4, -4)
                                        : Offset.zero,
                                    child: Icon(
                                      Icons.remove_circle,
                                      size: 14,
                                      color: gameColor(
                                        context,
                                        const Color(0xffe5c183),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final tiles = [for (final good in Resource.values) tile(good)];
    if (horizontal) {
      return Center(
        child: SizedBox(
          height: _resourceTrayHeight(
            portrait: false,
            tight: tight,
            horizontal: true,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: gameColor(context, const Color(0xff101e25)),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(10),
              ),
              border: Border.all(
                color: gameColor(context, const Color(0xff34464a)),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: tiles,
              ),
            ),
          ),
        ),
      );
    }
    return Container(
      height: _resourceTrayHeight(
        portrait: portrait,
        tight: tight,
        horizontal: horizontal,
      ),
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: tight ? 4 : 6),
      decoration: BoxDecoration(
        color: gameColor(context, const Color(0xff101e25)),
        border: Border(
          top: BorderSide(color: gameColor(context, const Color(0xff34464a))),
        ),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.zero,
              child: Row(
                crossAxisAlignment: horizontal
                    ? CrossAxisAlignment.stretch
                    : CrossAxisAlignment.center,
                children: [
                  if (portrait)
                    Expanded(
                      child: Column(
                        children: [
                          for (var row = 0; row < 2; row++) ...[
                            if (row > 0) const SizedBox(height: 4),
                            Expanded(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (final tile
                                      in tiles.skip(row * 4).take(4))
                                    Expanded(child: tile),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    )
                  else
                    for (final tile in tiles) Expanded(child: tile),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color _goodColor(Resource r) => const [
    Color(0xff6f9e79),
    Color(0xffc78369),
    Color(0xffd7b968),
    Color(0xff9cbd95),
    Color(0xffa1b1c4),
    Color(0xffe3d8b7),
    Color(0xffbd9dca),
    Color(0xffe4c976),
  ][r.index];
}
