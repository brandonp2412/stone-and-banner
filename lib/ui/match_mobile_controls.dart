part of 'match_screen.dart';

extension _MatchMobileControls on _MatchViewState {
  Widget _mobileActionsButton() => SizedBox(
    key: _actionsHintTarget,
    width: 128,
    height: 42,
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
  );

  Widget _mobileLayout() {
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
          // Keep inventory visible while trading, without burying it below
          // offer history in the scrolling panel.
          if (_tab == 1 && s.tactical == null && !_tradeComposerOpen)
            _resourceTray(),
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
    if (widget.observing) {
      return Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(child: _map(mobileFullscreen: true)),
                if (widget.online && (_waitingFeedback?.isNotEmpty ?? false))
                  Positioned(
                    right: 12,
                    bottom: 16,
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
                          _waitingFeedback!,
                          style: TextStyle(
                            fontSize: 12,
                            color: gameColor(context, const Color(0xffdce8e9)),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  bottom: 8,
                  left: 12,
                  right: 12,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _mobileActionsButton(),
                      if (_canFastForward) _fastForwardButton(),
                    ],
                  ),
                ),
              ],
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
                Positioned(
                  left: 10,
                  right: 10,
                  bottom: 8,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _mobileActionsButton(),
                      if (s.phase != MatchPhase.finished)
                        SizedBox(
                          width: math.min(130, bounds.maxWidth * .26),
                          child: _turnButton(compact: true),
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
    padding:
        MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height
        ? const EdgeInsets.fromLTRB(10, 6, 10, 8)
        : const EdgeInsets.fromLTRB(16, 12, 16, 16),
    children: [
      // The countdown must remain visible while browsing action tabs, not
      // only on the player card when the board is showing.
      Visibility(
        visible: s.phase != MatchPhase.finished && !widget.observing,
        maintainSize: true,
        maintainAnimation: true,
        maintainState: true,
        child: Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Text(
              'Turn · ${_secondsLeft ~/ 60}:${(_secondsLeft % 60).toString().padLeft(2, '0')}',
              style: TextStyle(
                fontSize: 11,
                color: gameColor(context, const Color(0xffa8bfc0)),
              ),
            ),
          ),
        ),
      ),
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
