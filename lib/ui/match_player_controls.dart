part of 'match_screen.dart';

extension _MatchPlayerControls on _MatchViewState {
  Widget _finishOverlay() {
    final champion = MatchEngine.winner(s) ?? s.active;
    // Hot-seat games celebrate every human winner. In solo play, the winner
    // being an AI is defeat. Remote matches use the local viewing seat.
    final won = widget.viewingSeat != null
        ? champion == widget.viewingSeat
        : widget.computerSeats.isEmpty ||
              !widget.computerSeats.contains(champion);
    return MatchEndModal(
      key: ValueKey('match-finale-${s.seed}'),
      state: s,
      winner: champion,
      victory: won,
      onReview: () => _updateView(() => _endModalDismissed = true),
      onHome: widget.onHome,
      onPlayAgain: widget.onPlayAgain,
    );
  }

  bool get _canFastForward =>
      widget.onFastForward != null && s.phase != MatchPhase.finished;

  Widget _fastForwardButton() => FilledButton.icon(
    key: const ValueKey('fast-forward-bots'),
    onPressed: _skipBotDice || widget.fastForwardingBots
        ? null
        : () {
            _updateView(() {
              _skipBotDice = true;
              _rollingDice = null;
            });
            widget.onFastForward?.call();
          },
    style: FilledButton.styleFrom(
      minimumSize: const Size(0, 42),
      disabledForegroundColor: Theme.of(context).brightness == Brightness.light
          ? Theme.of(context).colorScheme.onSurfaceVariant
          : null,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 13),
    ),
    icon: _skipBotDice || widget.fastForwardingBots
        ? const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.fast_forward),
    label: Text(
      _skipBotDice || widget.fastForwardingBots
          ? 'Fast-forwarding…'
          : 'Fast-forward bots',
    ),
  );

  bool get _reviewingFinishedMatch =>
      s.phase == MatchPhase.finished && _endModalDismissed;

  Widget _resultsButton() => FilledButton.tonalIcon(
    key: const ValueKey('reopen-match-finale'),
    onPressed: () => _updateView(() => _endModalDismissed = false),
    icon: const Icon(Icons.workspace_premium_outlined, size: 18),
    label: const Text('Results'),
  );

  List<Widget> _matchOptions(BuildContext context) => [
    if (widget.onLeaveRoom != null)
      ListTile(
        key: const ValueKey('match-leave-room-menu'),
        leading: const Icon(Icons.exit_to_app_outlined),
        title: const Text('Leave room'),
        onTap: () {
          Navigator.of(context).pop();
          widget.onLeaveRoom?.call();
        },
      ),
    if (widget.onSettings != null)
      ListTile(
        leading: const Icon(Icons.settings),
        title: const Text("Settings"),
        onTap: () async {
          Navigator.of(context).pop();
          await widget.onSettings?.call();
          if (mounted) await _loadHints();
        },
      ),
    if (widget.onRules != null)
      ListTile(
        leading: const Icon(Icons.menu_book),
        title: const Text('Rules'),
        onTap: () {
          Navigator.of(context).pop();
          widget.onRules?.call();
        },
      ),
    if (widget.onHome != null)
      ListTile(
        leading: const Icon(Icons.home_outlined),
        title: const Text('Home'),
        onTap: () {
          Navigator.of(context).pop();
          widget.onHome?.call();
        },
      ),
  ];

  Widget _emoteButton() => PopupMenuButton<String>(
    tooltip: 'React',
    constraints: const BoxConstraints.tightFor(width: 48),
    menuPadding: const EdgeInsets.symmetric(vertical: 4),
    icon: const Text('🙂', style: TextStyle(fontSize: 22)),
    onSelected: (emoji) {
      if (widget.online && widget.onEmote != null) {
        widget.onEmote!(emoji);
      } else {
        _updateView(() {
          _emote = emoji;
          _emoteSerial++;
        });
      }
    },
    itemBuilder: (context) => [
      for (final emoji in ['👋', '😄', '😤', '😏', '👏', '🤝'])
        PopupMenuItem(
          value: emoji,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Center(child: GameEmoteIcon(emoji, size: 24)),
        ),
    ],
  );

  Widget _playerBar(double availableHeight) => LayoutBuilder(
    builder: (context, bounds) {
      final winner = MatchEngine.winner(s);
      final actingLabel = s.pendingDiscards.isNotEmpty
          ? 'Discard'
          : s.tactical != null
          ? 'Respond'
          : 'Turn';
      final size = MediaQuery.sizeOf(context);
      final portrait = size.height > size.width && bounds.maxWidth < 600;
      final height = portrait
          ? math.max(
              52.0,
              MediaQuery.textScalerOf(context).scale(12) * 1.2 +
                  MediaQuery.textScalerOf(context).scale(10) * 1.2 +
                  18,
            )
          : math.max(
              bounds.maxWidth < 900
                  ? bounds.maxWidth < 720
                        ? 44.0
                        : 52.0
                  : _compact
                  ? 48.0
                  : 52.0,
              MediaQuery.textScalerOf(context).scale(12) * 1.2 +
                  MediaQuery.textScalerOf(context).scale(10) * 1.2 +
                  18,
            );
      // Give large accessibility text full-width cards in the horizontal list.
      final singleColumn =
          portrait &&
          (bounds.maxWidth < 340 ||
              MediaQuery.textScalerOf(context).scale(12) > 15);
      final columns = (s.players.length / 2).ceil();
      const rowGap = 4.0;
      final twoRowHeight = 2 * height - 6 + rowGap;
      final mapHeight =
          availableHeight -
          _resourceTrayHeight(portrait: true, tight: true, horizontal: false) -
          (_reviewingFinishedMatch ? 56 : 0);
      final oneRowBoard = BoardGeometry(
        Size(bounds.maxWidth, mapHeight - height),
      );
      final twoRowBoard = BoardGeometry(
        Size(bounds.maxWidth, mapHeight - twoRowHeight),
      );
      final twoRows =
          portrait &&
          s.players.length > 2 &&
          !singleColumn &&
          twoRowBoard.isPortrait &&
          oneRowBoard.isPortrait &&
          twoRowBoard.radius >= oneRowBoard.radius;
      final width = twoRows
          ? (bounds.maxWidth - 8) / columns - 6
          : portrait
          ? singleColumn
                ? bounds.maxWidth - 20
                : (bounds.maxWidth - 26) / 2
          : math.max(
              124.0 * MediaQuery.textScalerOf(context).scale(12) / 12,
              (bounds.maxWidth - 50) / s.players.length - 6,
            );
      final tiles = <Widget>[
        for (final i in [
          viewerSeat,
          for (var seat = 0; seat < s.players.length; seat++)
            if (seat != viewerSeat) seat,
        ])
          SizedBox(
            height: height - 6,
            child: Semantics(
              label:
                  '${s.players[i].id}, ${MatchEngine.score(s, i)} of 15 Renown${i == winner
                      ? ', winner'
                      : i == s.actingSeat && winner == null
                      ? ', active player'
                      : ''}',
              child: Tooltip(
                message: i == viewerSeat
                    ? 'Settings'
                    : '${MatchEngine.score(s, i)} Renown',
                child: InkWell(
                  onTap: i == viewerSeat ? _openPlayerOptions : null,
                  child: Container(
                    key: ValueKey('player-tile-$i'),
                    width: width,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color:
                          (i == s.actingSeat && winner == null) || i == winner
                          ? gameColor(
                              context,
                              seatColors[i],
                            ).withValues(alpha: .13)
                          : gameColor(context, const Color(0xff1c2e35)),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color:
                            (i == s.actingSeat && winner == null) || i == winner
                            ? gameColor(context, seatColors[i])
                            : gameColor(context, const Color(0xff30434a)),
                      ),
                    ),
                    child: Stack(
                      children: [
                        Row(
                          children: [
                            SizedBox(
                              width: portrait ? 20 : 29,
                              height: 40,
                              child: Column(
                                children: [
                                  Expanded(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.topCenter,
                                      child: Icon(
                                        i == s.actingSeat && winner == null
                                            ? Icons.flag_rounded
                                            : Icons.shield_outlined,
                                        size: portrait ? 16 : 20,
                                        color: gameColor(
                                          context,
                                          seatColors[i],
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (!portrait &&
                                      MediaQuery.sizeOf(context).width < 900 &&
                                      !_hasTopActivitySpace)
                                    Expanded(
                                      child: MatchActivity(
                                        key: ValueKey('player-emote-$i'),
                                        state: s,
                                        viewerSeat: viewerSeat,
                                        targetSeat: i,
                                        emotesOnly: true,
                                        computerSeats: widget.computerSeats,
                                        emote: widget.networkEmote ?? _emote,
                                        emoteSerial:
                                            widget.online &&
                                                widget.onEmote != null
                                            ? widget.networkEmoteSerial
                                            : _emoteSerial,
                                        emoteSeat: widget.networkEmoteSeat,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            SizedBox(width: portrait ? 3 : 6),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    s.players[i].id,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 1.2,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (i == s.actingSeat &&
                                      winner == null &&
                                      (portrait || width < 180))
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        key: ValueKey('player-turn-timer-$i'),
                                        '${_secondsLeft ~/ 60}:${(_secondsLeft % 60).toString().padLeft(2, '0')}',
                                        style: TextStyle(
                                          fontSize: 10,
                                          height: 1.2,
                                          color: gameColor(
                                            context,
                                            seatColors[i],
                                          ),
                                        ),
                                      ),
                                    )
                                  else if (!portrait)
                                    Text(
                                      i == winner
                                          ? 'Winner'
                                          : i == s.actingSeat && winner == null
                                          ? '$actingLabel · ${_secondsLeft ~/ 60}:${(_secondsLeft % 60).toString().padLeft(2, '0')}${s.crownRoadHolder == i ? ' · Road +2' : ''}'
                                          : s.crownRoadHolder == i
                                          ? 'Crown road · +2 Renown'
                                          : 'Realm ${i + 1}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10,
                                        height: 1.2,
                                        color:
                                            i == s.actingSeat && winner == null
                                            ? gameColor(context, seatColors[i])
                                            : gameColor(
                                                context,
                                                const Color(0xffa6b6ba),
                                              ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            SizedBox(
                              width: portrait
                                  ? 22
                                  : MediaQuery.textScalerOf(context).scale(20) *
                                        1.4,
                              child: Text(
                                '${MatchEngine.score(s, i)}',
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  color: gameColor(context, seatColors[i]),
                                  fontSize: portrait ? 14 : 20,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (!portrait)
                              Text(
                                ' /15',
                                style: TextStyle(
                                  fontSize: 10,
                                  height: 1.2,
                                  color: gameColor(
                                    context,
                                    const Color(0xffa6b6ba),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (!portrait && !_hasTopActivitySpace)
                          Positioned.fill(
                            child: MatchActivity(
                              key: ValueKey('activity-seat-$i'),
                              state: s,
                              viewerSeat: viewerSeat,
                              targetSeat: i,
                              showEmotes: false,
                              fastForwardingBots: widget.fastForwardingBots,
                              computerSeats: widget.computerSeats,
                              emote: widget.networkEmote ?? _emote,
                              emoteSerial:
                                  widget.online && widget.onEmote != null
                                  ? widget.networkEmoteSerial
                                  : _emoteSerial,
                              emoteSeat: widget.networkEmoteSeat,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ];
      return Container(
        height: twoRows ? twoRowHeight : height,
        padding: EdgeInsets.fromLTRB(8, 3, portrait ? 0 : 42, 3),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: twoRows
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: tiles.take(columns).toList()),
                    const SizedBox(height: rowGap),
                    Row(children: tiles.skip(columns).toList()),
                  ],
                )
              : Row(children: tiles),
        ),
      );
    },
  );

  void _openPlayerOptions() {
    if (isCompactLandscape(context)) {
      showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          insetPadding: const EdgeInsets.all(6),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: 345,
            height: math.min(
              MediaQuery.sizeOf(dialogContext).height - 12,
              widget.onLeaveRoom == null ? 228 : 270,
            ),
            child: Column(
              children: [
                SizedBox(
                  height: 40,
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Return to board',
                        onPressed: () => Navigator.pop(dialogContext),
                        icon: const Icon(Icons.arrow_back),
                      ),
                      Text(
                        'Match options',
                        style: Theme.of(dialogContext).textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListTileTheme(
                    data: const ListTileThemeData(
                      dense: true,
                      minVerticalPadding: 0,
                      contentPadding: EdgeInsets.symmetric(horizontal: 8),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: ListView(children: _matchOptions(dialogContext)),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: _matchOptions(context),
          ),
        ),
      ),
    );
  }

  double get _instructionHeight => math.max(
    60,
    MediaQuery.textScalerOf(context).scale(15) * 1.2 +
        MediaQuery.textScalerOf(context).scale(11) * 1.2 +
        12,
  );

  Widget _desktopFooter(double railWidth) => Container(
    constraints: BoxConstraints(minHeight: _instructionHeight),
    decoration: BoxDecoration(
      color: gameColor(context, const Color(0xff14242b)),
      border: Border(
        top: BorderSide(color: gameColor(context, const Color(0xff34464a))),
      ),
    ),
    child: Row(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 5, 6, 5),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _instruction,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                          color: gameColor(context, const Color(0xffefd6a3)),
                        ),
                      ),
                      Text(
                        _hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.2,
                          color: gameColor(context, const Color(0xffabbfc2)),
                        ),
                      ),
                    ],
                  ),
                ),
                if (choice != _Move.inspect && phaseAllowsChoice)
                  IconButton(
                    tooltip: 'Cancel selection',
                    onPressed: () => _updateView(() {
                      choice = _Move.inspect;
                      selectedGuard = null;
                    }),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
          ),
        ),
        SizedBox(
          width: railWidth,
          child: _reviewingFinishedMatch
              ? Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: _resultsButton(),
                )
              : _canFastForward
              ? Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: _fastForwardButton(),
                )
              : Visibility(
                  visible:
                      s.tactical == null &&
                      !widget.observing &&
                      s.phase != MatchPhase.finished,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: _turnButton(),
                  ),
                ),
        ),
      ],
    ),
  );

  bool get phaseAllowsChoice => s.phase == MatchPhase.actions;

  double get _cardsTabPulse => _cardsTabController.isAnimating
      ? math.sin(_cardsTabController.value * math.pi * 3).abs()
      : 0;

  Widget _tabs() => LayoutBuilder(
    builder: (context, bounds) => TweenAnimationBuilder<double>(
      tween: Tween(end: _cardCount > 0 ? 1.0 : 0.0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 240),
      curve: Curves.easeInOutCubic,
      builder: (context, visibility, _) {
        final width = bounds.maxWidth / (3 + visibility);
        return AnimatedBuilder(
          animation: _cardsTabController,
          builder: (context, _) => Row(
            children: [
              for (final (index, icon, label) in [
                (0, Icons.construction_rounded, 'Build'),
                (1, Icons.swap_horiz_rounded, 'Trade'),
                (2, Icons.style_outlined, 'Cards'),
                (3, Icons.castle_outlined, 'Realm'),
              ])
                if (index != 2)
                  SizedBox(width: width, child: _matchTab(index, icon, label))
                else if (visibility > 0)
                  SizedBox(
                    width: width * visibility,
                    child: ClipRect(
                      child: OverflowBox(
                        fit: OverflowBoxFit.deferToChild,
                        alignment: Alignment.center,
                        minWidth: width,
                        maxWidth: width,
                        child: IgnorePointer(
                          ignoring: _cardCount == 0,
                          child: ExcludeSemantics(
                            excluding: _cardCount == 0,
                            child: Opacity(
                              opacity: visibility,
                              child: _matchTab(index, icon, label),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        );
      },
    ),
  );

  Widget _matchTab(int index, IconData icon, String label) => Tooltip(
    key: index == 3 ? _realmHintTarget : _tabHintTargets[index],
    message: label,
    child: InkWell(
      onTap: () => _selectTab(index),
      child: Container(
        constraints: BoxConstraints(
          minHeight:
              isCompactLandscape(context) &&
                  MediaQuery.sizeOf(context).width < 900
              ? 44
              : _compact
              ? 48
              : 54,
        ),
        decoration: BoxDecoration(
          color: index == 2
              ? Color.lerp(
                  _tab == index
                      ? gameColor(context, const Color(0xff2c4145))
                      : Colors.transparent,
                  gameColor(
                    context,
                    const Color(0xff786039),
                    light: const Color(0xffe4cda3),
                  ),
                  _cardsTabPulse * 0.7,
                )
              : _tab == index
              ? gameColor(context, const Color(0xff2c4145))
              : null,
          border: Border(
            bottom: BorderSide(
              width: 2,
              color: _tab == index
                  ? gameColor(context, const Color(0xffe5c183))
                  : Colors.transparent,
            ),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Transform.translate(
              offset: Offset(0, index == 2 ? -3 * _cardsTabPulse : 0),
              child: Transform.scale(
                key: index == 2 ? const ValueKey('cards-tab-pulse') : null,
                scale: index == 2 ? 1 + 0.2 * _cardsTabPulse : 1,
                child: Badge(
                  isLabelVisible: index == 2 && _cardCount > 0,
                  backgroundColor: gameColor(context, const Color(0xffe5c183)),
                  textColor: const Color(0xff28271e),
                  offset: const Offset(8, -3),
                  label: Text(
                    '$_cardCount',
                    key: const ValueKey('cards-count-badge'),
                  ),
                  child: Icon(
                    icon,
                    size: 20,
                    color:
                        _tab == index ||
                            (index == 2 && _cardsTabController.isAnimating)
                        ? gameColor(context, const Color(0xffefd6a3))
                        : gameColor(context, const Color(0xffa6b6ba)),
                  ),
                ),
              ),
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                color: _tab == index
                    ? gameColor(context, const Color(0xffefd6a3))
                    : gameColor(context, const Color(0xffa6b6ba)),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
