part of 'match_screen.dart';

/// One price on a Build button, labelled when the button has several.
typedef _ActionCost = ({String? label, Map<Resource, int> cost});

extension _MatchActionPanel on _MatchViewState {
  /// [lines] holds the costs on each line of the button and [widest] the most
  /// it can ever hold, so a changing cost never moves the actions below.
  /// [note] sits beside the name. [unavailable] replaces it when the goods are
  /// there but the board offers nothing to spend them on.
  Widget _buildAction(
    _Move action,
    IconData icon,
    String name,
    List<List<_ActionCost>> lines,
    bool available, {
    List<List<_ActionCost>>? widest,
    String? detail,
    String? note,
    required String unavailable,
  }) {
    final playable = phaseAllowsChoice && _turnBlockReason == null;
    final enabled = (available || choice == action) && playable;
    final stores = s.players[viewerSeat].stores;
    final costs = [for (final line in lines) ...line];
    final funded =
        costs.isEmpty ||
        costs.any((c) => MatchEngine.affordable(s, c.cost, viewerSeat));
    final guardless =
        const {
          _Move.activate,
          _Move.promote,
          _Move.guardMove,
        }.contains(action) &&
        !s.guards.values.any((guard) => guard.owner == viewerSeat);
    final shownNote = playable && !enabled && (funded || guardless)
        ? unavailable
        : note;
    final summary = [
      for (final cost in costs)
        '${cost.label == null ? '' : '${cost.label}: '}${_costLabel(cost.cost)}',
      ?detail,
      ?shownNote,
    ].join(' · ');
    final inputs = (
      name,
      summary,
      [
        for (final cost in costs)
          for (final good in cost.cost.keys) stores[good] ?? 0,
      ].join(','),
      enabled,
      playable,
      choice == action,
      Theme.of(context).brightness,
    );
    if (_actionButtons[action] case (final previous, final button)
        when previous == inputs) {
      return button;
    }
    final muted = gameColor(context, const Color(0xffabbfc2));
    Widget costLines(
      List<List<_ActionCost>> lines,
      Map<Resource, int> stores, {
      bool names = false,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, line) in lines.indexed)
          Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 4),
            child: Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                for (final cost in line)
                  CostChips(
                    cost.cost,
                    stores: stores,
                    label: cost.label,
                    names: names && cost.label == null,
                  ),
              ],
            ),
          ),
      ],
    );
    final button = Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Tooltip(
        message: '$name · $summary',
        child: Semantics(
          identifier: 'build-${action.name}',
          child: OutlinedButton(
            key: ValueKey('build-${action.name}'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              // Desktop's compact density would strip this padding.
              visualDensity: VisualDensity.standard,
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
              // Dim only when nothing here can be used, such as off turn.
              // A missing good or board target says so itself.
              opacity: playable ? 1 : .7,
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
                        // The name comes first. A note only takes what is left,
                        // so it cannot wrap the name and change the height.
                        LayoutBuilder(
                          builder: (context, constraints) => Row(
                            children: [
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: math.max(
                                    0,
                                    constraints.maxWidth - 24,
                                  ),
                                ),
                                child: Text(
                                  name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: Text(
                                    shownNote ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.right,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: muted,
                                    ),
                                  ),
                                ),
                              ),
                              if (choice == action)
                                const Padding(
                                  padding: EdgeInsets.only(left: 6),
                                  child: Icon(
                                    Icons.check_circle_outline,
                                    size: 18,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 3),
                        Stack(
                          children: [
                            if (widest ?? lines case final reserved
                                when reserved.isNotEmpty)
                              Visibility(
                                visible: false,
                                maintainSize: true,
                                maintainAnimation: true,
                                maintainState: true,
                                child: costLines(reserved, const {}),
                              ),
                            if (detail != null)
                              Text(
                                detail,
                                style: TextStyle(fontSize: 12, color: muted),
                              )
                            else
                              costLines(lines, stores, names: true),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    _actionButtons[action] = (inputs, button);
    return button;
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
      children: _panelContents(phase, tab),
    ),
  );

  Widget _buildGrid() {
    final roadsBuilt = s.roads.values
        .where((seat) => seat == viewerSeat)
        .length;
    final roadsLeft = MatchEngine.roadLimit - roadsBuilt;
    final guards = s.guards.values
        .where((guard) => guard.owner == viewerSeat)
        .length;
    final activation = MatchEngine.activationCost(s);
    String guardNote(String other) => guards == 0 ? 'No Guards yet' : other;
    final rebuilding = s.sites.entries.any(
      (entry) =>
          entry.value.owner == viewerSeat &&
          entry.value.structure == Structure.village &&
          s.reaverScars.contains(entry.key),
    );
    final rebuildNote = rebuilding
        ? 'Rebuild: ${_costLabel(MatchEngine.rebuildCost)}'
        : null;
    List<List<_ActionCost>> single(Map<Resource, int> cost) => [
      [(label: null, cost: cost)],
    ];
    final buttons = <Widget>[
      _buildAction(
        _Move.road,
        Icons.route,
        'Road',
        single(MatchEngine.effectiveRoadCost(s, seat: viewerSeat)),
        _boardTargets.roads.isNotEmpty,
        widest: single(MatchEngine.roadCost),
        note: roadsLeft > 0 ? '$roadsLeft left' : 'None left',
        unavailable: roadsLeft > 0 ? 'No open spot' : 'None left',
      ),
      _buildAction(
        _Move.village,
        Icons.holiday_village,
        'Village',
        single(MatchEngine.villageCost),
        _boardTargets.villages.isNotEmpty,
        unavailable: 'No open spot',
      ),
      _buildAction(
        _Move.upgrade,
        Icons.location_city,
        'Upgrade',
        [
          [(label: 'Town', cost: MatchEngine.townCost)],
          [(label: 'Capital', cost: MatchEngine.capitalCost)],
        ],
        _boardTargets.upgrades.isNotEmpty,
        // Rebuilding is rare, so its price uses the spare room by the name.
        note: rebuildNote,
        unavailable: rebuildNote ?? 'Nothing to upgrade',
      ),
      _buildAction(
        _Move.fortify,
        Icons.shield_outlined,
        'Fortify',
        single(MatchEngine.fortCost),
        s.sites.keys.any((v) => MatchEngine.legalFort(s, v)),
        unavailable: 'No Town to fortify',
      ),
      _buildAction(
        _Move.recruit,
        Icons.person_add_alt,
        'Recruit Guard',
        single(
          s.players[viewerSeat].level(StrategyDeck.governance) >= 4
              ? {Resource.wool: 1}
              : MatchEngine.recruitCost,
        ),
        _boardTargets.recruits.isNotEmpty,
        widest: single(MatchEngine.recruitCost),
        unavailable: guards >= 3 ? 'All 3 recruited' : 'No open spot',
      ),
      _buildAction(
        _Move.activate,
        Icons.bolt,
        'Activate Guard',
        activation.isEmpty ? const [] : single(activation),
        s.guards.keys.any((v) => MatchEngine.legalActivate(s, v)),
        widest: single(MatchEngine.activateCost),
        detail: activation.isEmpty ? 'Free' : null,
        unavailable: guardNote('None to activate'),
      ),
      _buildAction(
        _Move.promote,
        Icons.upgrade,
        'Upgrade Guard',
        [
          [
            (
              label: 'Warden',
              cost: MatchEngine.promotionCost(GuardRank.sentinel),
            ),
          ],
          [
            (
              label: 'Champion',
              cost: MatchEngine.promotionCost(GuardRank.warden),
            ),
          ],
        ],
        s.guards.keys.any((v) => MatchEngine.legalPromote(s, v)),
        unavailable: guardNote('None to upgrade'),
      ),
      _buildAction(
        _Move.guardMove,
        Icons.open_with,
        'Move Guard',
        const [],
        s.guards.keys.any(
          (v) =>
              s.guards[v]!.owner == s.active &&
              MatchEngine.legalGuardDestinations(s, v).isNotEmpty,
        ),
        detail: 'Free · once per turn',
        unavailable: guardNote('None can move'),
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
                ],
              ),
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
          optionsFor: _canPlayCards ? _cardOptions : null,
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
    if (s.active != viewerSeat) return 'Your turn';
    if (s.phase != MatchPhase.actions) return 'Action phase';
    if (!s.sites.values.any(
      (site) => site.owner == viewerSeat && site.structure != Structure.village,
    )) {
      return 'Needs a Town';
    }
    final level = s.players[viewerSeat].level(track);
    final stores = s.players[viewerSeat].stores;
    final missing = [
      for (final MapEntry(key: good, value: need)
          in MatchEngine.developmentCost(s, track, level + 1).entries)
        if ((stores[good] ?? 0) < need)
          (need - (stores[good] ?? 0), good.displayName),
    ];
    if (missing.isNotEmpty) {
      final (count, good) = missing.first;
      return [
        'Needs $count more $good',
        for (final (count, good) in missing.skip(1)) '$count $good',
      ].join(', ');
    }
    return 'Needs a Town by ${terrainLabel(track.sourceLand)}';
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
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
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
              if (rolls.isNotEmpty)
                Tooltip(
                  message: '$terrain hexes',
                  child: Row(
                    key: ValueKey('develop-rolls-${track.name}'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Pays on',
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.casino_outlined, size: 15, color: muted),
                      const SizedBox(width: 3),
                      Text(
                        rolls.join(' '),
                        semanticsLabel: '$terrain rolls ${rolls.join(', ')}',
                        style: TextStyle(
                          fontSize: 12,
                          color: ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            _developmentEffect(s, track, previewTier),
            style: TextStyle(fontSize: 12, height: 1.3, color: ink),
          ),
          if (!complete) ...[
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                CostChips(
                  MatchEngine.developmentCost(s, track, level + 1),
                  key: ValueKey('develop-cost-${track.name}'),
                  stores: s.players[viewerSeat].stores,
                ),
                if (!canDevelop && !widget.observing)
                  Row(
                    key: ValueKey('develop-reason-${track.name}'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.lock_outline,
                        size: 14,
                        color: shortageColor(context),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          _developBlockReason(track),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: shortageColor(context),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
          if (!complete && previewing) ...[
            const SizedBox(height: 4),
            Text(
              'Next upgrade: ${track.tiers[level]}',
              style: TextStyle(fontSize: 12, color: muted),
            ),
          ],
          // A blocked track gives its reason above, not a dead button.
          if (canDevelop) ...[
            const SizedBox(height: 8),
            Semantics(
              identifier: 'develop-${track.name}',
              child: FilledButton(
                key: ValueKey('develop-${track.name}'),
                style: FilledButton.styleFrom(
                  foregroundColor: surface,
                  backgroundColor: accent,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size.fromHeight(44),
                  visualDensity: VisualDensity.standard,
                  shape: _controlShape,
                ),
                onPressed: _turnBlockReason == null
                    ? () {
                        _updateView(
                          () => _realmPreviewTiers.remove(previewKey),
                        );
                        send(DevelopTown(track));
                      }
                    : null,
                child: Text(
                  'Develop ${track.tiers[level]}',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ],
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
    // Offline passes onUndo only when a checkpoint exists; online rooms
    // publish availability through their own canUndo, so the callback
    // alone gates the button.
    final undo =
        s.phase == MatchPhase.actions &&
            s.tactical == null &&
            !widget.observing &&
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
                minimumSize: Size(0, compact ? 44 : 48),
                visualDensity: compact ? VisualDensity.standard : null,
                tapTargetSize: compact
                    ? MaterialTapTargetSize.shrinkWrap
                    : null,
                shape: compact ? _controlShape : null,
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
            minimumSize: Size(0, compact ? 44 : 48),
            visualDensity: compact ? VisualDensity.standard : null,
            tapTargetSize: compact ? MaterialTapTargetSize.shrinkWrap : null,
            shape: compact ? _controlShape : null,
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
            style: const TextStyle(fontFamily: 'NotoSans'),
          ),
        ),
      ),
    ),
  };
}
