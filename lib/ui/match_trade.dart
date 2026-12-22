part of 'match_screen.dart';

extension _MatchTrade on _MatchViewState {
  Future<void> _resourceTrade(Resource resource) {
    final state = _tradeState;
    final held = state.current.stores[resource] ?? 0;
    final rate = MatchEngine.tradeRate(state, viewerSeat, resource);
    return _openTrade(
      held >= rate ? _TradeKind.bank : _TradeKind.player,
      initialGive: resource,
      fromTray: true,
    );
  }

  Future<void> exchange() => _openTrade(_TradeKind.bank);

  Future<void> offer([TradeProposal? counter]) =>
      _openTrade(_TradeKind.player, counter: counter);

  bool get _canOpenTrade =>
      !widget.archivedReplay &&
      _turnBlockReason == null &&
      s.active == viewerSeat &&
      s.phase == MatchPhase.actions;

  Future<void> _openTrade(
    _TradeKind kind, {
    TradeProposal? counter,
    Resource? initialGive,
    int? initialTarget,
    bool fromTray = false,
  }) async {
    if (_tradeComposerOpen ||
        _cardDraft != null ||
        widget.archivedReplay ||
        (counter == null && !_canOpenTrade) ||
        (counter == null &&
            kind == _TradeKind.player &&
            s.offers.any((offer) => offer.proposer == viewerSeat)) ||
        (counter != null && !_canReplyToIncoming(counter)) ||
        s.phase != MatchPhase.actions ||
        (s.blocksTurnForDiscard || s.pendingDiscards.containsKey(viewerSeat)) ||
        s.tactical != null) {
      return;
    }
    if ((widget.viewingSeat ?? viewerSeat) != viewerSeat) return;
    _updateView(() {
      _tradeDraft = _TradeDraft(
        _tradeState,
        kind,
        counter: counter,
        initialGive: initialGive,
        initialTarget: initialTarget,
      );
    });
  }

  MatchState get _tradeState =>
      s.active == viewerSeat ? s : s.copyWith(active: viewerSeat);

  bool _tradeStillAllowed(_TradeDraft draft) =>
      !widget.archivedReplay &&
      (widget.viewingSeat ?? viewerSeat) == viewerSeat &&
      s.phase == MatchPhase.actions &&
      !s.blocksTurnForDiscard &&
      !s.pendingDiscards.containsKey(viewerSeat) &&
      s.tactical == null &&
      (draft.counter == null
          ? _canOpenTrade &&
                (draft.kind == _TradeKind.bank ||
                    !s.offers.any((offer) => offer.proposer == viewerSeat))
          : s.offers.any(
              (offer) =>
                  offer.id == draft.counter!.id && _canReplyToIncoming(offer),
            ));

  void _closeTrade() {
    _updateView(() => _tradeDraft = null);
    _scheduleIncomingTrade();
  }

  void _submitTrade() {
    final draft = _tradeDraft;
    if (draft == null ||
        !_tradeStillAllowed(draft) ||
        !draft.valid(_tradeState)) {
      return;
    }
    final event = draft.event(_tradeState);
    _closeTrade();
    send(event);
  }

  void _tradeGive(Resource resource) {
    final draft = _tradeDraft;
    if (draft == null) {
      _resourceTrade(resource);
      return;
    }
    if (draft.canGive(_tradeState, resource)) {
      _updateView(() => draft.addGive(_tradeState, resource));
    } else if (!draft.bank && (draft.gives(_tradeState)[resource] ?? 0) > 0) {
      _updateView(() => draft.removeGive(resource));
    }
  }

  void _switchTradeKind(_TradeKind kind) {
    final draft = _tradeDraft;
    if (draft == null || draft.kind == kind || draft.counter != null) return;
    if (kind == _TradeKind.player &&
        s.offers.any((offer) => offer.proposer == viewerSeat)) {
      return;
    }
    _updateView(() => _tradeDraft = draft.switchKind(_tradeState, kind));
  }

  Widget _tradeTopPanel() {
    final draft = _tradeDraft!;
    return _TradeTopPanel(
      draft: draft,
      state: _tradeState,
      canOffer: !s.offers.any((offer) => offer.proposer == viewerSeat),
      onChange: (change) => _updateView(change),
      onKindSelected: _switchTradeKind,
      onClose: _closeTrade,
      onSubmit: _submitTrade,
    );
  }

  bool _canReplyToIncoming(TradeProposal offer) =>
      s.phase == MatchPhase.actions &&
      (!s.blocksTurnForDiscard && !s.pendingDiscards.containsKey(viewerSeat)) &&
      s.tactical == null &&
      offer.canRespond(viewerSeat) &&
      ((!widget.observing && s.active == viewerSeat) ||
          (offer.proposer == s.active &&
              (!widget.online || widget.tradeReplyAllowed)));

  /// An offer is announced once. Closing the dialog does not answer it:
  /// the same offer remains in the Trade tab without a floating reminder.
  void _scheduleIncomingTrade() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Revealing a suspended view updates it, which schedules this again.
      if (!mounted ||
          widget.suspended ||
          _rollingDice != null ||
          _incomingTradeOpen ||
          _tradeComposerOpen ||
          s.tactical != null ||
          s.phase != MatchPhase.actions ||
          !(ModalRoute.of(context)?.isCurrent ?? true)) {
        return;
      }
      final incoming = s.offers
          .where(
            (offer) =>
                !_notifiedTradeOfferIds.contains(offer.id) &&
                _canReplyToIncoming(offer),
          )
          .firstOrNull;
      if (incoming == null) return;
      _notifiedTradeOfferIds.add(incoming.id);
      _updateView(() {
        _incomingTradeOpen = true;
        _incomingDialogOfferId = incoming.id;
      });
      showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) {
          _incomingDialogContext = dialogContext;
          return Dialog(
            key: const ValueKey('incoming-trade-dialog'),
            insetPadding: const EdgeInsets.all(10),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 560,
                maxHeight: MediaQuery.sizeOf(dialogContext).height - 20,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Trade offer',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('dismiss-incoming-trade'),
                          tooltip: 'Dismiss',
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.of(dialogContext).pop(),
                        ),
                      ],
                    ),
                    TradeMarket(
                      state: s,
                      viewerSeat: viewerSeat,
                      computerSeats: widget.computerSeats,
                      onlyIncomingOfferId: incoming.id,
                      allowOffers: false,
                      allowCounters:
                          !widget.observing ||
                          widget.tradeReplyAllowed ||
                          !widget.online,
                      privateOpponentHands: widget.online,
                      onBank: () {},
                      onOffer: () {},
                      onCounter: (trade) {
                        Navigator.of(dialogContext).pop();
                        offer(trade);
                      },
                      onEvent: (event) {
                        Navigator.of(dialogContext).pop();
                        send(event);
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ).whenComplete(() {
        if (!mounted) return;
        _updateView(() {
          _incomingTradeOpen = false;
          _incomingDialogContext = null;
          _incomingDialogOfferId = null;
        });
        _scheduleIncomingTrade();
      });
    });
    // A turn change can enqueue this from another post-frame callback.
    // Ensure the next frame runs even when the UI has no active animation.
    WidgetsBinding.instance.ensureVisualUpdate();
  }
}

enum _TradeKind { bank, player }

/// A draft never changes the engine or the actual inventory.
class _TradeDraft {
  _TradeDraft(
    MatchState s,
    this.kind, {
    this.counter,
    Resource? initialGive,
    int? initialTarget,
  }) {
    final trade = counter;
    target = trade?.proposer ?? initialTarget ?? -1;
    give = trade?.want ?? Resource.wood;
    take = trade?.give ?? Resource.wool;
    giveCount = trade?.wantCount ?? 1;
    takeCount = trade?.giveCount ?? 1;
    extraGive = Map.of(trade?.wants ?? {})..remove(give);
    extraTake = Map.of(trade?.gives ?? {})..remove(take);
    if (trade?.wantsAny == true) {
      give = Resource.values.firstWhere(
        (good) =>
            !trade!.gives.containsKey(good) &&
            (s.current.stores[good] ?? 0) >= trade.wantCount,
        orElse: () => Resource.values.firstWhere(
          (good) => !trade!.gives.containsKey(good),
        ),
      );
      giveCount = trade!.wantCount;
    }
    if (trade == null) {
      final payable = Resource.values.where(
        (good) =>
            (s.current.stores[good] ?? 0) >=
            (kind == _TradeKind.bank
                ? MatchEngine.tradeRate(s, s.active, good)
                : 1),
      );
      if (payable.isNotEmpty) give = payable.first;
      _selectUsefulExchange(s);
      give = initialGive ?? give;
      if (give == take) {
        take = Resource.values.firstWhere((good) => good != give);
      }
    }
    if (kind == _TradeKind.player &&
        trade == null &&
        (s.current.stores[give] ?? 0) == 0) {
      giveCount = 0;
      takeCount = 0;
    }
    if (kind == _TradeKind.bank) {
      if ((s.current.stores[give] ?? 0) <
          MatchEngine.tradeRate(s, s.active, give)) {
        bankTimes = 0;
      }
      if ((s.bank[take] ?? 0) < MatchEngine.bankTradeReceipt(s, take)) {
        take = _bankDestination(s, give);
      }
    }
  }

  _TradeDraft switchKind(MatchState s, _TradeKind nextKind) {
    final offered = gives(s);
    final requested = wants(s);
    final source = offered.containsKey(give) || offered.isEmpty
        ? give
        : offered.keys.first;
    final destination = requested.containsKey(take) || requested.isEmpty
        ? take
        : requested.keys.first;
    final next = _TradeDraft(s, nextKind, initialGive: source);
    // The mode switch translates the current draft, never runs a new suggestion.
    next.give = source;
    next.take = destination == source
        ? Resource.values.firstWhere((good) => good != source)
        : destination;
    next.target = target;
    if (next.bank) {
      final affordable =
          (s.current.stores[source] ?? 0) ~/ next.rate(s, source);
      final stock = (s.bank[next.take] ?? 0) ~/ next.receipt(s, next.take);
      final desired = math.max(
        1,
        ((requested[next.take] ?? 1) / next.receipt(s, next.take)).ceil(),
      );
      next.bankTimes = offered.isEmpty
          ? 0
          : math.min(desired, math.min(affordable, stock));
    } else {
      next.giveCount = bankTimes;
      next.takeCount = requested[next.take] ?? 0;
    }
    return next;
  }

  final _TradeKind kind;
  final TradeProposal? counter;
  late int target;
  late Resource give;
  late Resource take;
  Map<Resource, int> extraGive = {};
  Map<Resource, int> extraTake = {};
  late int giveCount;
  late int takeCount;
  int bankTimes = 1;
  bool wantsAny = false;
  int anyCount = 1;
  final List<VoidCallback> _undo = [];

  bool get bank => kind == _TradeKind.bank;
  bool get any => !bank && wantsAny;
  bool get canUndo => _undo.isNotEmpty;

  void remember() {
    final oldGive = give;
    final oldTake = take;
    final oldGiveCount = giveCount;
    final oldTakeCount = takeCount;
    final oldTimes = bankTimes;
    final oldExtraGive = Map<Resource, int>.of(extraGive);
    final oldExtraTake = Map<Resource, int>.of(extraTake);
    final oldAny = wantsAny;
    final oldAnyCount = anyCount;
    _undo.add(() {
      give = oldGive;
      take = oldTake;
      giveCount = oldGiveCount;
      takeCount = oldTakeCount;
      bankTimes = oldTimes;
      extraGive = oldExtraGive;
      extraTake = oldExtraTake;
      wantsAny = oldAny;
      anyCount = oldAnyCount;
    });
  }

  void undo() {
    if (canUndo) _undo.removeLast()();
  }

  int rate(MatchState s, Resource good) =>
      MatchEngine.tradeRate(s, s.active, good);
  int receipt(MatchState s, Resource good) =>
      MatchEngine.bankTradeReceipt(s, good);

  Map<Resource, int> gives(MatchState s) => bank
      ? {if (bankTimes > 0) give: rate(s, give) * bankTimes}
      : {...extraGive, if (giveCount > 0) give: giveCount};

  Map<Resource, int> wants(MatchState s) => bank
      ? {if (bankTimes > 0) take: receipt(s, take) * bankTimes}
      : {if (!any) ...extraTake, if (!any && takeCount > 0) take: takeCount};

  Resource _bankDestination(MatchState s, Resource offered) =>
      Resource.values.firstWhere(
        (good) => good != offered && (s.bank[good] ?? 0) >= receipt(s, good),
        orElse: () => Resource.values.firstWhere((good) => good != offered),
      );

  bool canGive(MatchState s, Resource good) {
    final held = s.current.stores[good] ?? 0;
    if (!bank) {
      return (wants(s)[good] ?? 0) == 0 &&
          held > (gives(s)[good] ?? 0) &&
          (!any ||
              gives(s).containsKey(good) ||
              gives(s).length < Resource.values.length - 1);
    }
    final next = good == give ? bankTimes + 1 : 1;
    final destination = good == take ? _bankDestination(s, good) : take;
    return next <= 99 &&
        held >= rate(s, good) * next &&
        (s.bank[destination] ?? 0) >= receipt(s, destination) * next;
  }

  void addGive(MatchState s, Resource good) {
    if (!canGive(s, good)) return;
    remember();
    if (bank) {
      bankTimes = good == give ? bankTimes + 1 : 1;
      give = good;
      if (take == give) take = _bankDestination(s, give);
    } else if (good == give) {
      giveCount++;
    } else {
      extraGive[good] = (extraGive[good] ?? 0) + 1;
    }
  }

  bool canTake(MatchState s, Resource good) => bank
      ? good != give &&
            (s.bank[good] ?? 0) >= receipt(s, good) * math.max(1, bankTimes)
      : (gives(s)[good] ?? 0) == 0 && (wants(s)[good] ?? 0) < 99;

  void addTake(MatchState s, Resource good) {
    if (!canTake(s, good)) return;
    remember();
    if (bank) {
      take = good;
    } else {
      if (any) {
        wantsAny = false;
        takeCount = 0;
        extraTake.clear();
      }
      if (good == take) {
        takeCount++;
      } else {
        extraTake[good] = (extraTake[good] ?? 0) + 1;
      }
    }
  }

  void removeGive(Resource good) {
    if (bank) {
      if (give != good || bankTimes == 0) return;
      remember();
      bankTimes--;
      return;
    }
    final count = good == give ? giveCount : extraGive[good] ?? 0;
    if (count == 0) return;
    remember();
    if (good == give) {
      giveCount--;
    } else if (count == 1) {
      extraGive.remove(good);
    } else {
      extraGive[good] = count - 1;
    }
  }

  void removeTake(Resource good) {
    if (bank || any) return;
    final count = good == take ? takeCount : extraTake[good] ?? 0;
    if (count == 0) return;
    remember();
    if (good == take) {
      takeCount--;
    } else if (count == 1) {
      extraTake.remove(good);
    } else {
      extraTake[good] = count - 1;
    }
  }

  bool valid(MatchState s) {
    final offered = gives(s);
    final requested = wants(s);
    return offered.isNotEmpty &&
        canPayTrade(s.current.stores, offered) &&
        offered.keys.every((good) => !requested.containsKey(good)) &&
        (bank
            ? bankTimes > 0 &&
                  give != take &&
                  (s.bank[take] ?? 0) >= receipt(s, take) * bankTimes
            : target != s.active &&
                  ((any && offered.length < Resource.values.length) ||
                      (!any && requested.isNotEmpty)));
  }

  MatchEvent event(MatchState s) {
    if (bank) return BankExchange(give, take, times: bankTimes);
    final offered = gives(s);
    final requested = wants(s);
    final firstGive = offered.containsKey(give) ? give : offered.keys.first;
    final firstTake = any || requested.containsKey(take)
        ? take
        : requested.keys.first;
    return ProposeTrade(
      target,
      firstGive,
      offered[firstGive]!,
      firstTake,
      any ? anyCount : requested[firstTake]!,
      counterOf: counter?.id,
      counterActor: counter?.target == -1 ? s.active : null,
      giveBundle: offered,
      wantBundle: requested,
    );
  }

  void _selectUsefulExchange(MatchState s) {
    final stores = s.current.stores;
    final fundedPlayers = s.players.toList();
    fundedPlayers[s.active] = s.current.copyWith(
      stores: {for (final good in Resource.values) good: 99},
    );
    final funded = s.copyWith(players: fundedPlayers);
    final costs = [
      if (MatchEngine.legalEdges(funded).isNotEmpty)
        MatchEngine.effectiveRoadCost(s),
      if (MatchEngine.legalVertices(funded).isNotEmpty) MatchEngine.villageCost,
      if (s.sites.values.any(
        (site) => site.owner == s.active && site.structure == Structure.village,
      ))
        MatchEngine.townCost,
      if (s.sites.values.any(
        (site) => site.owner == s.active && site.structure == Structure.town,
      ))
        MatchEngine.capitalCost,
      for (final track in StrategyDeck.values)
        if (MatchEngine.canDevelop(funded, track))
          MatchEngine.developmentCost(s, track, s.current.level(track) + 1),
    ];
    int shortfall(Map<Resource, int> cost) => cost.entries.fold(
      0,
      (total, e) => total + (e.value - (stores[e.key] ?? 0)).clamp(0, e.value),
    );
    final incomplete = costs.where((cost) => shortfall(cost) > 0).toList()
      ..sort((a, b) {
        final missing = shortfall(a).compareTo(shortfall(b));
        if (missing != 0) return missing;
        // Prefer completing the larger build when both need the same goods.
        return b.values
            .fold<int>(0, (a, b) => a + b)
            .compareTo(a.values.fold<int>(0, (a, b) => a + b));
      });
    for (final cost in incomplete) {
      for (final wanted in Resource.values) {
        if ((stores[wanted] ?? 0) >= (cost[wanted] ?? 0) ||
            (s.bank[wanted] ?? 0) < 1) {
          continue;
        }
        for (final offered in Resource.values) {
          if (offered == wanted) continue;
          final rate = kind == _TradeKind.bank
              ? MatchEngine.tradeRate(s, s.active, offered)
              : 1;
          final receipt = kind == _TradeKind.bank
              ? MatchEngine.bankTradeReceipt(s, wanted)
              : 1;
          if ((stores[offered] ?? 0) < rate ||
              (s.bank[wanted] ?? 0) < receipt) {
            continue;
          }
          if (cost.entries.every(
            (e) =>
                (stores[e.key] ?? 0) -
                    (e.key == offered ? rate : 0) +
                    (e.key == wanted ? receipt : 0) >=
                e.value,
          )) {
            give = offered;
            take = wanted;
            takeCount = 1;
            return;
          }
        }
      }
    }
    // Otherwise seek goods with no production in the player's network.
    final produced = <Resource>{};
    for (final entry in s.sites.entries.where(
      (e) => e.value.owner == s.active,
    )) {
      for (final tile in s.topology.vertices[entry.key].tiles) {
        final resource = s.board.tiles[tile].land.produces;
        if (resource != null) produced.add(resource);
      }
    }
    final candidates =
        Resource.values.where((r) => r != give && (s.bank[r] ?? 0) > 0).toList()
          ..sort((a, b) {
            final production = (produced.contains(a) ? 1 : 0).compareTo(
              produced.contains(b) ? 1 : 0,
            );
            return production != 0
                ? production
                : (stores[a] ?? 0).compareTo(stores[b] ?? 0);
          });
    if (candidates.isNotEmpty) take = candidates.first;
  }
}

/// The panel is inside the match layout, never above the resource tray.
class _TradeTopPanel extends StatelessWidget {
  const _TradeTopPanel({
    required this.draft,
    required this.state,
    required this.canOffer,
    required this.onChange,
    required this.onKindSelected,
    required this.onClose,
    required this.onSubmit,
  });
  final _TradeDraft draft;
  final MatchState state;
  final bool canOffer;
  final ValueChanged<VoidCallback> onChange;
  final ValueChanged<_TradeKind> onKindSelected;
  final VoidCallback onClose, onSubmit;

  @override
  Widget build(BuildContext context) {
    final bank = draft.bank;
    final gives = draft.gives(state);
    final wants = draft.wants(state);
    final mint = gameColor(context, const Color(0xff73d9c0));
    final muted = gameColor(context, const Color(0xffabbfc2));
    final title = switch (true) {
      _ when bank => 'Bank exchange',
      _ when draft.counter == null => 'Standing offer',
      _ => 'Counteroffer',
    };
    final kindSelector = SegmentedButton<_TradeKind>(
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(
        visualDensity: VisualDensity.standard,
        minimumSize: const Size(0, 44),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: _controlShape,
      ),
      segments: [
        ButtonSegment(
          value: _TradeKind.player,
          enabled: canOffer,
          label: Semantics(
            identifier: 'trade-kind-player',
            child: const Text('Player', key: ValueKey('trade-kind-player')),
          ),
        ),
        ButtonSegment(
          value: _TradeKind.bank,
          label: Semantics(
            identifier: 'trade-kind-bank',
            child: const Text('Bank', key: ValueKey('trade-kind-bank')),
          ),
        ),
      ],
      selected: {draft.kind},
      onSelectionChanged: (selected) => onKindSelected(selected.first),
    );
    final outline = gameColor(context, const Color(0xff40565b));
    Widget recipient() => Container(
      height: 44,
      padding: const EdgeInsets.only(left: 12, right: 6),
      decoration: ShapeDecoration(
        shape: _controlShape.copyWith(side: BorderSide(color: outline)),
      ),
      child: DropdownButton<int>(
        key: const ValueKey('offer-target-selector'),
        value: draft.target,
        isExpanded: true,
        underline: const SizedBox.shrink(),
        selectedItemBuilder: (_) => [
          const Align(
            alignment: Alignment.centerLeft,
            child: Text('To everyone'),
          ),
          for (var seat = 0; seat < state.players.length; seat++)
            if (seat != state.active)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'To ${state.players[seat].id}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
        ],
        items: [
          const DropdownMenuItem(
            key: ValueKey('offer-target-everyone'),
            value: -1,
            child: Text('To everyone'),
          ),
          for (var seat = 0; seat < state.players.length; seat++)
            if (seat != state.active)
              DropdownMenuItem(
                value: seat,
                child: Text(
                  'To ${state.players[seat].id}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
        ],
        onChanged: (value) {
          if (value != null) onChange(() => draft.target = value);
        },
      ),
    );
    Widget anyControl() => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FilterChip(
          key: const ValueKey('trade-any-resource'),
          label: const Text('Any resource'),
          visualDensity: VisualDensity.compact,
          selected: draft.any,
          onSelected: (value) => onChange(() {
            draft.remember();
            draft.wantsAny = value;
          }),
        ),
        if (draft.any) ...[
          IconButton(
            key: const ValueKey('trade-any-minus'),
            tooltip: 'Request one fewer',
            onPressed: draft.anyCount > 1
                ? () => onChange(() {
                    draft.remember();
                    draft.anyCount--;
                  })
                : null,
            icon: const Icon(Icons.remove),
          ),
          Text('${draft.anyCount}'),
          IconButton(
            key: const ValueKey('trade-any-plus'),
            tooltip: 'Request one more',
            onPressed: draft.anyCount < 99
                ? () => onChange(() {
                    draft.remember();
                    draft.anyCount++;
                  })
                : null,
            icon: const Icon(Icons.add),
          ),
        ],
      ],
    );
    Widget receiveTile(Resource good) {
      final count = wants[good] ?? 0;
      final selected = bank ? good == draft.take : count > 0;
      final enabled = draft.canTake(state, good);
      return Tooltip(
        message: bank
            ? '${good.displayName}: ${state.bank[good] ?? 0} in bank'
            : 'Request ${good.displayName}. Use minus to remove one.',
        child: Semantics(
          button: true,
          selected: selected,
          enabled: enabled,
          label: '${good.displayName}, $count requested',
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
              key: ValueKey('trade-get-${good.name}'),
              borderRadius: BorderRadius.circular(8),
              onTap: switch (true) {
                _ when enabled => () => onChange(
                  () => draft.addTake(state, good),
                ),
                _ when !bank && count > 0 => () => onChange(
                  () => draft.removeTake(good),
                ),
                _ => null,
              },
              onLongPress: !bank && count > 0
                  ? () => onChange(() => draft.removeTake(good))
                  : null,
              child: SizedBox(
                height: 50,
                child: Opacity(
                  opacity: enabled || selected ? 1 : .43,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (!bank && count > 0)
                        SizedBox(
                          width: 26,
                          height: 50,
                          child: IconButton(
                            key: ValueKey('trade-remove-get-${good.name}'),
                            tooltip:
                                'Remove one ${good.displayName} from request',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () =>
                                onChange(() => draft.removeTake(good)),
                            icon: Icon(
                              Icons.remove_circle_outline,
                              size: 18,
                              color: mint,
                            ),
                          ),
                        ),
                      ResourceIcon(good, size: !bank && count > 0 ? 18 : 24),
                      if (bank || count > 0) const SizedBox(width: 2),
                      if (bank || count > 0)
                        Flexible(
                          child: Text(
                            switch (true) {
                              _ when selected && count > 0 => '+$count',
                              _ =>
                                '${draft.receipt(state, good) * math.max(1, draft.bankTimes)}',
                            },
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
        ),
      );
    }

    final youGet = Text(
      'You get',
      style: TextStyle(color: mint, fontSize: 14, fontWeight: FontWeight.w700),
    );

    // The button states the deal, so there is no separate summary to compare.
    Widget submit() {
      final valid = draft.valid(state);
      final action = switch (true) {
        _ when bank => 'Exchange',
        _ when draft.counter == null => valid ? 'Offer' : 'Send offer',
        _ => valid ? 'Counter' : 'Send counter',
      };
      final wanted = draft.any
          ? '${draft.anyCount} of anything'
          : tradeBundleText(wants);
      return Semantics(
        identifier: 'trade-submit',
        child: FilledButton(
          key: const ValueKey('trade-submit'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            visualDensity: VisualDensity.standard,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: _controlShape,
          ),
          onPressed: valid ? onSubmit : null,
          child: DefaultTextStyle.merge(
            textAlign: TextAlign.center,
            child: ResourceLabel(
              valid ? '$action ${tradeBundleText(gives)} for $wanted' : action,
              key: const ValueKey('trade-offer-preview'),
            ),
          ),
        ),
      );
    }

    return Material(
      key: const ValueKey('inline-trade-panel'),
      color: gameColor(context, const Color(0xff182a31)),
      elevation: 5,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final wide = bounds.maxWidth >= 520;
          return Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    IconButton(
                      key: const ValueKey('trade-close'),
                      tooltip: 'Close trade',
                      onPressed: onClose,
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    Expanded(
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (wide && draft.counter == null) kindSelector,
                    IconButton(
                      key: const ValueKey('trade-undo'),
                      tooltip: 'Undo draft change',
                      onPressed: draft.canUndo
                          ? () => onChange(draft.undo)
                          : null,
                      icon: const Icon(Icons.undo_rounded),
                    ),
                  ],
                ),
                if (!wide && draft.counter == null)
                  Row(
                    children: [
                      Expanded(child: kindSelector),
                      if (!bank) ...[
                        const SizedBox(width: 8),
                        Expanded(child: recipient()),
                      ],
                    ],
                  ),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            children: [
                              if (bank) ...[
                                Text(
                                  'You get · ${draft.rate(state, draft.give)}:${draft.receipt(state, draft.take)} rate',
                                  style: TextStyle(color: mint, fontSize: 13),
                                ),
                                Text(
                                  '${draft.bankTimes} ${draft.bankTimes == 1 ? "exchange" : "exchanges"}',
                                  key: const ValueKey('bank-bundle-count'),
                                  style: TextStyle(color: muted, fontSize: 12),
                                ),
                              ] else ...[
                                if (draft.counter != null)
                                  Text('To ${state.players[draft.target].id}')
                                else if (wide)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(width: 190, child: recipient()),
                                      const SizedBox(width: 12),
                                      youGet,
                                    ],
                                  ),
                                if (!wide || draft.counter != null) youGet,
                                anyControl(),
                              ],
                            ],
                          ),
                        ),
                        for (var row = 0; row < (wide ? 1 : 2); row++) ...[
                          if (row > 0) const SizedBox(height: 4),
                          Row(
                            children: [
                              for (final good
                                  in Resource.values
                                      .skip(row * 4)
                                      .take(wide ? 8 : 4))
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                    ),
                                    child: receiveTile(good),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                submit(),
                if (!draft.valid(state))
                  Text(
                    'Tap your tray to give, then pick what you get',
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
