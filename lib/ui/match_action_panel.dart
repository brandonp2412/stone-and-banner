part of 'match_screen.dart';

extension _MatchActionPanel on _MatchViewState {
  Widget _buildAction(
    _Move action,
    IconData icon,
    String name,
    String cost,
    bool available,
  ) {
    final enabled =
        (available || choice == action) &&
        phaseAllowsChoice &&
        _turnBlockReason == null;
    final inputs = (
      name,
      cost,
      enabled,
      choice == action,
      Theme.of(context).brightness,
    );
    if (_actionButtons[action] case (final previous, final button)
        when previous == inputs) {
      return button;
    }
    final button = _actionButton(action, icon, name, cost, enabled);
    _actionButtons[action] = (inputs, button);
    return button;
  }

  Widget _actionButton(
    _Move action,
    IconData icon,
    String name,
    String cost,
    bool enabled,
  ) {
    return Padding(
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
              disabledForegroundColor: gameColor(
                context,
                const Color(0xffdce8e9),
              ),
              disabledBackgroundColor: gameColor(
                context,
                const Color(0xff192a30),
                light: const Color(0xfff6f3ed),
              ),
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
            onPressed: enabled ? () => _toggleAction(action) : null,
            child: Opacity(
              opacity: enabled ? 1 : .7,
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
                        Text(
                          name,
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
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
      ),
    );
  }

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
        ((_waitingFeedback?.isNotEmpty != true) &&
            (!s.blocksTurnForDiscard &&
                !s.pendingDiscards.containsKey(viewerSeat)))) {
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

  Widget _buildGrid() {
    final roadsBuilt = s.roads.values
        .where((seat) => seat == viewerSeat)
        .length;
    final buttons = <Widget>[
      _buildAction(
        _Move.road,
        Icons.route,
        'Road',
        roadsBuilt >= MatchEngine.roadLimit
            ? 'No roads left (${MatchEngine.roadLimit}/${MatchEngine.roadLimit} built)'
            : '${_costLabel(MatchEngine.effectiveRoadCost(s, seat: viewerSeat))} · ${MatchEngine.roadLimit - roadsBuilt} roads left',
        _boardTargets.roads.isNotEmpty,
      ),
      _buildAction(
        _Move.village,
        Icons.holiday_village,
        'Village',
        _costLabel(MatchEngine.villageCost),
        _boardTargets.villages.isNotEmpty,
      ),
      _buildAction(
        _Move.upgrade,
        Icons.location_city,
        'Upgrade',
        _upgradeCostLabel(),
        _boardTargets.upgrades.isNotEmpty,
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
          s.players[viewerSeat].level(StrategyDeck.governance) >= 4
              ? {Resource.wool: 1}
              : MatchEngine.recruitCost,
        ),
        _boardTargets.recruits.isNotEmpty,
      ),
      _buildAction(
        _Move.activate,
        Icons.bolt,
        'Activate Guard',
        MatchEngine.activationCost(s).isEmpty
            ? 'Free'
            : _costLabel(MatchEngine.activationCost(s)),
        s.guards.keys.any((v) => MatchEngine.legalActivate(s, v)),
      ),
      _buildAction(
        _Move.promote,
        Icons.upgrade,
        'Upgrade Guard',
        'Sentinel to Warden: ${_costLabel(MatchEngine.promotionCost(GuardRank.sentinel))}\nWarden to Champion: ${_costLabel(MatchEngine.promotionCost(GuardRank.warden))}',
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
    ];
    // Unchanged buttons keep their widgets; when none changed, keep the grid
    // too so a state change does not rebuild or re-lay out the panel.
    if (_lastBuildGrid case (final previous, final grid)
        when listEquals(previous, buttons)) {
      return grid;
    }
    final grid = AdaptiveActionGrid(children: buttons);
    _lastBuildGrid = (buttons, grid);
    return grid;
  }

  List<Widget> _panelContents(MatchPhase phase, int tab) {
    if (widget.observing) phase = MatchPhase.actions;
    if (tab == 0) {
      return [
        _buildGrid(),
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

        if (phase == MatchPhase.bandit &&
            (!s.blocksTurnForDiscard &&
                !s.pendingDiscards.containsKey(viewerSeat)))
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
          allowOffers: _canOpenTrade,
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
          state: _cardState,
          onOpenCard: _openCard,
          selectedMapHandIndex: _choosingCardTarget
              ? _mapCardOptions.first.handIndex
              : null,
          onCancelMapTarget: _cancelActionSelection,
          onOpenRealm: _mobilePage == null
              ? null
              : () => _openMobileCategory(3),
        ),
      ];
    }
    return [
      Semantics(
        identifier: 'realm-developments',
        child: LayoutBuilder(
          key: const ValueKey('realm-developments'),
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final wide = constraints.maxWidth >= 720 * scale;
            final branches = [
              for (final track in StrategyDeck.values) _developmentCard(track),
            ];
            return DecoratedBox(
              decoration: BoxDecoration(
                color: gameColor(context, const Color(0xff182a31)),
                border: Border.all(
                  color: gameColor(context, const Color(0xff40565b)),
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < branches.length; i++) ...[
                          if (i > 0) const SizedBox(width: 1),
                          Expanded(child: branches[i]),
                        ],
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < branches.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          branches[i],
                        ],
                      ],
                    ),
            );
          },
        ),
      ),
    ];
  }

  String _developBlockReason(StrategyDeck track) {
    if (s.active != viewerSeat) return 'Wait for your turn.';
    if (s.phase != MatchPhase.actions) {
      return 'Available during the action phase.';
    }
    if (!s.sites.values.any(
      (site) => site.owner == viewerSeat && site.structure != Structure.village,
    )) {
      return 'Needs a Town or Capital.';
    }
    final level = s.players[viewerSeat].level(track);
    if (!MatchEngine.affordable(
      s,
      MatchEngine.developmentCost(s, track, level + 1),
    )) {
      return 'Not enough goods yet.';
    }
    return 'Needs a ${terrainLabel(track.sourceLand)} hex next to a Town or Capital.';
  }

  Widget _developmentCard(StrategyDeck track) {
    final level = s.players[viewerSeat].level(track);
    final complete = level == track.tiers.length;
    final nextTier = complete ? level : level + 1;
    final previewKey = (viewerSeat, track);
    final previewTier = _realmPreviewTiers[previewKey] ?? nextTier;
    final previewing = previewTier != nextTier;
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
    final ink = gameColor(context, const Color(0xffdce8e9));
    final edge = Color.alphaBlend(accent.withValues(alpha: .35), surface);
    final canDevelop =
        !widget.observing &&
        s.active == viewerSeat &&
        MatchEngine.canDevelop(s, track);
    final title = track.name[0].toUpperCase() + track.name.substring(1);

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Stack(
              children: [
                Positioned.fill(
                  child: ValueListenableBuilder<int>(
                    valueListenable: _tabletopRevision,
                    builder: (context, revision, child) => RawImage(
                      image: _tabletopArt[track.sourceLand.name],
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [surface, surface.withValues(alpha: .72)],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      ExcludeSemantics(
                        child: ResourceIcon(track.commodity, size: 23),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            color: accent,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        '$level/${track.tiers.length}',
                        semanticsLabel: 'Level $level of ${track.tiers.length}',
                        style: TextStyle(
                          color: ink,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (var tier = 1; tier <= track.tiers.length; tier++) ...[
                if (tier > 1)
                  Expanded(
                    child: Container(
                      height: 1,
                      color: tier <= level ? accent : edge,
                    ),
                  ),
                Semantics(
                  identifier: 'realm-tier-${track.name}-$tier',
                  button: true,
                  selected: previewTier == tier,
                  label:
                      'Tier $tier: ${track.tiers[tier - 1]}'
                      '${tier <= level ? ', unlocked' : ''}',
                  child: Tooltip(
                    message: track.tiers[tier - 1],
                    child: InkWell(
                      key: ValueKey('realm-tier-${track.name}-$tier'),
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => _updateView(() {
                        if (previewTier == tier || tier == nextTier) {
                          _realmPreviewTiers.remove(previewKey);
                        } else {
                          _realmPreviewTiers[previewKey] = tier;
                        }
                      }),
                      child: SizedBox(
                        width: 38,
                        height: 38,
                        child: Center(
                          child: Container(
                            width: 25,
                            height: 25,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: tier <= level ? accent : surface,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: switch (true) {
                                  _ when previewTier == tier && tier <= level =>
                                    ink,
                                  _ when previewTier == tier => accent,
                                  _ => edge,
                                },
                                width: previewTier == tier ? 2 : 1,
                              ),
                            ),
                            child: ExcludeSemantics(
                              child: tier <= level
                                  ? Icon(Icons.check, size: 15, color: surface)
                                  : Text(
                                      '$tier',
                                      style: TextStyle(
                                        color: switch (previewTier == tier) {
                                          true => accent,
                                          false => muted,
                                        },
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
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
            ],
          ),
          const SizedBox(height: 6),
          Text(
            switch (true) {
              _ when previewing =>
                'Tier $previewTier · ${track.tiers[previewTier - 1]}',
              _ when complete => 'Complete',
              _ => track.tiers[level],
            },
            style: TextStyle(
              color: ink,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            _developmentEffect(s, track, previewTier),
            style: TextStyle(fontSize: 12, height: 1.3, color: ink),
          ),
          const SizedBox(height: 5),
          Text(
            rolls.isEmpty
                ? 'Town or Capital needed · $terrain'
                : '$terrain hexes · ${rolls.join(', ')}',
            style: TextStyle(fontSize: 12, color: muted),
          ),
          if (!complete) ...[
            const SizedBox(height: 4),
            if (previewing)
              Text(
                'Next upgrade: ${track.tiers[level]}',
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ResourceLabel(
              'Cost: ${_costLabel(MatchEngine.developmentCost(s, track, level + 1))}',
              adaptive: true,
              style: TextStyle(
                color: ink,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (!complete && !canDevelop && !widget.observing) ...[
            const SizedBox(height: 4),
            Text(
              _developBlockReason(track),
              key: ValueKey('develop-reason-${track.name}'),
              style: TextStyle(
                fontSize: 12,
                fontStyle: FontStyle.italic,
                color: muted,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Semantics(
            identifier: 'develop-${track.name}',
            child: OutlinedButton(
              key: ValueKey('develop-${track.name}'),
              style: OutlinedButton.styleFrom(
                foregroundColor: canDevelop ? surface : muted,
                backgroundColor: canDevelop ? accent : null,
                side: BorderSide(color: canDevelop ? accent : edge),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size.fromHeight(40),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: canDevelop && _turnBlockReason == null
                  ? () {
                      _updateView(() => _realmPreviewTiers.remove(previewKey));
                      send(DevelopTown(track));
                    }
                  : null,
              child: Text(
                complete ? 'Max level' : 'Develop ${track.name}',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      ),
    );
  }

  VoidCallback? get _turnActionCallback => switch (true) {
    _ when _turnBlockReason != null => null,
    _ => switch (s.phase) {
      MatchPhase.roll => () {
        final (a, b) = widget.online ? (0, 0) : MatchEngine.expectedDice(s);
        send(RollDice(a, b));
      },
      MatchPhase.actions => () => send(const EndTurn()),
      MatchPhase.invasion => () => send(const ResolveInvasion()),
      _ => null,
    },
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
        children: [...previous, ?current],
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
      child: switch (true) {
        _ when undo == null => const SizedBox.shrink(key: ValueKey('no-undo')),
        _ => Padding(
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
                backgroundColor: gameColor(context, const Color(0xff20343c)),
                foregroundColor: gameColor(context, const Color(0xffefd6a3)),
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
      },
    );
    final turnButton = _turnButton(compact: compact);
    if (compact) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [undoButton, turnButton],
      );
    }
    return Row(
      children: [
        Expanded(child: undoButton),
        Expanded(child: turnButton),
      ],
    );
  }

  Widget _turnButton({bool compact = false}) => switch (s.phase) {
    MatchPhase.finished ||
    MatchPhase.setupVillage ||
    MatchPhase.setupRoad => const SizedBox.shrink(),
    _ => Tooltip(
      message: switch (true) {
        _ when s.phase == MatchPhase.roll => 'Roll',
        _ => s.phase == MatchPhase.actions ? 'Done' : _instruction,
      },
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
                ? Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 13)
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
          icon: Icon(switch (s.phase) {
            MatchPhase.roll => Icons.casino_outlined,
            MatchPhase.invasion => Icons.shield_outlined,
            MatchPhase.actions => Icons.check_circle_outline,
            _ => Icons.place_outlined,
          }),
          label: Text(
            switch (s.phase) {
              MatchPhase.roll => 'Roll',
              MatchPhase.invasion => compact ? 'Resolve' : 'Resolve Invasion',
              MatchPhase.actions => 'Done',
              MatchPhase.setupVillage => compact ? 'Site' : 'Choose site',
              MatchPhase.setupRoad => compact ? 'Road' : 'Choose road',
              MatchPhase.bandit => compact ? 'Bandit' : 'Move Bandit',
              MatchPhase.finished => 'Done',
            },
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'NotoSans',
              color: gameColor(context, const Color(0xff172b33)),
            ),
          ),
        ),
      ),
    ),
  };
}
