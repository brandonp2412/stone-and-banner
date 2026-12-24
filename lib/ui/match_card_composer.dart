part of 'match_screen.dart';

/// Card choices are composed on the resource tray, like trades and discards:
/// goods a card spends are tapped on the tray, and the tray previews the
/// result. Only a confirmed legal option reaches the reducer.
extension _MatchCardComposer on _MatchViewState {
  MatchState get _cardState =>
      s.active == viewerSeat ? s : s.copyWith(active: viewerSeat);

  bool get _canPlayCards =>
      !widget.archivedReplay &&
      _turnBlockReason == null &&
      s.active == viewerSeat &&
      // Loaded Dice is played before the roll; the reducer's options decide
      // which cards each phase allows.
      (s.phase == MatchPhase.actions || s.phase == MatchPhase.roll) &&
      s.tactical == null;

  List<PlayStrategyCard> _cardOptions(int handIndex) {
    if (!_canPlayCards) return const [];
    final onlineOptions = widget.online
        ? (widget.onlineView?['options'] as Map?)
        : null;
    return StrategyHand.legalOptions(
      _cardState,
      handIndex,
      onlineOptions: onlineOptions,
    );
  }

  /// Opens a card. A card that targets the map goes straight to the map,
  /// where the next tap plays it; other cards open their composer.
  void _openCard(int handIndex, {bool discarding = false}) {
    final cards = _cardState.current.cards;
    if (_tradeComposerOpen ||
        _discardComposerOpen ||
        handIndex < 0 ||
        handIndex >= cards.length) {
      return;
    }
    final card = cards[handIndex].definition;
    final options = _cardOptions(handIndex);
    if (!discarding &&
        _canPlayCards &&
        options.isNotEmpty &&
        StrategyHand.usesMap(card.power)) {
      _chooseCardTarget(card, options);
      return;
    }
    _updateView(() {
      _clearActionSelection();
      _cardDraft = _CardDraft(handIndex, card, options, canAct: _canPlayCards)
        ..confirmingDiscard = discarding && _canPlayCards;
    });
  }

  /// Leaves map targeting and asks to discard the card instead.
  void _discardMapCard() {
    if (!_choosingCardTarget) return;
    final handIndex = _mapCardOptions.first.handIndex;
    _cancelActionSelection();
    _openCard(handIndex, discarding: true);
  }

  /// A map target that still needs a decision (a rival's resource, or the
  /// confirmation of an offensive card) continues in the tray composer.
  void _openCardFromMap(List<PlayStrategyCard> matches) {
    final card = _mapCard;
    if (card == null || matches.isEmpty) return;
    T? shared<T>(T? Function(PlayStrategyCard) field) {
      final value = field(matches.first);
      return matches.every((option) => field(option) == value) ? value : null;
    }

    _updateView(() {
      _cardDraft = _CardDraft(
        matches.first.handIndex,
        card,
        _mapCardOptions,
        canAct: _canPlayCards,
        preset: PlayStrategyCard(
          matches.first.handIndex,
          vertex: shared((o) => o.vertex),
          tile: shared((o) => o.tile),
          target: shared((o) => o.target),
          give: shared((o) => o.give),
          receive: shared((o) => o.receive),
          otherTile: shared((o) => o.otherTile),
          roll: shared((o) => o.roll),
        ),
      );
    });
  }

  void _closeCard() => _updateView(() => _cardDraft = null);

  void _cardGive(Resource good) {
    final draft = _cardDraft;
    if (draft == null) return;
    _updateView(() => draft.selectGive(good));
    // Picking the last missing good is the confirmation.
    if (draft.choosesReceive && draft.receive != null && draft.option != null) {
      _playCard();
    }
  }

  void _playCard() {
    final draft = _cardDraft;
    final option = draft?.option;
    if (draft == null || option == null) return;
    final legal = draft.fromMap
        ? _mapCardOptions
        : _cardOptions(draft.handIndex);
    if (!legal.any((o) => mapEquals(o.toJson(), option.toJson()))) return;
    _updateView(() => _cardDraft = null);
    send(option);
  }

  void _discardCard() {
    final draft = _cardDraft;
    if (draft == null || !draft.canAct || s.phase != MatchPhase.actions) {
      return;
    }
    _updateView(() => _cardDraft = null);
    send(DiscardStrategyCard(draft.handIndex));
  }

  void _cardChooseOnMap() {
    final draft = _cardDraft;
    if (draft == null || draft.options.isEmpty) return;
    _updateView(() => _cardDraft = null);
    _chooseCardTarget(draft.card, draft.options);
  }

  /// Keeps an open card composer in step with the match, or closes it.
  void _refreshCardDraft(MatchView oldWidget, int oldSeat) {
    final draft = _cardDraft;
    if (draft == null) return;
    final cards = _cardState.current.cards;
    if (oldWidget.state.seed != s.seed ||
        oldSeat != viewerSeat ||
        draft.handIndex >= cards.length ||
        cards[draft.handIndex].definition.id != draft.card.id ||
        (draft.fromMap && !_choosingCardTarget)) {
      _cardDraft = null;
      return;
    }
    if (identical(oldWidget.state, s)) return;
    final options = draft.fromMap
        ? _mapCardOptions
        : _cardOptions(draft.handIndex);
    if (!draft.refresh(options, canAct: _canPlayCards)) _cardDraft = null;
  }

  Widget _cardTopPanel() => _CardTopPanel(
    draft: _cardDraft!,
    state: _cardState,
    onChange: _updateView,
    onClose: _closeCard,
    onChooseOnMap: _cardChooseOnMap,
    onPlay: _playCard,
    onDiscard: _discardCard,
  );
}

class _CardDraft {
  _CardDraft(
    this.handIndex,
    this.card,
    List<PlayStrategyCard> options, {
    required this.canAct,
    PlayStrategyCard? preset,
  }) : options = List.unmodifiable(options),
       fromMap = preset != null {
    if (preset != null) {
      vertex = preset.vertex;
      tile = preset.tile;
      target = preset.target;
      give = preset.give;
      receive = preset.receive;
      otherTile = preset.otherTile;
      roll = preset.roll;
    }
  }

  final int handIndex;
  final StrategyCard card;
  final bool fromMap;
  List<PlayStrategyCard> options;
  bool canAct;
  int? vertex, tile, target, otherTile, roll;
  Resource? give, receive;
  bool confirmingDiscard = false;

  bool get needsMap =>
      StrategyHand.usesMap(card.power) && !fromMap && options.isNotEmpty;
  bool get choosesGive => !needsMap && options.any((o) => o.give != null);
  bool get choosesReceive => !needsMap && options.any((o) => o.receive != null);
  bool get choosesRoll => !needsMap && options.any((o) => o.roll != null);

  /// Dice totals this card can set, in order.
  List<int> get rolls => [
    for (final option in options)
      if (option.roll != null) option.roll!,
  ];

  int get giveAmount => card.power == CardPower.leverageSwap ? 2 : 1;
  int get receiveAmount => switch (card.power) {
    CardPower.portSwap || CardPower.monopoly => 2,
    CardPower.chooseBasic || CardPower.chooseCommodity => card.amount,
    _ => 1,
  };

  bool _matches(
    PlayStrategyCard o, {
    bool anyGive = false,
    bool anyReceive = false,
  }) =>
      (vertex == null || o.vertex == vertex) &&
      (tile == null || o.tile == tile) &&
      (otherTile == null || o.otherTile == otherTile) &&
      (roll == null || o.roll == roll) &&
      (target == null || o.target == target) &&
      (anyGive || give == null || o.give == give) &&
      (anyReceive || receive == null || o.receive == receive);

  /// Receive choices, in resource order, among the options this draft allows.
  List<Resource> get receivable => [
    for (final good in Resource.values)
      if (options.any((o) => o.receive == good && _matches(o, anyGive: true)))
        good,
  ];

  bool canGive(Resource good) =>
      canAct &&
      choosesGive &&
      options.any(
        (o) => o.give == good && _matches(o, anyGive: true, anyReceive: true),
      );

  bool canReceive(Resource good) =>
      canAct &&
      options.any((o) => o.receive == good && _matches(o, anyReceive: true));

  void selectGive(Resource good) {
    if (give == good) {
      give = null;
      return;
    }
    if (!canGive(good)) return;
    give = good;
    if (receive != null && !options.any(_matches)) receive = null;
  }

  void selectReceive(Resource good) {
    if (receive == good) {
      receive = null;
      return;
    }
    if (canReceive(good)) receive = good;
  }

  /// The one legal play every choice so far points to, if complete.
  PlayStrategyCard? get option {
    if (!canAct || needsMap) return null;
    final candidates = options.where(_matches).toList();
    if (candidates.length != 1) return null;
    final o = candidates.single;
    if ((o.vertex != null && vertex == null) ||
        (o.tile != null && tile == null) ||
        (o.otherTile != null && otherTile == null) ||
        (o.roll != null && roll == null) ||
        (o.target != null && target == null) ||
        (o.give != null && give == null) ||
        (o.receive != null && receive == null)) {
      return null;
    }
    return o;
  }

  /// The change this card makes to the player's own stores.
  Map<Resource, int> get preview {
    final change = <Resource, int>{};
    void add(Resource good, int amount) =>
        change[good] = (change[good] ?? 0) + amount;
    if (canAct && options.isNotEmpty) {
      if (card.power == CardPower.fixedGoods) card.goods.forEach(add);
      if (fromMap && StrategyCards.isOffensive(card.power)) {
        StrategyCards.offensiveCost(card.power)
            .forEach((good, amount) => add(good, -amount));
      }
    }
    if (give != null) add(give!, -giveAmount);
    // A monopoly's haul depends on rivals' hidden stores, so it previews
    // nothing.
    if (receive != null && card.power != CardPower.monopoly) {
      add(receive!, receiveAmount);
    }
    change.removeWhere((_, amount) => amount == 0);
    return change;
  }

  /// Returns false when the choices that opened this draft no longer apply.
  bool refresh(List<PlayStrategyCard> next, {required bool canAct}) {
    options = List.unmodifiable(next);
    this.canAct = canAct;
    if (fromMap && !options.any(_matches)) return false;
    if (give != null && !options.any((o) => o.give == give)) give = null;
    if (receive != null && !options.any(_matches)) receive = null;
    return true;
  }
}

class _CardTopPanel extends StatelessWidget {
  const _CardTopPanel({
    required this.draft,
    required this.state,
    required this.onChange,
    required this.onClose,
    required this.onChooseOnMap,
    required this.onPlay,
    required this.onDiscard,
  });

  final _CardDraft draft;
  final MatchState state;
  final ValueChanged<VoidCallback> onChange;
  final VoidCallback onClose, onChooseOnMap, onPlay, onDiscard;

  @override
  Widget build(BuildContext context) {
    final card = draft.card;
    final gold = gameColor(context, const Color(0xffe5c183));
    final mint = gameColor(context, const Color(0xff73d9c0));
    final muted = gameColor(context, const Color(0xffabbfc2));
    final option = draft.option;
    final preview = draft.preview;
    final spent = {
      for (final e in preview.entries)
        if (e.value < 0) e.key: -e.value,
    };
    final gained = {
      for (final e in preview.entries)
        if (e.value > 0) e.key: e.value,
    };
    final rival = draft.target == null ? null : state.players[draft.target!].id;

    Widget receiveTile(Resource good) {
      final selected = draft.receive == good;
      final enabled = draft.canReceive(good);
      return Semantics(
        identifier: 'card-receive-${good.name}',
        button: true,
        selected: selected,
        enabled: enabled,
        label: 'Receive ${good.displayName}',
        child: Material(
          color: selected
              ? mint.withValues(alpha: .14)
              : gameColor(context, const Color(0xff20343c)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(
              color: selected
                  ? mint
                  : gameColor(context, const Color(0xff40565b)),
            ),
          ),
          child: InkWell(
            key: ValueKey('card-receive-${good.name}'),
            borderRadius: BorderRadius.circular(8),
            onTap: enabled || selected
                ? () {
                    onChange(() => draft.selectReceive(good));
                    // Picking the good is the confirmation once every
                    // other choice is made.
                    if (draft.receive == good && draft.option != null) {
                      onPlay();
                    }
                  }
                : null,
            child: SizedBox(
              height: 50,
              child: Opacity(
                opacity: enabled || selected ? 1 : .43,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ResourceIcon(good, size: 24),
                    const SizedBox(width: 2),
                    Flexible(
                      child: Text(
                        '+${draft.receiveAmount}',
                        style: TextStyle(
                          color: selected ? mint : muted,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Only say what to do next; the effect row already shows what the card
    // does and whether it has a target.
    final String? hint = switch (true) {
      _ when !draft.canAct => 'Play on your turn',
      _
          when draft.card.power == CardPower.setRoll &&
              state.phase != MatchPhase.roll =>
        'Play it next turn, before you roll',
      _ when draft.options.isEmpty => null,
      _ when draft.needsMap => 'Pick a glowing spot',
      _ when draft.choosesGive && draft.give == null =>
        'Tap your tray to give ${draft.giveAmount}',
      _ when draft.choosesRoll => 'Tap the total to roll',
      _ when draft.choosesReceive && draft.card.power == CardPower.monopoly =>
        'Tap the good every rival hands over',
      _ when draft.choosesReceive => 'Tap a good to take it',
      _ => null,
    };

    void confirmDiscard() => onChange(() => draft.confirmingDiscard = true);
    final Widget actions;
    if (draft.confirmingDiscard) {
      actions = Row(
        children: [
          Expanded(
            child: Text(
              'Discard ${card.name} without using it?',
              style: TextStyle(color: gold, fontSize: 12),
            ),
          ),
          Semantics(
            identifier: 'card-keep',
            child: TextButton(
              key: const ValueKey('card-keep'),
              onPressed: () => onChange(() => draft.confirmingDiscard = false),
              child: const Text('Keep card'),
            ),
          ),
          Semantics(
            identifier: 'card-confirm-discard',
            child: FilledButton(
              key: const ValueKey('card-confirm-discard'),
              onPressed: onDiscard,
              child: const Text('Discard'),
            ),
          ),
        ],
      );
    } else {
      actions = Row(
        children: [
          Semantics(
            identifier: 'card-discard',
            child: TextButton.icon(
              key: const ValueKey('card-discard'),
              // Cards are discarded after the roll, like any other action.
              onPressed: draft.canAct && state.phase == MatchPhase.actions
                  ? confirmDiscard
                  : null,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Discard card'),
            ),
          ),
          const Spacer(),
          if (draft.needsMap)
            Semantics(
              identifier: 'card-choose-map',
              child: FilledButton.icon(
                key: const ValueKey('card-choose-map'),
                onPressed: onChooseOnMap,
                icon: const Icon(Icons.place_outlined),
                label: const Text('Choose on map'),
              ),
            )
          else if (!draft.choosesReceive && !draft.choosesRoll)
            Semantics(
              identifier: 'card-play',
              child: FilledButton.icon(
                key: const ValueKey('card-play'),
                onPressed: option != null ? onPlay : null,
                icon: const Icon(Icons.check),
                label: const Text('Play card'),
              ),
            ),
        ],
      );
    }

    return Material(
      key: const ValueKey('inline-card-panel'),
      color: gameColor(context, const Color(0xff182a31)),
      elevation: 5,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final wide = bounds.maxWidth >= 520;
          final goods = draft.choosesReceive
              ? draft.receivable
              : const <Resource>[];
          final perRow = wide ? 8 : 4;
          return Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Semantics(
                      identifier: 'card-close',
                      child: IconButton(
                        key: const ValueKey('card-close'),
                        tooltip: 'Close card',
                        onPressed: onClose,
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                    ),
                    SizedBox(
                      width: 27,
                      height: 36,
                      child: StrategyCardArt(card: card),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        card.name,
                        style: Theme.of(context).textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (rival != null && draft.fromMap)
                      Text(
                        'Target: $rival',
                        key: const ValueKey('card-target'),
                        style: TextStyle(color: gold, fontSize: 12),
                      ),
                  ],
                ),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CardEffect(
                          key: const ValueKey('card-effect'),
                          card: card,
                          state: state,
                          options: draft.canAct ? draft.options : null,
                          size: 22,
                        ),
                        if (draft.choosesRoll && draft.canAct) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            children: [
                              for (final total in draft.rolls)
                                SizedBox(
                                  width: wide ? 52 : 44,
                                  height: 40,
                                  child: OutlinedButton(
                                    key: ValueKey('card-roll-$total'),
                                    style: OutlinedButton.styleFrom(
                                      padding: EdgeInsets.zero,
                                      foregroundColor: total == 6 || total == 8
                                          ? const Color(0xffff9b8a)
                                          : null,
                                    ),
                                    onPressed: () {
                                      onChange(() => draft.roll = total);
                                      if (draft.option != null) onPlay();
                                    },
                                    child: Text(
                                      '$total',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        if (goods.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(switch (true) {
                            _ when card.power == CardPower.monopoly =>
                              'Each rival gives up to 2',
                            _ when rival == null => 'Receive',
                            _ => 'Take from $rival',
                          }, style: TextStyle(color: muted, fontSize: 12)),
                          const SizedBox(height: 4),
                          for (
                            var start = 0;
                            start < goods.length;
                            start += perRow
                          ) ...[
                            if (start > 0) const SizedBox(height: 4),
                            Row(
                              children: [
                                for (var i = start; i < start + perRow; i++)
                                  Expanded(
                                    child: i < goods.length
                                        ? Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 2,
                                            ),
                                            child: receiveTile(goods[i]),
                                          )
                                        : const SizedBox.shrink(),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
                if (preview.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text.rich(
                    TextSpan(
                      children: [
                        if (spent.isNotEmpty)
                          TextSpan(
                            text: 'Give ${tradeBundleText(spent)}',
                            style: TextStyle(color: gold),
                          ),
                        if (spent.isNotEmpty && gained.isNotEmpty)
                          const WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: 5),
                              child: Icon(
                                Icons.arrow_forward_rounded,
                                size: 14,
                              ),
                            ),
                          ),
                        if (gained.isNotEmpty)
                          TextSpan(
                            text: 'Get ${tradeBundleText(gained)}',
                            style: TextStyle(color: mint),
                          ),
                      ],
                    ),
                    key: const ValueKey('card-preview'),
                    style: const TextStyle(fontSize: 12),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 4),
                actions,
                if (hint != null)
                  Text(
                    hint,
                    key: const ValueKey('card-hint'),
                    style: TextStyle(fontSize: 11, color: muted),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
