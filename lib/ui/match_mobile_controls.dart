part of 'match_screen.dart';

/// Match controls share one corner radius, as DESIGN.md sets out.
const _controlShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(10)),
);

extension _MatchMobileControls on _MatchViewState {
  Widget _mobileActionsButton() {
    final count = _cardCount;
    final badgeColor = gameColor(context, const Color(0xffe5c183));
    final badgeIsDark =
        ThemeData.estimateBrightnessForColor(badgeColor) == Brightness.dark;
    final badgeTextColor = badgeIsDark ? Colors.white : const Color(0xff28271e);
    return SizedBox(
      key: _actionsHintTarget,
      width: 128,
      height: 44,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Semantics(
              identifier: 'mobile-open-actions',
              child: OutlinedButton.icon(
                key: const ValueKey('mobile-open-actions'),
                style: OutlinedButton.styleFrom(
                  minimumSize: Size.zero,
                  shape: _controlShape,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  textStyle: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(fontSize: 13),
                  backgroundColor: gameColor(context, const Color(0xf0182a31)),
                  foregroundColor: gameColor(context, const Color(0xffe5c183)),
                ),
                onPressed: _openMobileActions,
                icon: const Icon(Icons.layers_outlined),
                label: const Text('Actions'),
              ),
            ),
          ),
          Positioned(
            top: -6,
            right: -4,
            child: IgnorePointer(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutBack,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, animation) => AnimatedBuilder(
                  animation: animation,
                  builder: (context, _) => Opacity(
                    opacity: animation.value.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: animation.value.clamp(0.0, 1.3),
                      child: child,
                    ),
                  ),
                ),
                child: count > 0
                    ? Badge(
                        key: const ValueKey('actions-cards-badge'),
                        backgroundColor: badgeColor,
                        textColor: badgeTextColor,
                        label: Text('$count'),
                      )
                    : const SizedBox.shrink(
                        key: ValueKey('actions-cards-badge-hidden'),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mobileLayout() {
    if (_resourceComposerOpen) return _map(mobileFullscreen: true);
    if (_mobilePage != null) {
      final tactical = s.tactical != null && !widget.observing;
      final showBackArrow = !tactical || !isCompactLandscape(context);
      return Column(
        children: [
          if (showBackArrow)
            Material(
              color: gameColor(context, const Color(0xff182a31)),
              child: Row(
                children: [
                  Semantics(
                    identifier: 'match-back-to-map',
                    child: IconButton(
                      key: ValueKey('match-back-to-map'),
                      tooltip: 'Back to map',
                      onPressed: _backMobile,
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                  ),
                  if (!tactical) Expanded(child: _tabs()),
                ],
              ),
            ),
          if (!showBackArrow) _backToBoardAction(),
          Expanded(
            child: tactical
                ? _mobileActionHub(_tab)
                : _actionTabView(
                    (tab) => KeyedSubtree(
                      key: PageStorageKey('mobile-panel-$tab'),
                      child: _mobileActionHub(tab),
                    ),
                  ),
          ),
          if (_reviewingFinishedMatch)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Align(
                alignment: Alignment.centerRight,
                child: _resultsButton(),
              ),
            ),
        ],
      );
    }
    // A finished board keeps the full play area. Its controls sit in the
    // same bottom corners as during play, so the board does not shrink and
    // leave an empty band above the resource tray.
    if (_reviewingFinishedMatch) {
      return Stack(
        children: [
          Positioned.fill(child: _map(mobileFullscreen: true)),
          Positioned(
            left: 10,
            right: 10,
            bottom: 8,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [_mobileActionsButton(), _resultsButton()],
            ),
          ),
        ],
      );
    }
    if (_retreatVertices.isNotEmpty) {
      // A pushed Guard's retreat is picked on the map, so keep it in view.
      return Column(
        children: [
          Expanded(child: _map(mobileFullscreen: true)),
          SizedBox(
            height: 220,
            child: TacticalPanel(
              state: s,
              onEvent: send,
              online: widget.online,
            ),
          ),
        ],
      );
    }
    if (s.tactical != null && !widget.observing) {
      return Column(
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: _mobileActionsButton(),
          ),
          Expanded(
            child: TacticalPanel(
              state: s,
              onEvent: send,
              online: widget.online,
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, bounds) => Stack(
              children: [
                Positioned.fill(child: _map(mobileFullscreen: true)),
                if (widget.observing && widget.online)
                  if (_waitingFeedback case final String feedback
                      when feedback.isNotEmpty)
                    Positioned(
                      right: 12,
                      bottom: 60,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: gameColor(context, const Color(0xe014242b)),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            feedback,
                            style: TextStyle(
                              fontSize: 12,
                              color: gameColor(
                                context,
                                const Color(0xffdce8e9),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                Positioned(
                  left: 10,
                  right: 10,
                  bottom: 8,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: widget.observing && _canFastForward
                        ? CrossAxisAlignment.center
                        : CrossAxisAlignment.end,
                    children: [
                      if (_choosingCardTarget && !widget.observing)
                        Flexible(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 300),
                            child: _cardTargetBar(),
                          ),
                        )
                      else
                        _mobileActionsButton(),
                      if (_choosingCardTarget && !widget.observing)
                        const SizedBox.shrink()
                      else if (widget.observing && _canFastForward)
                        _fastForwardButton()
                      else if (s.phase != MatchPhase.finished)
                        SizedBox(
                          width: math.min(128, bounds.maxWidth * .34),
                          child: _turnButtons(compact: true),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        // End-turn is intentionally on the map only. A large persistent
        // button here obscures the build/trade/card actions on small phones.
      ],
    );
  }

  /// What to tap on the map for the card being played.
  String get _cardTargetHint => switch (_mapCard?.power) {
    CardPower.freeRoad => 'Tap a glowing road',
    CardPower.freeFort => 'Tap a glowing town',
    CardPower.activate ||
    CardPower.promote ||
    CardPower.exhaust => 'Tap a glowing guard',
    CardPower.turncoat => 'Tap a rival guard',
    CardPower.swapNumbers =>
      _swapFirstTile == null
          ? 'Tap a number to move'
          : 'Tap the hex to swap with',
    CardPower.sabotageRoad => 'Tap a rival road',
    CardPower.razeVillage || CardPower.annex => 'Tap a rival village',
    CardPower.siege => 'Tap a rival town',
    CardPower.seizeGood => 'Tap a rival to take from',
    CardPower.moveBandit || CardPower.massExhaust => 'Tap a glowing hex',
    _ => 'Tap a glowing spot',
  };

  /// Stands in for the map controls while a card waits for its target.
  ///
  /// It sizes to its content and only its two buttons take taps, so a
  /// glowing spot just beside or behind it can still be picked.
  Widget _cardTargetBar() {
    final card = _mapCard!;
    final gold = gameColor(context, const Color(0xffe5c183));
    const compact = VisualDensity(horizontal: -2, vertical: -2);
    return Stack(
      key: const ValueKey('card-target-bar'),
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: gameColor(context, const Color(0xe6182a31)),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: gold.withValues(alpha: .55)),
                boxShadow: const [
                  BoxShadow(color: Color(0x55000000), blurRadius: 8),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 2, 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: IgnorePointer(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 21,
                        height: 28,
                        child: StrategyCardArt(card: card),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              card.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              _cardTargetHint,
                              key: const ValueKey('card-target-hint'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: gold),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Semantics(
                identifier: 'card-target-discard',
                child: IconButton(
                  key: const ValueKey('card-target-discard'),
                  tooltip: 'Discard card',
                  visualDensity: compact,
                  onPressed: _discardMapCard,
                  icon: const Icon(Icons.delete_outline, size: 20),
                ),
              ),
              Semantics(
                identifier: 'cancel-card-map-target',
                child: IconButton(
                  key: const ValueKey('cancel-card-map-target'),
                  tooltip: 'Cancel card',
                  visualDensity: compact,
                  onPressed: _cancelActionSelection,
                  icon: const Icon(Icons.close, size: 20),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _mobileActionHub(int tab) => ListView(
    controller: _panelScroll[tab],
    key: const ValueKey('mobile-action-hub'),
    padding: switch (true) {
      _ when MediaQuery.orientationOf(context) == Orientation.landscape =>
        const EdgeInsets.fromLTRB(10, 0, 10, 8),
      _ when MediaQuery.sizeOf(context).height <= 740 =>
        const EdgeInsets.fromLTRB(16, 0, 16, 16),
      _ => const EdgeInsets.fromLTRB(16, 4, 16, 16),
    },
    children: [
      if (s.tactical != null && !widget.observing)
        SizedBox(
          height: 450,
          child: TacticalPanel(state: s, onEvent: send, online: widget.online),
        )
      else
        ..._panelContents(s.phase, tab),
    ],
  );
}
