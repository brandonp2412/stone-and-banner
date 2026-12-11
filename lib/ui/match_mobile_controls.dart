part of 'match_screen.dart';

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
      height: 42,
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
    // A finished board gets a dedicated footer rather than floating controls
    // over the terrain, standings, raid indicator or dice.
    if (_reviewingFinishedMatch) {
      return Column(
        children: [
          Expanded(child: _map(mobileFullscreen: true)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [_mobileActionsButton(), _resultsButton()],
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
                      _mobileActionsButton(),
                      if (widget.observing && _canFastForward)
                        _fastForwardButton()
                      else if (s.phase != MatchPhase.finished)
                        SizedBox(
                          width: math.min(130, bounds.maxWidth * .26),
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
      else ...[
        _waitingStatus(),
        ..._panelContents(s.phase, tab),
      ],
    ],
  );
}
