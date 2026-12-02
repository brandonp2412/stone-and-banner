part of 'match_screen.dart';

const _raidHudMaxWidth = 180.0;

extension _MatchBoardView on _MatchViewState {
  Offset _eventAnchor(Size size) {
    final g = BoardGeometry(size);
    if (s.events.isEmpty) return g.center;
    final event = s.events.last;
    int? vertex;
    int? tile;
    if (event is PlaceVillage) vertex = event.vertex;
    if (event is UpgradeSite) vertex = event.vertex;
    if (event is FortifyTown) vertex = event.vertex;
    if (event is RecruitGuard) vertex = event.vertex;
    if (event is ActivateGuard) vertex = event.vertex;
    if (event is PromoteGuard) vertex = event.vertex;
    if (event is MoveGuard) vertex = event.to;
    if (event is MoveBandit) tile = event.tile;
    if (event is PlayStrategyCard) {
      vertex = event.vertex;
      tile = event.tile;
    }
    if (vertex != null && vertex >= 0 && vertex < s.topology.vertices.length) {
      return g.vertex(s.topology.vertices[vertex]);
    }
    if (tile != null && tile >= 0 && tile < s.board.tiles.length) {
      return g.tile(s.board.tiles[tile].position);
    }
    if (event is PlaceRoad &&
        event.edge >= 0 &&
        event.edge < s.topology.edges.length) {
      final edge = s.topology.edges[event.edge];
      return (g.vertex(s.topology.vertices[edge.a]) +
              g.vertex(s.topology.vertices[edge.b])) /
          2;
    }
    return g.center;
  }

  Widget _raidDefenseHud({required bool mobileFullscreen}) {
    final raidProgress = s.reaverPressure.clamp(0, s.raidInterval);
    final roundsRemaining = s.raidInterval - raidProgress;
    final progress = s.raidInterval > 0 ? raidProgress / s.raidInterval : 1.0;
    final defence = MatchEngine.defenceStrength(s) + s.invasionAid;
    final strength = MatchEngine.invasionStrength(s);
    // Keep the existing quiet palette early, then shift through amber to red.
    Color urgency(Color neutral, Color amber, Color red) => progress <= .5
        ? Color.lerp(neutral, amber, progress * 2)!
        : Color.lerp(amber, red, (progress - .5) * 2)!;
    final background = urgency(
      gameColor(context, const Color(0xf014242b)),
      gameColor(
        context,
        const Color(0xff382c1c),
        light: const Color(0xfffff0d5),
      ),
      gameColor(
        context,
        const Color(0xff491a20),
        light: const Color(0xffffd9d8),
      ),
    );
    final outline = urgency(
      gameColor(context, const Color(0xff365159)),
      gameColor(
        context,
        const Color(0xffd69b47),
        light: const Color(0xffa56413),
      ),
      gameColor(
        context,
        const Color(0xffff6555),
        light: const Color(0xffb7272c),
      ),
    );
    final accent = urgency(
      gameColor(context, const Color(0xffefd6a3)),
      gameColor(
        context,
        const Color(0xffffd080),
        light: const Color(0xff80500d),
      ),
      gameColor(
        context,
        const Color(0xffffa28e),
        light: const Color(0xff93272b),
      ),
    );
    return IgnorePointer(
      child: ConstrainedBox(
        key: const ValueKey('raid-defense-hud'),
        constraints: BoxConstraints(
          minWidth: mobileFullscreen ? 0 : 145,
          maxWidth: mobileFullscreen ? 145 : _raidHudMaxWidth,
        ),
        child: Container(
          key: mobileFullscreen
              ? const ValueKey('mobile-raid-defense-hud')
              : null,
          padding: mobileFullscreen
              ? const EdgeInsets.symmetric(horizontal: 9, vertical: 5)
              : const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: outline),
          ),
          child: Semantics(
            label:
                'Raid defence. $raidProgress of ${s.raidInterval} rounds elapsed. $roundsRemaining rounds until attack. $defence defence versus $strength bandit strength.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (roundsRemaining <= 1)
                      Icon(Icons.warning_amber_rounded, size: 13, color: accent)
                    else
                      _tabletopIcon('defense', 13),
                    const SizedBox(width: 3),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Raid Defense',
                          style: TextStyle(
                            color: accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  'Raid $raidProgress / ${s.raidInterval} rounds',
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.15,
                    color: raidProgress > 0 ? accent : null,
                    fontWeight: roundsRemaining <= 2 ? FontWeight.w700 : null,
                  ),
                ),
                Text(
                  'Defence $defence / $strength',
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.15,
                    color: roundsRemaining <= 2 && defence < strength
                        ? accent
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Use topology IDs rather than rendered labels or viewport coordinates.
  // The map still owns physical hit testing; semantic activation uses that
  // same handler at the actual target center.
  List<Widget> _boardTargetAnchors(Size size) {
    if (widget.observing ||
        s.tactical != null ||
        s.pendingDiscards.isNotEmpty ||
        viewerSeat != s.actingSeat ||
        s.phase == MatchPhase.finished) {
      return const [];
    }
    final geometry = BoardGeometry(size);
    final vertices = <int>{};
    final edges = <int>{};
    final tiles = <int>{};
    if (_choosingCardTarget) {
      vertices.addAll(_mapCardVertices);
      edges.addAll(_mapCardEdges);
      tiles.addAll(_mapCardTiles);
    } else {
      switch (move) {
        case _Move.road:
          edges.addAll(availableTargets);
        case _Move.bandit:
          tiles.addAll(availableTargets);
        case _Move.inspect:
          if (s.phase == MatchPhase.actions) {
            vertices.addAll(MatchEngine.legalVertices(s));
            vertices.addAll(MatchEngine.legalUpgrades(s));
            vertices.addAll(s.sites.keys);
            vertices.addAll(s.guards.keys);
            for (var v = 0; v < s.topology.vertices.length; v++) {
              if (MatchEngine.legalRecruit(s, v)) vertices.add(v);
            }
            edges.addAll(MatchEngine.legalEdges(s));
            edges.addAll(s.roads.keys.where((e) => s.roads[e] == s.active));
          }
        default:
          vertices.addAll(availableTargets);
      }
    }
    Widget anchor(String kind, int id, Offset point) => Positioned(
      left: point.dx - 10,
      top: point.dy - 10,
      width: 20,
      height: 20,
      child: Semantics(
        key: ValueKey('board-$kind-$id'),
        identifier: 'board-$kind-$id',
        label: switch (kind) {
          'vertex' => 'Junction ${id + 1}',
          'edge' => 'Road ${id + 1}',
          _ => 'Hex ${id + 1}',
        },
        button: true,
        onTap: () => tapBoard(point, size),
        child: const IgnorePointer(child: SizedBox.expand()),
      ),
    );
    return [
      for (final v in vertices)
        anchor('vertex', v, geometry.vertex(s.topology.vertices[v])),
      for (final e in edges)
        anchor(
          'edge',
          e,
          (geometry.vertex(s.topology.vertices[s.topology.edges[e].a]) +
                  geometry.vertex(s.topology.vertices[s.topology.edges[e].b])) /
              2,
        ),
      for (final t in tiles)
        anchor('tile', t, geometry.tile(s.board.tiles[t].position)),
    ];
  }

  Widget _map({
    bool mobileFullscreen = false,
    bool showRaidHud = true,
  }) => Stack(
    key: _boardHintTarget,
    children: [
      Positioned.fill(
        child: ScaleTransition(
          key: const ValueKey('board-entrance'),
          scale: MediaQuery.disableAnimationsOf(context)
              ? const AlwaysStoppedAnimation(1.0)
              : _boardEntranceScale,
          child: ValueListenableBuilder<Offset?>(
            valueListenable: _boardHoverPosition,
            builder: (context, hoverPosition, _) => LayoutBuilder(
              builder: (context, box) {
                // Keep pointer motion local to the map, rather than rebuilding the
                // player bar, action panel, and trade calculations on every event.
                // Keep the instruction strip outside the interactive map coordinates.
                final size = Size(box.maxWidth, math.max(1, box.maxHeight));
                final hover = hoverPosition == null
                    ? null
                    : _boardHover(hoverPosition, size);
                return Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: size.width,
                    height: size.height,
                    child: ClipRect(
                      child: Semantics(
                        key: const ValueKey('realm-map'),
                        identifier: 'realm-map',
                        label: 'Realm map. $_instruction. $_hint',
                        child: MouseRegion(
                          cursor: hover == null
                              ? SystemMouseCursors.basic
                              : SystemMouseCursors.click,
                          onHover: (event) =>
                              _boardHoverPosition.value = event.localPosition,
                          onExit: (_) => _boardHoverPosition.value = null,
                          child: GestureDetector(
                            // A single accessibility tap for the entire canvas
                            // loses the pointer's board coordinates on web.
                            // Retain the descriptive Semantics wrapper above,
                            // but leave coordinate-based taps to the gesture.
                            excludeFromSemantics: true,
                            behavior: HitTestBehavior.opaque,
                            onTapUp:
                                s.tactical == null &&
                                    s.pendingDiscards.isEmpty &&
                                    !widget.observing
                                ? (details) =>
                                      tapBoard(details.localPosition, size)
                                : null,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ValueListenableBuilder<int>(
                                  valueListenable: _tabletopRevision,
                                  builder: (context, revision, _) =>
                                      _TerrainLayer(
                                        surface: (
                                          board: s.board,
                                          size: size,
                                          pixelRatio: View.of(context)
                                              .devicePixelRatio,
                                          artRevision: revision,
                                        ),
                                        banditTargeting:
                                            !widget.observing &&
                                            s.tactical == null &&
                                            move == _Move.bandit,
                                        banditTile: s.banditTile,
                                      ),
                                ),
                                RepaintBoundary(
                                  child: CustomPaint(
                                    painter: _ProductionPainter(s),
                                  ),
                                ),
                                RepaintBoundary(
                                  child: CustomPaint(
                                    painter: _ProductionPainter(
                                      s,
                                      numberPulse: _numberPulseController,
                                    ),
                                  ),
                                ),
                                RepaintBoundary(
                                  child: CustomPaint(
                                    key: const ValueKey(
                                      'board-interactive-paint',
                                    ),
                                    painter: _Painter(
                                      s,
                                      widget.observing || s.tactical != null
                                          ? _Move.inspect
                                          : move,
                                      selectedGuard,
                                      devicePixelRatio: View.of(context)
                                          .devicePixelRatio,
                                      boardOrigin: () =>
                                          (context.findRenderObject()!
                                                  as RenderBox)
                                              .localToGlobal(Offset.zero),
                                      showTargets:
                                          !widget.observing &&
                                          !_choosingCardTarget &&
                                          viewerSeat == s.actingSeat &&
                                          s.tactical == null,
                                      hoveredRoad:
                                          hoverPosition != null &&
                                              !widget.observing &&
                                              !_choosingCardTarget &&
                                              viewerSeat == s.actingSeat &&
                                              s.tactical == null &&
                                              (move == _Move.road ||
                                                  (move == _Move.inspect &&
                                                      s.phase ==
                                                          MatchPhase.actions))
                                          ? _roadNear(
                                              hoverPosition,
                                              BoardGeometry(size),
                                              MatchEngine.legalEdges(s),
                                            )
                                          : null,
                                      cardRoadTargets: _mapCardEdges,
                                      cardVertexTargets: _mapCardVertices,
                                      cardTileTargets: _mapCardTiles,
                                      animatedRoad: _animatedRoad,
                                      animatedRoadStart: _animatedRoadStart,
                                      roadReveal: _roadReveal,
                                      roadBreak: _roadBreakController,
                                      brokenRoads: _brokenRoadRoute,
                                      roadBreakVertex: _roadBreakVertex,
                                      roadCelebration: _crownRoadController,
                                      highlightedRoads: _crownRoadRoute,
                                      banditBlock: _banditBlockController,
                                      humiliatedBanditTile:
                                          _humiliatedBanditTile,
                                    ),
                                    child: SizedBox.expand(
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          ..._boardTargetAnchors(size),
                                          if (hover != null)
                                            Positioned(
                                              left: (hoverPosition!.dx + 16)
                                                  .clamp(
                                                    8.0,
                                                    math.max(
                                                      8.0,
                                                      size.width - 268,
                                                    ),
                                                  ),
                                              top: (hoverPosition.dy + 24)
                                                  .clamp(
                                                    8.0,
                                                    math.max(
                                                      8.0,
                                                      size.height - 100,
                                                    ),
                                                  ),
                                              child: IgnorePointer(
                                                child: Container(
                                                  key: const ValueKey(
                                                    'board-hover-hint',
                                                  ),
                                                  width: 250,
                                                  padding: const EdgeInsets.all(
                                                    10,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: gameColor(
                                                      context,
                                                      const Color(0xff101e25),
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          8,
                                                        ),
                                                    border: Border.all(
                                                      color: gameColor(
                                                        context,
                                                        const Color(0xffd6bd80),
                                                      ),
                                                    ),
                                                  ),
                                                  child: Text(
                                                    hover,
                                                    style: TextStyle(
                                                      color: gameColor(
                                                        context,
                                                        const Color(0xfff5ead3),
                                                      ),
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          if (_destruction case final loss?)
                                            IgnorePointer(
                                              child: RepaintBoundary(
                                                child: CustomPaint(
                                                  key: const ValueKey(
                                                    'card-destruction-effect',
                                                  ),
                                                  painter: _DestructionPainter(
                                                    s,
                                                    loss,
                                                    _destructionMotion,
                                                  ),
                                                  child:
                                                      const SizedBox.expand(),
                                                ),
                                              ),
                                            ),
                                          if (!widget.fastForwardingBots &&
                                              _destruction == null)
                                            BoardEventEffects(
                                              key: const ValueKey(
                                                'board-event-effects',
                                              ),
                                              eventIndex: s.events.length,
                                              event:
                                                  s.events.isEmpty ||
                                                      s.events.last
                                                          is ResolveInvasion
                                                  ? null
                                                  : s.events.last,
                                              anchor: _eventAnchor(size),
                                            ),
                                          // Later bot moves must not replace the
                                          // invasion burst before it finishes.
                                          BoardEventEffects(
                                            key: ValueKey((
                                              'invasion-effects',
                                              s.seed,
                                            )),
                                            eventIndex: s.invasions,
                                            event: const ResolveInvasion(),
                                            anchor: BoardGeometry(size).center,
                                          ),
                                        ],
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
                  ),
                );
              },
            ),
          ),
        ),
      ),
      // Show raid progress and defence versus bandit strength.
      if (showRaidHud)
        Positioned(
          top: 8,
          left: 10,
          child: _raidDefenseHud(mobileFullscreen: mobileFullscreen),
        ),
      if (MediaQuery.sizeOf(context).height >
              MediaQuery.sizeOf(context).width &&
          MediaQuery.sizeOf(context).width < 600)
        if (!widget.archivedReplay)
          Positioned(
            top: 8,
            right: 1,
            child: _emoteAnchorTarget(_emoteControlWidth),
          ),
      if (s.dice != null)
        Positioned(
          top: 52,
          right: 12,
          child: Semantics(
            label: 'Last dice total ${s.dice}',
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: gameColor(context, const Color(0xf014242b)),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: gameColor(context, const Color(0xff61716a)),
                ),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.casino_outlined,
                    size: 18,
                    color: gameColor(context, const Color(0xffe5c183)),
                  ),
                  Text(
                    '${s.dice}',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: gameColor(context, const Color(0xffefd6a3)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      if (mobileFullscreen && choice != _Move.inspect && phaseAllowsChoice)
        Positioned(
          top: 94,
          right: 6,
          child: Semantics(
            identifier: 'cancel-action-selection',
            child: IconButton(
              tooltip: 'Cancel selection',
              key: const ValueKey('cancel-action-selection'),
              onPressed: _cancelActionSelection,
              icon: const Icon(Icons.close),
            ),
          ),
        ),
    ],
  );
}
