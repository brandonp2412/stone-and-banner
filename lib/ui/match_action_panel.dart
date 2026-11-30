part of 'match_screen.dart';

extension _MatchActionPanel on _MatchViewState {
  Widget _heading(String title, String subtitle) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: gameColor(context, const Color(0xffefd6a3)),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: 12,
            color: gameColor(context, const Color(0xffabbfc2)),
          ),
        ),
      ],
    ),
  );

  Widget _buildAction(
    _Move action,
    IconData icon,
    String name,
    String cost,
    bool enabled,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Tooltip(
      message: '$name · $cost',
      child: Semantics(
        identifier: 'build-${action.name}',
        child: OutlinedButton(
          key: ValueKey('build-${action.name}'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            minimumSize: const Size.fromHeight(52),
            alignment: Alignment.centerLeft,
            disabledForegroundColor:
                Theme.of(context).brightness == Brightness.light
                ? gameColor(context, const Color(0xffabbfc2))
                : null,
            backgroundColor: choice == action
                ? gameColor(context, const Color(0xff354e4b))
                : gameColor(context, const Color(0xff20343c)),
            side: BorderSide(
              color: choice == action
                  ? gameColor(context, const Color(0xffe5c183))
                  : gameColor(context, const Color(0xff40565b)),
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed:
              (enabled || choice == action) &&
                  phaseAllowsChoice &&
                  !widget.observing &&
                  s.tactical == null
              ? () => _toggleAction(action)
              : null,
          child: Row(
            children: [
              switch (action) {
                _Move.road => _tabletopIcon('road', 24),
                _Move.village => _tabletopIcon('village', 24),
                _Move.upgrade => _tabletopIcon('town', 24),
                _Move.fortify => _tabletopIcon('defense', 24),
                _ => Icon(icon, size: 24),
              },
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: TextStyle(fontWeight: FontWeight.w700)),
                    // Measure every changing cost at this width and text scale.
                    // Discounts and rebuilding must not move subsequent actions.
                    Stack(
                      children: [
                        for (final label in {
                          cost,
                          if (action == _Move.road)
                            _costLabel(MatchEngine.roadCost),
                          if (action == _Move.recruit)
                            _costLabel(MatchEngine.recruitCost),
                          if (action == _Move.upgrade)
                            'Town: ${_costLabel(MatchEngine.townCost)}\n'
                                'Capital: ${_costLabel(MatchEngine.capitalCost)}\n'
                                'Rebuild: ${_costLabel(MatchEngine.rebuildCost)}',
                        })
                          Visibility(
                            visible: label == cost,
                            maintainSize: true,
                            maintainAnimation: true,
                            maintainState: true,
                            child: ResourceLabel(
                              label,
                              adaptive: true,
                              style: TextStyle(
                                fontSize: 11,
                                color: gameColor(
                                  context,
                                  const Color(0xffabbfc2),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Visibility(
                visible: choice == action,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: const Icon(Icons.check_circle_outline, size: 20),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _backToBoardAction() => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        onPressed: () => _updateView(() => _mobilePage = null),
        icon: const Icon(Icons.map_outlined),
        label: const Text('Return to board'),
      ),
    ),
  );

  Widget _waitingStatus() {
    if (!widget.online ||
        ((_waitingFeedback?.isNotEmpty != true) && s.pendingDiscards.isEmpty)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!widget.observing)
            Text(
              'Your turn',
              style: TextStyle(
                color: gameColor(context, const Color(0xffe5c183)),
              ),
            ),
          Text(
            s.players[s.actingSeat].id,
            key: const ValueKey('acting-player-status'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (_waitingFeedback?.isNotEmpty == true)
            Text(
              _waitingFeedback!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12),
            ),
        ],
      ),
    );
  }

  Widget _desktopActionPanel(MatchPhase phase, int tab) => Scrollbar(
    key: ValueKey(tab),
    controller: _panelScroll[tab],
    thumbVisibility: true,
    interactive: true,
    child: ListView(
      controller: _panelScroll[tab],
      key: PageStorageKey('panel-$tab'),
      padding: EdgeInsets.symmetric(
        horizontal: _compact ? 8 : 12,
        vertical: _compact ? 4 : 12,
      ),
      children: [_waitingStatus(), ..._panelContents(phase, tab)],
    ),
  );

  List<Widget> _panelContents(MatchPhase phase, int tab) {
    if (widget.observing) phase = MatchPhase.actions;
    if (tab == 0) {
      return [
        if (phase != MatchPhase.actions && phase != MatchPhase.roll)
          _heading(
            _instruction,
            phase == MatchPhase.actions
                ? 'Choose a piece, then tap the map.'
                : phase == MatchPhase.setupVillage ||
                      phase == MatchPhase.setupRoad
                ? 'Place your starting pieces to begin.'
                : _hint,
          ),
        if (phase == MatchPhase.setupVillage ||
            phase == MatchPhase.setupRoad) ...[
          _tabletopIcon(
            phase == MatchPhase.setupRoad
                ? 'road'
                : s.setupStep < s.players.length
                ? 'village'
                : 'town',
            48,
          ),

          const SizedBox(height: 12),
          Text(
            phase == MatchPhase.setupVillage
                ? (s.setupStep < s.players.length
                      ? 'Village · free'
                      : 'Town · free')
                : 'Road · free',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            phase == MatchPhase.setupRoad
                ? 'Tap an edge beside your new settlement.'
                : 'Tap a glowing mark on the map.',
            style: TextStyle(
              fontSize: 12,
              color: gameColor(context, const Color(0xffabbfc2)),
            ),
          ),
        ],
        if (phase != MatchPhase.setupVillage &&
            phase != MatchPhase.setupRoad) ...[
          AdaptiveActionGrid(
            children: [
              _buildAction(
                _Move.road,
                Icons.route,
                'Road',
                s.roads.values.where((seat) => seat == viewerSeat).length >=
                        MatchEngine.roadLimit
                    ? 'No roads left (${MatchEngine.roadLimit}/${MatchEngine.roadLimit} built)'
                    : '${_costLabel(MatchEngine.effectiveRoadCost(s))} · ${MatchEngine.roadLimit - s.roads.values.where((seat) => seat == viewerSeat).length} roads left',
                MatchEngine.legalEdges(s).isNotEmpty,
              ),
              _buildAction(
                _Move.village,
                Icons.holiday_village,
                'Village',
                _costLabel(MatchEngine.villageCost),
                MatchEngine.legalVertices(s).isNotEmpty,
              ),
              _buildAction(
                _Move.upgrade,
                Icons.location_city,
                'Upgrade',
                _upgradeCostLabel(),
                MatchEngine.legalUpgrades(s).isNotEmpty,
              ),

              _buildAction(
                _Move.fortify,
                Icons.shield_outlined,
                'Fortify',
                _costLabel(MatchEngine.fortCost),
                s.sites.keys.any((v) => MatchEngine.legalFort(s, v)),
              ),
              _buildAction(
                _Move.recruit,
                Icons.person_add_alt,
                'Recruit Guard',
                _costLabel(
                  s.current.level(StrategyDeck.governance) >= 4
                      ? {Resource.wool: 1}
                      : MatchEngine.recruitCost,
                ),
                List.generate(
                  s.topology.vertices.length,
                  (v) => v,
                ).any((v) => MatchEngine.legalRecruit(s, v)),
              ),
              _buildAction(
                _Move.activate,
                Icons.bolt,
                'Activate Guard',
                _costLabel(MatchEngine.activateCost),
                s.guards.keys.any((v) => MatchEngine.legalActivate(s, v)),
              ),
              _buildAction(
                _Move.promote,
                Icons.upgrade,
                'Upgrade Guard',
                'Sentinel → Warden: ${_costLabel(MatchEngine.promotionCost(GuardRank.sentinel))}\nWarden → Champion: ${_costLabel(MatchEngine.promotionCost(GuardRank.warden))}',
                s.guards.keys.any((v) => MatchEngine.legalPromote(s, v)),
              ),
              _buildAction(
                _Move.guardMove,
                Icons.open_with,
                'Move Guard',
                'Free · active Guard, once per turn\nAlong connected owned roads; displace a weaker enemy Guard',
                s.guards.keys.any(
                  (v) =>
                      s.guards[v]!.owner == s.active &&
                      MatchEngine.legalGuardDestinations(s, v).isNotEmpty,
                ),
              ),
            ],
          ),
        ],
        if (phase == MatchPhase.invasion)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InvasionMeter(
                    state: s,
                    compact: MediaQuery.sizeOf(context).width < 900,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Expected: ${MatchEngine.invasionForecast(s)}',
                    maxLines: MediaQuery.sizeOf(context).width < 900 ? 2 : null,
                    overflow: MediaQuery.sizeOf(context).width < 900
                        ? TextOverflow.ellipsis
                        : null,
                  ),
                  if (MediaQuery.sizeOf(context).width >= 900)
                    const Text(
                      'Active Guards and Fortifications defend the realm.',
                    ),
                ],
              ),
            ),
          ),

        if (phase == MatchPhase.bandit && s.pendingDiscards.isEmpty)
          Text(
            'Choose a different hex. Any theft and response will be resolved before building.',
            style: TextStyle(
              fontSize: 12,
              color: gameColor(context, const Color(0xffabbfc2)),
            ),
          ),
      ];
    }
    if (tab == 1) {
      return [
        TradeMarket(
          state: s,
          computerSeats: widget.computerSeats,
          hiddenIncomingOfferId: _incomingTradeOpen
              ? _incomingDialogOfferId
              : null,
          allowOffers: !widget.observing,
          allowCounters: !widget.observing || widget.tradeReplyAllowed,
          privateOpponentHands: widget.online,
          onBank: exchange,
          onOffer: offer,
          onCounter: offer,
          onEvent: send,
          viewerSeat: viewerSeat,
        ),
      ];
    }
    if (tab == 2) {
      return [
        StrategyHand(
          allowActions: !widget.observing && s.active == viewerSeat,
          state: s.active == viewerSeat ? s : s.copyWith(active: viewerSeat),
          onEvent: send,
          onChooseOnMap: _chooseCardTarget,
          selectedMapHandIndex: _choosingCardTarget
              ? _mapCardOptions.first.handIndex
              : null,
          onCancelMapTarget: _cancelActionSelection,
          onOpenRealm: _mobilePage == null
              ? null
              : () => _openMobileCategory(3),
          onlineOptions: widget.online
              ? (widget.onlineView?['options'] as Map?)
              : null,
        ),
      ];
    }
    return [
      Semantics(
        identifier: 'realm-developments',
        child: AdaptiveActionGrid(
          key: const ValueKey('realm-developments'),
          children: [
            for (final track in StrategyDeck.values) _developmentCard(track),
          ],
        ),
      ),
    ];
  }

  Widget _developmentCard(StrategyDeck track) {
    final level = s.players[viewerSeat].level(track);
    final complete = level == track.tiers.length;
    final terrain = terrainLabel(track.sourceLand);
    final rolls = MatchEngine.developmentHexes(
      s,
      track,
      viewerSeat,
    ).map((hex) => hex.productionNumber!).toList()..sort();
    final accent = switch (track) {
      StrategyDeck.innovation => gameColor(context, const Color(0xff8ebdff)),
      StrategyDeck.commerce => gameColor(context, const Color(0xff6de0ae)),
      StrategyDeck.governance => gameColor(context, const Color(0xffe5c183)),
    };
    final surface = gameColor(context, const Color(0xff182a31));
    final muted = gameColor(context, const Color(0xffadc4c6));
    final edge = Color.alphaBlend(accent.withValues(alpha: .35), surface);
    final canDevelop =
        !widget.observing &&
        s.active == viewerSeat &&
        MatchEngine.canDevelop(s, track);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: edge),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color.alphaBlend(
                      accent.withValues(alpha: .12),
                      surface,
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                left: 80,
                child: ValueListenableBuilder<int>(
                  valueListenable: _tabletopRevision,
                  builder: (context, revision, child) => RawImage(
                    image: _tabletopArt[track.sourceLand.name],
                    fit: BoxFit.cover,
                    opacity: const AlwaysStoppedAnimation(.8),
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [surface, surface.withValues(alpha: .32)],
                      stops: const [.24, 1],
                    ),
                    border: Border(bottom: BorderSide(color: edge)),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: surface,
                            border: Border.all(color: edge),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: ExcludeSemantics(
                            child: ResourceIcon(track.commodity, size: 20),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            track.name[0].toUpperCase() +
                                track.name.substring(1),
                            style: TextStyle(
                              color: accent,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '$level/${track.tiers.length}',
                          semanticsLabel:
                              'Level $level of ${track.tiers.length}',
                          style: TextStyle(
                            color: accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (var tier = 0; tier < track.tiers.length; tier++)
                          Expanded(
                            child: Container(
                              height: 4,
                              margin: EdgeInsets.only(left: tier == 0 ? 0 : 4),
                              decoration: BoxDecoration(
                                color: tier < level ? accent : surface,
                                border: Border.all(
                                  color: tier < level ? accent : edge,
                                ),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  complete ? 'Complete' : 'Next: ${track.tiers[level]}',
                  style: TextStyle(
                    color: gameColor(context, const Color(0xffdce8e9)),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _developmentEffect(s, track, complete ? level : level + 1),
                  style: TextStyle(fontSize: 12, color: muted),
                ),
                const SizedBox(height: 8),
                Text(
                  rolls.isEmpty
                      ? 'Requires your Town or Capital on a $terrain hex'
                      : '$terrain hexes · ${rolls.join(', ')}',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
                if (!complete) ...[
                  const SizedBox(height: 8),
                  ResourceLabel(
                    'Cost: ${_costLabel(MatchEngine.developmentCost(s, track, level + 1))}',
                    adaptive: true,
                    style: TextStyle(
                      color: gameColor(context, const Color(0xffdce8e9)),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 5),
                Semantics(
                  identifier: 'develop-${track.name}',
                  child: OutlinedButton(
                    key: ValueKey('develop-${track.name}'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: accent,
                      side: BorderSide(color: canDevelop ? accent : edge),
                    ),
                    onPressed: canDevelop
                        ? () => send(DevelopTown(track))
                        : null,
                    child: Text(
                      complete ? 'Max level' : 'Develop ${track.name}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  VoidCallback? get _turnActionCallback =>
      widget.observing || (widget.online && s.actingSeat != viewerSeat)
      ? null
      : switch (s.phase) {
          MatchPhase.roll => () {
            final (a, b) = widget.online ? (0, 0) : MatchEngine.expectedDice(s);
            send(RollDice(a, b));
          },
          MatchPhase.actions => () => send(const EndTurn()),
          MatchPhase.invasion => () => send(const ResolveInvasion()),
          _ => null,
        };

  Widget _turnButtons({bool compact = false}) {
    final undo =
        s.phase == MatchPhase.actions &&
            s.tactical == null &&
            !widget.observing &&
            !widget.online &&
            s.actingSeat == viewerSeat
        ? widget.onUndo
        : null;
    final undoButton = AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.bottomCenter,
        fit: StackFit.passthrough,
        children: [...previous, if (current != null) current],
      ),
      transitionBuilder: (child, animation) {
        final fade = FadeTransition(opacity: animation, child: child);
        return compact
            ? SizeTransition(
                sizeFactor: animation,
                alignment: Alignment.bottomCenter,
                child: fade,
              )
            : fade;
      },
      child: undo == null
          ? const SizedBox.shrink(key: ValueKey('no-undo'))
          : Padding(
              key: const ValueKey('undo-visible'),
              padding: compact
                  ? const EdgeInsets.only(bottom: 4)
                  : const EdgeInsets.only(right: 4),
              child: Semantics(
                identifier: 'undo-move',
                child: OutlinedButton.icon(
                  key: const ValueKey('undo-move'),
                  onPressed: () {
                    // Read the current callback, including during exit animation.
                    widget.onUndo?.call();
                    _cancelActionSelection();
                  },
                  style: OutlinedButton.styleFrom(
                    minimumSize: Size(0, compact ? 42 : 48),
                    padding: compact
                        ? const EdgeInsets.symmetric(horizontal: 6)
                        : null,
                    backgroundColor: gameColor(
                      context,
                      const Color(0xff20343c),
                    ),
                    foregroundColor: gameColor(
                      context,
                      const Color(0xffefd6a3),
                    ),
                    textStyle: compact
                        ? Theme.of(context).textTheme.labelLarge
                              ?.copyWith(fontSize: 13)
                        : null,
                  ),
                  icon: const Icon(Icons.undo, size: 18),
                  label: const Text(
                    'Undo',
                    style: TextStyle(fontFamily: 'NotoSans'),
                  ),
                ),
              ),
            ),
    );
    final turnButton = _turnButton(compact: compact);
    if (compact) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [undoButton, turnButton],
      );
    }
    if (s.phase != MatchPhase.actions) return turnButton;
    return Row(
      children: [
        Expanded(child: undoButton),
        Expanded(child: turnButton),
      ],
    );
  }

  Widget _turnButton({bool compact = false}) =>
      s.phase == MatchPhase.setupVillage ||
          s.phase == MatchPhase.setupRoad ||
          s.phase == MatchPhase.bandit
      ? const SizedBox.shrink()
      : Tooltip(
          message: s.phase == MatchPhase.roll
              ? 'Roll'
              : s.phase == MatchPhase.actions
              ? 'Done'
              : _instruction,
          key: _turnHintTarget,
          child: Semantics(
            identifier: 'turn-${s.phase.name}',
            child: FilledButton.icon(
              key: ValueKey('turn-${s.phase.name}'),
              style: FilledButton.styleFrom(
                minimumSize: Size(0, compact ? 42 : 48),
                padding: compact
                    ? const EdgeInsets.symmetric(horizontal: 10)
                    : null,
                textStyle: compact
                    ? Theme.of(context).textTheme.labelLarge
                          ?.copyWith(fontSize: 13)
                    : null,
                disabledBackgroundColor: gameColor(
                  context,
                  const Color(0xff425963),
                  light: const Color(0xffeee9df),
                ),
                disabledForegroundColor: gameColor(
                  context,
                  const Color(0xfff4eee2),
                  light: const Color(0xff405458),
                ),
                backgroundColor: gameColor(context, const Color(0xffe5c183)),
                foregroundColor: gameColor(context, const Color(0xff28271e)),
              ),
              onPressed: _turnActionCallback,
              icon: Icon(
                s.phase == MatchPhase.roll
                    ? Icons.casino_outlined
                    : s.phase == MatchPhase.invasion
                    ? Icons.shield_outlined
                    : s.phase == MatchPhase.setupVillage ||
                          s.phase == MatchPhase.setupRoad ||
                          s.phase == MatchPhase.bandit
                    ? Icons.format_list_numbered
                    : Icons.check_circle_outline,
              ),
              label: Text(
                s.phase == MatchPhase.roll
                    ? 'Roll'
                    : s.phase == MatchPhase.invasion
                    ? compact
                          ? 'Resolve'
                          : 'Resolve Invasion'
                    : s.phase == MatchPhase.actions
                    ? 'Done'
                    : s.phase == MatchPhase.setupVillage
                    ? compact
                          ? 'Site'
                          : 'Choose site'
                    : s.phase == MatchPhase.setupRoad
                    ? compact
                          ? 'Road'
                          : 'Choose road'
                    : s.phase == MatchPhase.bandit
                    ? compact
                          ? 'Bandit'
                          : 'Move Bandit'
                    : s.phase == MatchPhase.finished
                    ? 'Done'
                    : 'Choose on map',
                style: TextStyle(
                  fontFamily: 'NotoSans',
                  color: gameColor(context, const Color(0xff172b33)),
                ),
              ),
            ),
          ),
        );
}
