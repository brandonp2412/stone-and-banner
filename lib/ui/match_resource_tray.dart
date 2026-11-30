part of 'match_screen.dart';

extension _MatchResourceTray on _MatchViewState {
  double _resourceTrayHeight({
    required bool portrait,
    required bool tight,
    required bool horizontal,
  }) =>
      math.max(
        horizontal ? 58 : (tight ? 49 : 66),
        MediaQuery.textScalerOf(context).scale(tight ? 14 : 17) * 1.2 +
            (horizontal ? 0 : (tight ? 20 : 27)) +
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
    final tiles = <Widget>[
      for (final r in Resource.values)
        Tooltip(
          message: '${r.displayName}: ${inventoryOwner.stores[r] ?? 0}',
          child: GestureDetector(
            onTap: s.phase == MatchPhase.actions && !widget.observing
                ? () => _resourceTrade(r)
                : null,
            child: ResourceRewardPulse(
              key: ValueKey('resource-tile-${r.name}'),
              deferAnimation: deferAnimation,
              suppressAnimation:
                  widget.autoSkipBots && widget.fastForwardingBots,
              anchor: anchorHarvest ? _resourceAnchors[r] : null,
              count: inventoryOwner.stores[r] ?? 0,
              seat: widget.viewingSeat ?? viewerSeat,
              color: gameColor(context, _goodColor(r)),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: EdgeInsets.symmetric(
                  horizontal: horizontal ? 8 : 4,
                  vertical: horizontal ? 4 : 0,
                ),
                decoration: BoxDecoration(
                  color: gameColor(
                    context,
                    const Color(0xff20323a),
                    light: const Color(0xffeee9df),
                  ),
                  borderRadius: BorderRadius.circular(8),
                  border: Border(
                    top: BorderSide(
                      color: gameColor(context, _goodColor(r)),
                      width: 3,
                    ),
                  ),
                ),
                child: Flex(
                  direction: horizontal ? Axis.horizontal : Axis.vertical,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (horizontal) ...[
                      ResourceIcon(r, size: tight ? 20 : 27),
                      const SizedBox(width: 8),
                    ],
                    if (horizontal)
                      Expanded(
                        child: Text(
                          '${inventoryOwner.stores[r] ?? 0}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: tight ? 14 : 17,
                            height: 1.2,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      )
                    else
                      Text(
                        '${inventoryOwner.stores[r] ?? 0}',
                        style: TextStyle(
                          fontSize: tight ? 14 : 17,
                          height: 1.2,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    if (!horizontal) ResourceIcon(r, size: tight ? 20 : 27),
                  ],
                ),
              ),
            ),
          ),
        ),
    ];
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
                  IconButton(
                    tooltip: 'Choose resource icons',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 44,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: () => showResourceIconPicker(context),
                    icon: Icon(
                      Icons.palette_outlined,
                      size: 20,
                      color: gameColor(context, const Color(0xffe5c183)),
                    ),
                  ),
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
