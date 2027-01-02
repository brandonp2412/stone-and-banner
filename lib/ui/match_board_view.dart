part of 'match_screen.dart';

const _raidHudMaxWidth = 180.0;
const _raidHudCompactWidth = 96.0;

// The board, its accessibility targets and the action panel read the same
// immutable match snapshot. Calculate each candidate list once for that view.
class _BoardLegalTargets {
  _BoardLegalTargets(this.state);

  final MatchState state;
  late final villages = MatchEngine.legalVertices(state);
  late final upgrades = MatchEngine.legalUpgrades(state);
  late final roads = MatchEngine.legalEdges(state);
  late final recruits = [
    for (var v = 0; v < state.topology.vertices.length; v++)
      if (MatchEngine.legalRecruit(state, v)) v,
  ];
  late final junctions = <int>{...villages, ...upgrades, ...recruits};
}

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

  /// Where the raid card sits on a map of [size]: the top-left corner,
  /// unless a port badge needs that water. Then the nearest spot of open
  /// water, off the board, so the port keeps its place beside its own side.
  ({Rect rect, bool compact}) _raidHudRect(
    Size size, {
    required bool mobileFullscreen,
  }) {
    final portrait =
        MediaQuery.sizeOf(context).height > MediaQuery.sizeOf(context).width;
    final width = switch ((mobileFullscreen, portrait)) {
      (false, _) => _raidHudMaxWidth,
      (true, false) => 145.0,
      (true, true) => 240.0,
    };
    final ports = _naturalDockBadges(s.board, s.topology, size);
    final g = BoardGeometry(size);
    final tiles = [for (final tile in s.board.tiles) g.tile(tile.position)];
    bool free(Rect spot) =>
        !ports.any(spot.overlaps) &&
        !tiles.any((tile) => rectOverlapsTerrainHex(g, spot, tile));
    final home = Rect.fromLTWH(10, 8, width, 30);
    // The dice box, emotes and the phone's own buttons also sit on the map.
    final taken = [
      if (s.dice != null) Rect.fromLTWH(size.width - 60, 52, 48, 66),
      if (portrait && size.width < 600)
        Rect.fromLTWH(size.width - 50, 0, 50, 48),
      if (mobileFullscreen) ...[
        Rect.fromLTWH(10, size.height - 56, 128, 48),
        Rect.fromLTWH(size.width - 138, size.height - 104, 128, 96),
      ],
    ];
    // Take the free spot of open water nearest the top-left corner.
    Rect? nearest(double width, double height) {
      Rect? best;
      var bestDistance = double.infinity;
      for (var y = 8.0; y <= size.height - height - 4; y += 8) {
        for (var x = 10.0; x <= size.width - width - 10; x += 12) {
          final spot = Rect.fromLTWH(x, y, width, height);
          final distance = (spot.topLeft - home.topLeft).distance;
          if (distance >= bestDistance) continue;
          if (taken.any(spot.overlaps) || !free(spot)) continue;
          best = spot;
          bestDistance = distance;
        }
      }
      return best;
    }

    // One line of text needs 30 for its padding and border. Where the
    // board leaves no water that wide, the card folds onto two lines.
    if (nearest(width, 30) case final line?) {
      return (rect: line, compact: false);
    }
    if (nearest(_raidHudCompactWidth, 44) case final folded?) {
      return (rect: folded, compact: true);
    }
    return (rect: home, compact: false);
  }

  Widget _raidDefenseHud({
    required bool mobileFullscreen,
    bool compact = false,
  }) {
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
    final raid = Text(
      compact
          ? 'Raid $raidProgress / ${s.raidInterval}'
          : 'Raid $raidProgress / ${s.raidInterval} rounds',
      style: TextStyle(
        fontSize: 11,
        height: 1.15,
        color: raidProgress > 0 ? accent : null,
        fontWeight: roundsRemaining <= 2 ? FontWeight.w700 : null,
      ),
    );
    final defenceText = Text(
      'Defence $defence / $strength',
      style: TextStyle(
        fontSize: 11,
        height: 1.15,
        color: roundsRemaining <= 2 && defence < strength ? accent : null,
      ),
    );
    return IgnorePointer(
      child: ConstrainedBox(
        key: const ValueKey('raid-defense-hud'),
        constraints: BoxConstraints(
          minWidth: mobileFullscreen || compact ? 0 : 145,
          maxWidth: switch (true) {
            _ when compact => _raidHudCompactWidth,
            _ when !mobileFullscreen => _raidHudMaxWidth,
            _
                when MediaQuery.sizeOf(context).height >
                    MediaQuery.sizeOf(context).width =>
              240,
            _ => 145,
          },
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
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (roundsRemaining <= 1) ...[
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 13,
                          color: accent,
                        ),
                        const SizedBox(width: 3),
                      ],
                      raid,
                      if (!compact) ...[
                        const Text(' · ', style: TextStyle(fontSize: 11)),
                        defenceText,
                      ],
                    ],
                  ),
                ),
                // Where the board leaves no room for one line, the card
                // folds onto two.
                if (compact)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: defenceText,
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
    final retreats = _retreatVertices;
    if (retreats.isEmpty &&
        (widget.observing ||
            s.tactical != null ||
            (s.blocksTurnForDiscard ||
                s.pendingDiscards.containsKey(viewerSeat)) ||
            viewerSeat != s.actingSeat ||
            s.phase == MatchPhase.finished)) {
      return const [];
    }
    final geometry = BoardGeometry(size);
    final vertices = <int>{};
    final edges = <int>{};
    final tiles = <int>{};
    if (retreats.isNotEmpty) {
      vertices.addAll(retreats);
    } else if (_choosingCardTarget) {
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
            vertices.addAll(_boardTargets.villages);
            vertices.addAll(_boardTargets.upgrades);
            vertices.addAll(s.sites.keys);
            vertices.addAll(s.guards.keys);
            vertices.addAll(_boardTargets.recruits);
            edges.addAll(_boardTargets.roads);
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
          child: LayoutBuilder(
            builder: (context, box) {
              final size = Size(box.maxWidth, math.max(1, box.maxHeight));
              // Legal semantic targets depend on match state and layout, not
              // on the cursor. Preserve their widget identity on hover.
              final targetAnchors = _boardTargetAnchors(size);
              final geometry = BoardGeometry(size);
              late final legalRoads = _boardTargets.roads;
              late final selectedTargets = availableTargets;
              late final inspectVertices = _boardTargets.junctions;
              late final inspectRoads = [
                ...legalRoads,
                for (final entry in s.roads.entries)
                  if (entry.value == s.active) entry.key,
              ];
              final previewRoads =
                  !widget.observing &&
                  !_choosingCardTarget &&
                  viewerSeat == s.actingSeat &&
                  s.tactical == null &&
                  (move == _Move.road ||
                      (move == _Move.inspect && s.phase == MatchPhase.actions));
              final staticMap = <Widget>[
                ValueListenableBuilder<int>(
                  valueListenable: _tabletopRevision,
                  builder: (context, revision, _) => _TerrainLayer(
                    surface: (
                      board: s.board,
                      size: size,
                      pixelRatio: View.of(context).devicePixelRatio,
                      artRevision: revision,
                    ),
                    banditTargeting:
                        !widget.observing &&
                        s.tactical == null &&
                        move == _Move.bandit,
                    banditTile: s.banditTile,
                  ),
                ),
                _ProductionLayer(
                  state: s,
                  size: size,
                  pixelRatio: View.of(context).devicePixelRatio,
                  pulse: _numberPulseController,
                ),
                RepaintBoundary(
                  child: CustomPaint(
                    key: const ValueKey('board-bandit-paint'),
                    painter: _BanditPainter(
                      s.board,
                      s.banditTile,
                      _banditBlockController,
                      _humiliatedBanditTile,
                    ),
                  ),
                ),
              ];
              // Keep port badges from being drawn behind the raid HUD.
              final raidHudRect = showRaidHud
                  ? _raidHudRect(size, mobileFullscreen: mobileFullscreen).rect
                  : null;
              // On a phone the Actions and turn buttons sit on the bottom
              // corners of the map. Keep port badges out from behind them.
              final mapControls = <Rect>[
                // The last dice total sits on the map's top-right.
                if (s.dice != null)
                  Rect.fromLTWH(size.width - 60, 52, 48, 66).inflate(4),
              ];
              if (mobileFullscreen &&
                  !_resourceComposerOpen &&
                  _mobilePage == null) {
                final targetBar = _choosingCardTarget && !widget.observing;
                final leftWidth = targetBar
                    ? math.min(300.0, size.width - 20)
                    : 128.0;
                mapControls.add(
                  Rect.fromLTWH(10, size.height - 56, leftWidth, 48).inflate(4),
                );
                if (!targetBar && s.phase != MatchPhase.finished) {
                  final undo =
                      s.phase == MatchPhase.actions &&
                      s.tactical == null &&
                      !widget.observing &&
                      s.actingSeat == viewerSeat &&
                      widget.onUndo != null;
                  final width = math.min(128.0, size.width * .34);
                  final height = undo ? 96.0 : 48.0;
                  mapControls.add(
                    Rect.fromLTWH(
                      size.width - 10 - width,
                      size.height - 8 - height,
                      width,
                      height,
                    ).inflate(4),
                  );
                }
              }
              Widget dockLayer({required bool labels}) => IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _DockPainter(
                      s.board,
                      s.topology,
                      raidHud: raidHudRect,
                      sites: s.sites,
                      controls: mapControls,
                      labels: labels,
                      light: Theme.of(context).brightness == Brightness.light,
                    ),
                  ),
                ),
              );
              // Trading-edge marks sit under roads and buildings; the
              // badges sit over every piece.
              final dockEdges = dockLayer(labels: false);
              final docks = dockLayer(labels: true);
              final effects = <Widget>[
                if (_lossMarks.any(_showsLossMark))
                  IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        key: const ValueKey('loss-marks'),
                        painter: _LossMarkPainter(s, [
                          ..._lossMarks.where(_showsLossMark),
                        ]),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                if (_destruction case final loss?
                    when !MediaQuery.disableAnimationsOf(context))
                  IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        key: const ValueKey('card-destruction-effect'),
                        painter: _DestructionPainter(
                          s,
                          loss,
                          _destructionMotion,
                          personal: loss.owner == viewerSeat,
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                if (_destruction case final loss? when loss.owner == viewerSeat)
                  _lossBanner(loss, geometry),
                if (!widget.fastForwardingBots && _destruction == null)
                  BoardEventEffects(
                    key: const ValueKey('board-event-effects'),
                    eventIndex: s.events.length,
                    event: s.events.isEmpty || s.events.last is ResolveInvasion
                        ? null
                        : s.events.last,
                    anchor: _eventAnchor(size),
                  ),
                // Later bot moves must not replace the
                // invasion burst before it finishes.
                BoardEventEffects(
                  key: ValueKey(('invasion-effects', s.seed)),
                  eventIndex: s.invasions,
                  event: const ResolveInvasion(),
                  anchor: geometry.center,
                ),
              ];
              // Keep paint and effect widgets stable between pointer updates.
              // A road preview invalidates the pieces only when its edge changes.
              Widget? mapPieces;
              int? previousRoad;
              Widget pieces(int? road) {
                if (mapPieces case final cached? when road == previousRoad) {
                  return cached;
                }
                previousRoad = road;
                return mapPieces = RepaintBoundary(
                  child: CustomPaint(
                    key: const ValueKey('board-interactive-paint'),
                    painter: _Painter(
                      _boardTargets,
                      widget.observing || s.tactical != null
                          ? _Move.inspect
                          : move,
                      selectedGuard,
                      showTargets:
                          !widget.observing &&
                          !_choosingCardTarget &&
                          viewerSeat == s.actingSeat &&
                          s.tactical == null,
                      hoveredRoad: road,
                      cardRoadTargets: _mapCardEdges,
                      cardVertexTargets: _mapCardVertices.isEmpty
                          ? _retreatVertices
                          : _mapCardVertices,
                      cardTileTargets: _mapCardTiles,
                      animatedRoad: _animatedRoad,
                      animatedRoadStart: _animatedRoadStart,
                      roadReveal: _roadReveal,
                      roadBreak: _roadBreakController,
                      brokenRoads: _brokenRoadRoute,
                      roadBreakVertex: _roadBreakVertex,
                      roadCelebration: _crownRoadController,
                      highlightedRoads: _crownRoadRoute,
                    ),
                    child: const SizedBox.expand(),
                  ),
                );
              }

              return ValueListenableBuilder<Offset?>(
                valueListenable: _boardHoverPosition,
                builder: (context, hoverPosition, _) {
                  // Keep pointer motion local to the map, rather than rebuilding the
                  // player bar, action panel, and trade calculations on every event.
                  // Keep the instruction strip outside the interactive map coordinates.
                  final hover = hoverPosition == null
                      ? null
                      : _boardHover(
                          hoverPosition,
                          geometry,
                          targets: selectedTargets,
                          inspectVertices: () => inspectVertices,
                          inspectRoads: () => inspectRoads,
                        );
                  final hoveredRoad = hoverPosition != null && previewRoads
                      ? _roadNear(hoverPosition, geometry, legalRoads)
                      : null;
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
                                  _retreatVertices.isNotEmpty ||
                                      s.tactical == null &&
                                          (!s.blocksTurnForDiscard &&
                                              !s.pendingDiscards.containsKey(
                                                viewerSeat,
                                              )) &&
                                          !widget.observing
                                  ? (details) =>
                                        tapBoard(details.localPosition, size)
                                  : null,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  ...staticMap,
                                  dockEdges,
                                  pieces(hoveredRoad),
                                  docks,
                                  Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      ...targetAnchors,
                                      if (hover != null)
                                        Positioned(
                                          left: (hoverPosition!.dx + 16).clamp(
                                            8.0,
                                            math.max(8.0, size.width - 268),
                                          ),
                                          top: (hoverPosition.dy + 24).clamp(
                                            8.0,
                                            math.max(8.0, size.height - 100),
                                          ),
                                          child: IgnorePointer(
                                            child: RepaintBoundary(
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
                                                      BorderRadius.circular(8),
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
                                        ),
                                      ...effects,
                                    ],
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
              );
            },
          ),
        ),
      ),
      // Show raid progress and defence versus bandit strength.
      if (showRaidHud)
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, box) {
              final spot = _raidHudRect(
                Size(box.maxWidth, math.max(1, box.maxHeight)),
                mobileFullscreen: mobileFullscreen,
              );
              return Stack(
                children: [
                  Positioned(
                    top: spot.rect.top,
                    left: spot.rect.left,
                    child: _raidDefenseHud(
                      mobileFullscreen: mobileFullscreen,
                      compact: spot.compact,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      if (MediaQuery.sizeOf(context).height >
              MediaQuery.sizeOf(context).width &&
          MediaQuery.sizeOf(context).width < 600)
        if (!widget.archivedReplay)
          Positioned(top: 8, right: 1, child: _emoteAnchorTarget()),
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
