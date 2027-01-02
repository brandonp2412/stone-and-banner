part of 'match_screen.dart';

const _emoteControlWidth = 48.0;
const _desktopRaidMargin = 3.0;

extension _MatchPlayerControls on _MatchViewState {
  bool get _showingFinale =>
      !widget.archivedReplay &&
      s.phase == MatchPhase.finished &&
      !_endModalDismissed;

  String? get _currentEmote => widget.networkEmote ?? _emote;

  int get _currentEmoteSerial => widget.online && widget.onEmote != null
      ? widget.networkEmoteSerial
      : _emoteSerial;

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
      viewerSeat:
          widget.viewingSeat ??
          switch ([
            for (var seat = 0; seat < s.players.length; seat++)
              if (!widget.computerSeats.contains(seat)) seat,
          ]) {
            [final only] when widget.computerSeats.isNotEmpty => only,
            _ => null,
          },
      onReview: () => _updateView(() => _endModalDismissed = true),
      onHome: widget.onHome,
      onPlayAgain: widget.onPlayAgain,
    );
  }

  bool get _canFastForward =>
      widget.onFastForward != null &&
      !widget.multiplayerPaused &&
      s.phase != MatchPhase.finished &&
      widget.computerSeats.contains(s.actingSeat);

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
            _scheduleIncomingTrade();
          },
    style: FilledButton.styleFrom(
      minimumSize: const Size(0, 42),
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
    if (widget.onAutoSkipBotsChanged != null && widget.computerSeats.isNotEmpty)
      SwitchListTile(
        key: const ValueKey('auto-skip-bots'),
        secondary: const Icon(Icons.fast_forward),
        title: const Text('Auto-skip bot moves'),
        value: widget.autoSkipBots,
        onChanged: (value) {
          Navigator.of(context).pop();
          widget.onAutoSkipBotsChanged?.call(value);
        },
      ),
    if (widget.onLeaveRoom != null)
      Semantics(
        identifier: 'match-leave-room-menu',
        child: ListTile(
          key: const ValueKey('match-leave-room-menu'),
          leading: const Icon(Icons.exit_to_app_outlined),
          title: const Text('Leave room'),
          onTap: () {
            Navigator.of(context).pop();
            widget.onLeaveRoom?.call();
          },
        ),
      ),
    if (widget.onSettings != null)
      ListTile(
        key: ValueKey('match-menu-settings'),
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
        key: ValueKey('match-menu-rules'),
        leading: const Icon(Icons.menu_book),
        title: const Text('Rules'),
        onTap: () {
          Navigator.of(context).pop();
          widget.onRules?.call();
        },
      ),
    if (widget.onHome != null)
      ListTile(
        key: ValueKey('match-menu-home'),
        leading: const Icon(Icons.home_outlined),
        title: const Text('Home'),
        onTap: () {
          Navigator.of(context).pop();
          widget.onHome?.call();
        },
      ),
  ];

  void _sendEmote(String emoji) {
    if (widget.online && widget.onEmote != null) {
      widget.onEmote!(emoji);
    } else {
      _updateView(() {
        _emote = emoji;
        _emoteSerial++;
      });
    }
  }

  Widget _emoteControl(String emoji, VoidCallback activate) => Semantics(
    identifier: 'emote-$emoji',
    label: switch (emoji) {
      '👉⌚' => 'Hurry up',
      '😂' => 'Laughing with tears',
      _ => emoji,
    },
    child: IconButton(
      key: ValueKey('emote-$emoji'),
      onPressed: activate,
      icon: GameEmoteIcon(emoji, size: 24),
    ),
  );

  Widget _emoteAnchorTarget() => CompositedTransformTarget(
    link: _emoteAnchor,
    child: const SizedBox.square(dimension: _emoteControlWidth),
  );

  Widget _emoteButton() => Semantics(
    identifier: 'match-react',
    label: 'React',
    child: PopupMenuButton<String>(
      key: const ValueKey('match-react'),
      tooltip: '',
      constraints: const BoxConstraints.tightFor(width: 112),
      menuPadding: const EdgeInsets.symmetric(vertical: 4),
      icon: const GameEmoteIcon('😄', size: 22),
      onSelected: _sendEmote,
      itemBuilder: (_) {
        final emojis = gameEmotes.toList();
        return [
          for (var i = 0; i < emojis.length; i += 2)
            PopupMenuItem<String>(
              enabled: false,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  for (final emoji in emojis.skip(i).take(2))
                    Expanded(
                      child: Builder(
                        builder: (menuContext) => _emoteControl(emoji, () {
                          if (ModalRoute.of(menuContext)?.isCurrent == true) {
                            Navigator.of(menuContext).pop(emoji);
                          }
                        }),
                      ),
                    ),
                ],
              ),
            ),
        ];
      },
    ),
  );

  List<double> _desktopPlayerWidths(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final style = DefaultTextStyle.of(context).style;
    final direction = Directionality.of(context);
    double textWidth(String text, double fontSize, {bool bold = false}) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: style.copyWith(
            fontSize: fontSize,
            fontWeight: bold ? FontWeight.w700 : FontWeight.normal,
          ),
        ),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final measured = painter.width;
      painter.dispose();
      return measured;
    }

    late final turnSubtitle = textWidth('Respond · 8:88', 10);
    final scoreWidth = textWidth(' /${s.balance.renownTarget}', 10);
    final iconWidth = scaler.scale(20) * 1.4;
    final scaledLabelSize = scaler.scale(12);
    final minWidth = 124.0 * scaledLabelSize / 12;
    final maxWidth = 260.0 * scaledLabelSize / 12;
    double desktopWidth(int seat) {
      final name = textWidth(s.players[seat].id, 12, bold: true);
      // Reserve the widest normal turn label so the cards do not jump
      // as the timer ticks or control passes between players.
      final subtitle = s.crownRoadHolder == seat
          ? math.max(
              textWidth('Respond · 8:88 · Road +2', 10),
              textWidth('Crown road · +2 Renown', 10),
            )
          : turnSubtitle;
      final content =
          math.max(name, subtitle) + 29 + 6 + 10 + 2 + iconWidth + scoreWidth;
      return content.ceilToDouble().clamp(minWidth, maxWidth);
    }

    return List.generate(s.players.length, desktopWidth);
  }

  Widget _playerBar(
    double availableHeight, {
    required List<double>? desktopWidths,
    required bool raidInPlayerBar,
  }) => LayoutBuilder(
    builder: (context, bounds) {
      final winner = MatchEngine.winner(s);
      final actingLabel = switch (true) {
        _
            when (s.blocksTurnForDiscard ||
                s.pendingDiscards.containsKey(viewerSeat)) =>
          'Discard',
        _ => s.tactical != null ? 'Respond' : 'Turn',
      };
      final size = MediaQuery.sizeOf(context);
      final portrait = size.height > size.width && bounds.maxWidth < 600;
      final height = switch (true) {
        _ when portrait => math.max(
          52.0,
          MediaQuery.textScalerOf(context).scale(12) * 1.2 +
              MediaQuery.textScalerOf(context).scale(10) * 1.2 +
              18,
        ),
        _ => math.max(
          switch (true) {
            _ when bounds.maxWidth < 900 => bounds.maxWidth < 720 ? 44.0 : 52.0,
            _ => _compact ? 48.0 : 52.0,
          },
          MediaQuery.textScalerOf(context).scale(12) * 1.2 +
              MediaQuery.textScalerOf(context).scale(10) * 1.2 +
              18,
        ),
      };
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
      // Three tiles fit side by side. Two rows would strand the third.
      final threeAcross = portrait && s.players.length == 3 && !singleColumn;
      final twoRows =
          portrait &&
          !threeAcross &&
          s.players.length > 2 &&
          !singleColumn &&
          twoRowBoard.isPortrait &&
          oneRowBoard.isPortrait &&
          twoRowBoard.radius >= oneRowBoard.radius;
      final barPadding = EdgeInsets.fromLTRB(
        8,
        3,
        portrait ? 0 : _emoteControlWidth,
        3,
      );
      const tileMargin = 6.0;
      final landscapeWidth =
          (bounds.maxWidth - barPadding.horizontal) / s.players.length -
          tileMargin;
      final width = switch (true) {
        _ when threeAcross => (bounds.maxWidth - 8) / 3 - 6,
        _ when twoRows => (bounds.maxWidth - 8) / columns - 6,
        _ => switch (true) {
          _ when portrait =>
            singleColumn ? bounds.maxWidth - 20 : (bounds.maxWidth - 26) / 2,
          _ => math.max(
            124.0 * MediaQuery.textScalerOf(context).scale(12) / 12,
            landscapeWidth,
          ),
        },
      };
      // Seats act in turnOrder; the viewer's tile stays pinned at the front
      // so their settings and trade controls never scroll out of reach.
      final orderedSeats = s.turnOrder.length == s.players.length
          ? s.turnOrder
          : [for (var seat = 0; seat < s.players.length; seat++) seat];
      final actingIndex = orderedSeats.indexOf(s.actingSeat);
      final nextSeat = winner == null && actingIndex >= 0
          ? orderedSeats[(actingIndex + 1) % orderedSeats.length]
          : null;
      final tiles = <Widget>[
        for (final i in [
          viewerSeat,
          for (final seat in orderedSeats)
            if (seat != viewerSeat) seat,
        ])
          SizedBox(
            height: height - 6,
            child: Semantics(
              key: i == viewerSeat ? const ValueKey('own-player-tile') : null,
              identifier: i == viewerSeat
                  ? 'own-player-tile'
                  : 'player-tile-$i',
              label:
                  '${s.players[i].id}, ${MatchEngine.score(s, i)} of ${s.balance.renownTarget} Renown${switch (true) {
                    _ when i == winner => ', winner',
                    _ => i == s.actingSeat && winner == null ? ', active player' : '',
                  }}${i == nextSeat ? ', next player' : ''}',
              child: Tooltip(
                message: switch (true) {
                  _ when i == viewerSeat => 'Settings',
                  _ =>
                    _canOpenTrade
                        ? 'Trade with ${s.players[i].id}'
                        : '${MatchEngine.score(s, i)} Renown',
                },
                child: InkWell(
                  key: ValueKey('player-tile-$i'),
                  onTap: switch (true) {
                    _ when i == viewerSeat => _openPlayerOptions,
                    _
                        when _canOpenTrade &&
                            !s.offers.any(
                              (offer) => offer.proposer == viewerSeat,
                            ) =>
                      () => _openTrade(_TradeKind.player, initialTarget: i),
                    _ => null,
                  },
                  child: Container(
                    width: desktopWidths?[i] ?? width,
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
                              width: portrait ? 24 : 32,
                              height: 40,
                              child: Column(
                                children: [
                                  Expanded(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.center,
                                      child: _SeatBadge(
                                        icon:
                                            i == s.actingSeat && winner == null
                                            ? Icons.flag_rounded
                                            : Icons.shield_rounded,
                                        color: seatColors[i],
                                        size: portrait ? 22 : 26,
                                      ),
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
                                      (portrait ||
                                          (size.width < 900 &&
                                              (widget.online || width < 180))))
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: _clockLabel(
                                        (clock) => clock,
                                        key: ValueKey('player-turn-timer-$i'),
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
                                    _clockLabel(
                                      (clock) => switch (true) {
                                        _ when i == winner => 'Winner',
                                        _ => switch (true) {
                                          _
                                              when i == s.actingSeat &&
                                                  winner == null =>
                                            '$actingLabel · $clock${s.crownRoadHolder == i ? ' · Road +2' : ''}',
                                          _ => switch (true) {
                                            _ when i == nextSeat => 'Next',
                                            _ =>
                                              s.crownRoadHolder == i
                                                  ? 'Crown road · +2 Renown'
                                                  : 'Realm ${i + 1}',
                                          },
                                        },
                                      },
                                      key: i == s.actingSeat && winner == null
                                          ? ValueKey('player-turn-timer-$i')
                                          : null,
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
                                    )
                                  else if (i == nextSeat)
                                    Text(
                                      'Next',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10,
                                        height: 1.2,
                                        color: gameColor(
                                          context,
                                          seatColors[i],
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
                                ' /${s.balance.renownTarget}',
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
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ];
      // Reaction toasts drop below each card, or below its column.
      _playerBarSeats = [
        viewerSeat,
        for (final seat in orderedSeats)
          if (seat != viewerSeat) seat,
      ];
      _playerBarColumns = twoRows ? columns : null;
      for (var k = 0; k < tiles.length; k++) {
        tiles[k] = CompositedTransformTarget(
          link: _playerTileLink(_playerBarSeats[k]),
          child: tiles[k],
        );
      }
      if (raidInPlayerBar) {
        final tilesWidth = desktopWidths!.fold<double>(
          0,
          (sum, width) => sum + width + 6,
        );
        // Retain the old centred player group when possible, but never let
        // the left-pinned HUD overlap the first player.
        final leadingGap = math.max(
          6.0,
          (bounds.maxWidth - 8 - _emoteControlWidth - tilesWidth) / 2 -
              _raidHudMaxWidth -
              2 * _desktopRaidMargin,
        );
        return Padding(
          padding: EdgeInsets.fromLTRB(8, 3, _emoteControlWidth, 3),
          child: Row(
            children: [
              SizedBox(
                width: _raidHudMaxWidth + 2 * _desktopRaidMargin,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: _desktopRaidMargin,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _raidDefenseHud(mobileFullscreen: false),
                  ),
                ),
              ),
              SizedBox(width: leadingGap),
              ...tiles,
            ],
          ),
        );
      }
      final content = twoRows
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: tiles.take(columns).toList()),
                const SizedBox(height: rowGap),
                Row(children: tiles.skip(columns).toList()),
              ],
            )
          : Row(children: tiles);
      // Landscape mobile cards share the actual space left after the emote
      // control and margins. Avoid a scrollable entirely when they fit.
      final fitsLandscape =
          !portrait && desktopWidths == null && width <= landscapeWidth;
      return Container(
        height: twoRows ? twoRowHeight : height,
        padding: barPadding,
        child: fitsLandscape
            ? content
            : SingleChildScrollView(
                key: const ValueKey('player-bar-scroll'),
                scrollDirection: Axis.horizontal,
                child: content,
              ),
      );
    },
  );

  void _openPlayerOptions() {
    if (isCompactLandscape(context) ||
        MediaQuery.sizeOf(context).width >= 900) {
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
                      Semantics(
                        identifier: 'match-options-close',
                        child: IconButton(
                          key: const ValueKey('match-options-close'),
                          tooltip: 'Return to board',
                          onPressed: () => Navigator.pop(dialogContext),
                          icon: const Icon(Icons.arrow_back),
                        ),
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
                          fontSize: 17,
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
                          fontSize: 13,
                          height: 1.2,
                          color: gameColor(context, const Color(0xffabbfc2)),
                        ),
                      ),
                    ],
                  ),
                ),
                if (choice != _Move.inspect && phaseAllowsChoice)
                  Semantics(
                    identifier: 'cancel-action-selection',
                    child: IconButton(
                      tooltip: 'Cancel selection',
                      key: const ValueKey('cancel-action-selection'),
                      onPressed: _cancelActionSelection,
                      icon: const Icon(Icons.close),
                    ),
                  ),
              ],
            ),
          ),
        ),
        SizedBox(
          width: railWidth,
          child: switch (true) {
            _ when _reviewingFinishedMatch => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: _resultsButton(),
            ),
            _ =>
              _canFastForward
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      child: _fastForwardButton(),
                    )
                  : Visibility(
                      visible:
                          s.tactical == null && s.phase != MatchPhase.finished,
                      maintainSize: true,
                      maintainAnimation: true,
                      maintainState: true,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        child: _turnButtons(),
                      ),
                    ),
          },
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
      tween: Tween(end: _actionTabs.contains(2) ? 1.0 : 0.0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 240),
      curve: Curves.easeInOutCubic,
      builder: (context, visibility, _) {
        final showCards = _actionTabs.contains(2);
        final width = bounds.maxWidth / (3 + (showCards ? visibility : 0));
        final baseHeight = switch (true) {
          _
              when isCompactLandscape(context) &&
                  MediaQuery.sizeOf(context).width < 900 =>
            44.0,
          _ => _compact ? 48.0 : 54.0,
        };
        const indicatorWeight = 3.0;
        final height = math.max(
          baseHeight,
          20 +
              indicatorWeight +
              MediaQuery.textScalerOf(context).scale(10) * 1.5,
        );
        final labelStyle = DefaultTextStyle.of(context).style
            .copyWith(fontSize: 10);
        return TabBar(
          controller: _actionTabController,
          tabAlignment: showCards && visibility < 1
              ? TabAlignment.center
              : TabAlignment.fill,
          indicatorWeight: indicatorWeight,
          labelPadding: EdgeInsets.zero,
          dividerHeight: 0,
          labelColor: gameColor(context, const Color(0xffefd6a3)),
          unselectedLabelColor: gameColor(context, const Color(0xffa6b6ba)),
          labelStyle: labelStyle,
          unselectedLabelStyle: labelStyle,
          indicatorSize: TabBarIndicatorSize.tab,
          indicatorAnimation: TabIndicatorAnimation.linear,
          indicator: BoxDecoration(
            color: gameColor(context, const Color(0xff2c4145)),
            border: Border(
              bottom: BorderSide(
                width: indicatorWeight,
                color: gameColor(context, const Color(0xffe5c183)),
              ),
            ),
          ),
          tabs: [
            for (final (index, icon, label) in [
              (0, Icons.construction_rounded, 'Build'),
              (1, Icons.swap_horiz_rounded, 'Trade'),
              (2, Icons.style_outlined, 'Cards'),
              (3, Icons.castle_outlined, 'Realm'),
            ])
              if (_actionTabs.contains(index))
                SizedBox(
                  width: index == 2 ? width * visibility : width,
                  height: height - indicatorWeight,
                  child: index == 2
                      ? ClipRect(
                          child: OverflowBox(
                            minWidth: width,
                            maxWidth: width,
                            child: Opacity(
                              opacity: visibility,
                              child: _matchTab(index, icon, label),
                            ),
                          ),
                        )
                      : _matchTab(index, icon, label),
                ),
          ],
        );
      },
    ),
  );

  Widget _matchTab(int index, IconData icon, String label) => Tooltip(
    key: index == 3 ? _realmHintTarget : _tabHintTargets[index],
    message: label,
    child: Semantics(
      identifier:
          'match-tab-${const ['build', 'trade', 'cards', 'realm'][index]}',
      child: Column(
        key: ValueKey(
          'match-tab-${const ['build', 'trade', 'cards', 'realm'][index]}',
        ),
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (index == 2)
            AnimatedBuilder(
              animation: _cardsTabController,
              builder: (context, _) => Transform.translate(
                offset: Offset(0, -3 * _cardsTabPulse),
                child: Transform.scale(
                  key: const ValueKey('cards-tab-pulse'),
                  scale: 1 + 0.2 * _cardsTabPulse,
                  child: Badge(
                    backgroundColor: gameColor(
                      context,
                      const Color(0xffe5c183),
                    ),
                    textColor:
                        ThemeData.estimateBrightnessForColor(
                              gameColor(context, const Color(0xffe5c183)),
                            ) ==
                            Brightness.dark
                        ? Colors.white
                        : const Color(0xff28271e),
                    offset: const Offset(8, -3),
                    label: Text(
                      '$_cardCount',
                      key: const ValueKey('cards-count-badge'),
                    ),
                    child: Icon(
                      icon,
                      size: 20,
                      color: _cardsTabController.isAnimating
                          ? gameColor(context, const Color(0xffefd6a3))
                          : null,
                    ),
                  ),
                ),
              ),
            )
          else
            Icon(icon, size: 20),
          Text(label),
        ],
      ),
    ),
  );
}

/// A player's marker in the same colour as their pieces on the board, so the
/// player row matches the map. On the light theme a dark rim keeps the bright
/// piece colours clear against the cream panels.
class _SeatBadge extends StatelessWidget {
  const _SeatBadge({
    required this.icon,
    required this.color,
    required this.size,
  });

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final light = Theme.of(context).brightness == Brightness.light;
    const rim = Color(0xcc211f1a);
    return Icon(
      icon,
      size: size,
      color: color,
      shadows: light
          ? [
              for (final (dx, dy) in const [
                (1.2, 0.0),
                (-1.2, 0.0),
                (0.0, 1.2),
                (0.0, -1.2),
                (.85, .85),
                (-.85, .85),
                (.85, -.85),
                (-.85, -.85),
              ])
                Shadow(color: rim, offset: Offset(dx, dy)),
            ]
          : null,
    );
  }
}
