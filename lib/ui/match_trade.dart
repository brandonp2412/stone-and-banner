part of 'match_screen.dart';

extension _MatchTrade on _MatchViewState {
  Future<void> _resourceTrade(Resource resource) =>
      _openTrade(_TradeKind.bank, initialGive: resource, fromTray: true);

  Future<void> exchange() => _openTrade(_TradeKind.bank);

  Future<void> offer([TradeProposal? counter]) =>
      _openTrade(_TradeKind.player, counter: counter);

  bool get _canOpenTrade =>
      !widget.observing &&
      s.active == viewerSeat &&
      s.phase == MatchPhase.actions &&
      s.tactical == null;

  Future<void> _openTrade(
    _TradeKind kind, {
    TradeProposal? counter,
    Resource? initialGive,
    int? initialTarget,
    bool fromTray = false,
  }) async {
    if (widget.archivedReplay || _tradeComposerOpen) return;
    String? blockedTrade() {
      if (counter != null) {
        return s.offers.any((offer) => offer.id == counter.id) &&
                _canReplyToIncoming(counter)
            ? null
            : 'This offer is no longer available.';
      }
      if (!_canOpenTrade || s.pendingDiscards.isNotEmpty) {
        return _turnBlockReason ?? _phaseActionHint;
      }
      if (kind == _TradeKind.player &&
          s.offers.any((o) => o.proposer == viewerSeat)) {
        return 'You already have an offer awaiting a reply.';
      }
      return null;
    }

    _updateView(() => _tradeComposerOpen = true);
    final mobileTrade = MediaQuery.sizeOf(context).width < 900;
    final event = await showDialog<MatchEvent>(
      context: context,
      barrierColor: mobileTrade || fromTray ? Colors.black38 : null,
      builder: (_) => StatefulBuilder(
        builder: (context, updateKind) {
          return Dialog(
            // Fill the mobile viewport above the bottom resource tray.
            insetPadding: switch (true) {
              _ when mobileTrade => const EdgeInsets.fromLTRB(4, 4, 4, 64),
              _ =>
                fromTray
                    ? const EdgeInsets.fromLTRB(12, 8, 12, 72)
                    : const EdgeInsets.all(12),
            },
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: mobileTrade ? double.infinity : 740,
              height: switch (true) {
                _ when mobileTrade => MediaQuery.sizeOf(context).height,
                _ => math.min(
                  MediaQuery.sizeOf(context).height - (fromTray ? 90 : 32),
                  500.0,
                ),
              },
              child: _TradeComposer(
                state: s.active == viewerSeat
                    ? s
                    : s.copyWith(active: viewerSeat),
                blockReason: blockedTrade,
                onBlocked: (from, message) =>
                    _blockedAction(message, from: from),
                kind: kind,
                counter: counter,
                initialGive: initialGive,
                initialTarget: initialTarget,
                onKindSelected: counter == null
                    ? (value) => updateKind(() => kind = value)
                    : null,
              ),
            ),
          );
        },
      ),
    );
    if (mounted) {
      _updateView(() => _tradeComposerOpen = false);
      _scheduleIncomingTrade();
    }
    if (mounted && event != null && blockedTrade() == null) send(event);
  }

  bool _canReplyToIncoming(TradeProposal offer) =>
      s.phase == MatchPhase.actions &&
      s.pendingDiscards.isEmpty &&
      s.tactical == null &&
      offer.canRespond(viewerSeat) &&
      ((!widget.observing && s.active == viewerSeat) ||
          (offer.proposer == s.active &&
              (!widget.online || widget.tradeReplyAllowed)));

  /// An offer is announced once. Closing the dialog does not answer it:
  /// the same offer remains in the Trade tab without a floating reminder.
  void _scheduleIncomingTrade() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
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
                      onBlocked: (from, message) =>
                          _blockedAction(message, from: from),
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

/// A focused dialog composes a trade while the table remains in place.
class _TradeComposer extends StatefulWidget {
  const _TradeComposer({
    required this.state,
    required this.kind,
    required this.blockReason,
    required this.onBlocked,
    this.counter,
    this.initialGive,
    this.initialTarget,
    this.onKindSelected,
  });
  final MatchState state;
  final _TradeKind kind;
  final String? Function() blockReason;
  final void Function(BuildContext, String) onBlocked;
  final TradeProposal? counter;
  final Resource? initialGive;
  final int? initialTarget;
  final ValueChanged<_TradeKind>? onKindSelected;

  @override
  State<_TradeComposer> createState() => _TradeComposerState();
}

class _TradeComposerState extends State<_TradeComposer> {
  late int target;
  late Resource give;
  late Resource take;
  Map<Resource, int> extraGive = {};
  Map<Resource, int> extraTake = {};
  late int giveCount;
  late int takeCount;
  int bankTimes = 1;
  void _selectUsefulExchange() {
    final s = widget.state;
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
          final rate = widget.kind == _TradeKind.bank
              ? MatchEngine.tradeRate(s, s.active, offered)
              : 1;
          final receipt = widget.kind == _TradeKind.bank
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

  @override
  void didUpdateWidget(covariant _TradeComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.kind != widget.kind && widget.kind == _TradeKind.bank) {
      final s = widget.state;
      if ((s.current.stores[give] ?? 0) <
          MatchEngine.tradeRate(s, s.active, give)) {
        final payable = Resource.values.where(
          (good) =>
              (s.current.stores[good] ?? 0) >=
              MatchEngine.tradeRate(s, s.active, good),
        );
        if (payable.isNotEmpty) {
          give = payable.first;
          if (give == take) {
            take = Resource.values.firstWhere((good) => good != give);
          }
        }
      }
      bankTimes = 1;
    }
  }

  @override
  void initState() {
    super.initState();
    final trade = widget.counter;
    final s = widget.state;
    target = trade?.proposer ?? widget.initialTarget ?? -1;
    give = trade?.want ?? Resource.wood;
    take = trade?.give ?? Resource.wool;
    giveCount = trade?.wantCount ?? 1;
    takeCount = trade?.giveCount ?? 1;
    extraGive = Map.of(trade?.wants ?? {})..remove(give);
    extraTake = Map.of(trade?.gives ?? {})..remove(take);
    if (trade == null) {
      final payable = Resource.values.where(
        (good) =>
            (s.current.stores[good] ?? 0) >=
            (widget.kind == _TradeKind.bank
                ? MatchEngine.tradeRate(s, s.active, good)
                : 1),
      );
      if (payable.isNotEmpty) give = payable.first;
      _selectUsefulExchange();
      give = widget.initialGive ?? give;
      if (give == take) {
        take = Resource.values.firstWhere((good) => good != give);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final bank = widget.kind == _TradeKind.bank;
    final rate = MatchEngine.tradeRate(s, s.active, give);
    final receipt = MatchEngine.bankTradeReceipt(s, take);
    final required = bank ? rate * bankTimes : giveCount;
    final available = s.current.stores[give] ?? 0;
    final bankAvailable = s.bank[take] ?? 0;
    final gives = {...extraGive, if (giveCount > 0) give: giveCount};
    final wants = {...extraTake, if (takeCount > 0) take: takeCount};
    final valid =
        (bank ||
            (canPayTrade(s.current.stores, gives) &&
                gives.keys.every((g) => !wants.containsKey(g)))) &&
        give != take &&
        available >= required &&
        (!bank || bankAvailable >= receipt * bankTimes) &&
        (bank || (giveCount > 0 && takeCount > 0 && target != s.active));
    Widget seatMarker(int seat) =>
        Icon(Icons.circle, color: seatColors[seat], size: 12);

    Widget recipientLabel(int seat) => Row(
      children: [
        seatMarker(seat),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'To ${s.players[seat].id}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );

    final title = switch (true) {
      _ when bank => 'Bank exchange',
      _ => widget.counter == null ? 'Standing offer' : 'Counteroffer',
    };
    final viewport = MediaQuery.sizeOf(context);
    final compactLandscape =
        viewport.width < 900 && viewport.width > viewport.height;
    return Scaffold(
      appBar: switch (true) {
        _ when MediaQuery.sizeOf(context).width < 900 => null,
        _ => AppBar(
          toolbarHeight: widget.onKindSelected == null ? 48 : 40,
          title: Text(title),
          leading: IconButton(
            key: ValueKey('trade-close'),
            tooltip: 'Close trade',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close),
          ),
        ),
      },
      body: ListView(
        padding: compactLandscape
            ? const EdgeInsets.fromLTRB(10, 3, 10, 4)
            : const EdgeInsets.fromLTRB(16, 8, 16, 12),
        children: [
          if (compactLandscape)
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                if (widget.onKindSelected != null)
                  SizedBox(
                    width: 190,
                    child: SegmentedButton<_TradeKind>(
                      segments: [
                        ButtonSegment(
                          value: _TradeKind.player,
                          label: Semantics(
                            identifier: 'trade-kind-player',
                            child: const Text(
                              'Player',
                              key: ValueKey('trade-kind-player'),
                            ),
                          ),
                        ),
                        ButtonSegment(
                          value: _TradeKind.bank,
                          label: Semantics(
                            identifier: 'trade-kind-bank',
                            child: const Text(
                              'Bank',
                              key: ValueKey('trade-kind-bank'),
                            ),
                          ),
                        ),
                      ],
                      selected: {widget.kind},
                      onSelectionChanged: (values) =>
                          widget.onKindSelected!(values.first),
                      showSelectedIcon: false,
                      style: const ButtonStyle(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
                IconButton(
                  key: ValueKey('trade-close'),
                  tooltip: 'Close trade',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close, size: 19),
                ),
              ],
            )
          else if (viewport.width < 900)
            CompactPageHeader(
              title: title,
              backId: 'trade-close',
              backTooltip: 'Close trade',
              onBack: () => Navigator.pop(context),
            ),
          if (compactLandscape && widget.onKindSelected != null)
            SizedBox(
              height: 40,
              child: switch (true) {
                _ when bank => Row(
                  children: [
                    const Expanded(
                      child: Text('Exchanges', style: TextStyle(fontSize: 12)),
                    ),
                    IconButton(
                      key: const ValueKey('bank-bundles-minus'),
                      tooltip: 'Fewer exchanges',
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        if (bankTimes > 1) setState(() => bankTimes--);
                      },
                      icon: const Icon(Icons.remove_circle_outline, size: 20),
                    ),
                    Text(
                      '$bankTimes',
                      key: const ValueKey('bank-bundle-count'),
                    ),
                    IconButton(
                      key: const ValueKey('bank-bundles-plus'),
                      tooltip: 'More exchanges',
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        if (bankTimes < 99 &&
                            available >= rate * (bankTimes + 1) &&
                            bankAvailable >= receipt * (bankTimes + 1)) {
                          setState(() => bankTimes++);
                        } else {
                          widget.onBlocked(
                            context,
                            'No more exchanges are available for these goods.',
                          );
                        }
                      },
                      icon: const Icon(Icons.add_circle_outline, size: 20),
                    ),
                  ],
                ),
                _ => Row(
                  children: [
                    const Text('Offer to', style: TextStyle(fontSize: 12)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButton<int>(
                        key: const ValueKey('offer-target-selector'),
                        value: target,
                        isExpanded: true,
                        underline: const SizedBox.shrink(),
                        items: [
                          const DropdownMenuItem(
                            value: -1,
                            child: Text('Everyone'),
                          ),
                          for (var i = 0; i < s.players.length; i++)
                            if (i != s.active)
                              DropdownMenuItem(
                                value: i,
                                child: recipientLabel(i),
                              ),
                        ],
                        onChanged: (seat) {
                          if (seat != null) setState(() => target = seat);
                        },
                      ),
                    ),
                  ],
                ),
              },
            ),
          if (widget.onKindSelected != null && !compactLandscape) ...[
            Row(
              children: [
                Expanded(
                  child: SegmentedButton<_TradeKind>(
                    segments: [
                      ButtonSegment(
                        value: _TradeKind.player,
                        label: Semantics(
                          identifier: 'trade-kind-player',
                          child: const Text(
                            'Player',
                            key: ValueKey('trade-kind-player'),
                          ),
                        ),
                      ),
                      ButtonSegment(
                        value: _TradeKind.bank,
                        label: Semantics(
                          identifier: 'trade-kind-bank',
                          child: const Text(
                            'Bank',
                            key: ValueKey('trade-kind-bank'),
                          ),
                        ),
                      ),
                    ],
                    selected: {widget.kind},
                    onSelectionChanged: (values) =>
                        widget.onKindSelected!(values.first),
                    showSelectedIcon: false,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Visibility(
                    visible: !bank,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: DropdownButton<int>(
                      key: const ValueKey('offer-target-selector'),
                      value: target,
                      isExpanded: true,
                      underline: const SizedBox.shrink(),
                      selectedItemBuilder: (_) => [
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: Text('To everyone'),
                        ),
                        for (var i = 0; i < s.players.length; i++)
                          if (i != s.active)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: recipientLabel(i),
                            ),
                      ],
                      items: [
                        const DropdownMenuItem(
                          key: ValueKey('offer-target-everyone'),
                          value: -1,
                          child: Text('To everyone'),
                        ),
                        for (var i = 0; i < s.players.length; i++)
                          if (i != s.active)
                            DropdownMenuItem(
                              value: i,
                              child: recipientLabel(i),
                            ),
                      ],
                      onChanged: (seat) {
                        if (seat != null) setState(() => target = seat);
                      },
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ] else if (widget.onKindSelected == null) ...[
            Text(
              switch (true) {
                _ when bank =>
                  'Rate $rate:$receipt · Bank stock: $bankAvailable',
                _ =>
                  target == -1
                      ? 'Everyone can accept. Private hands stay hidden.'
                      : 'Only ${s.players[target].id} can accept. Private hands stay hidden.',
              },
              style: TextStyle(
                fontSize: 12,
                color: gameColor(context, const Color(0xffabbfc2)),
              ),
            ),
            const SizedBox(height: 11),
            if (!bank && widget.counter == null) ...[
              Text(
                'OFFER TO',
                style: TextStyle(
                  color: gameColor(context, const Color(0xffe5c183)),
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.3,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 7,
                runSpacing: 5,
                children: [
                  ChoiceChip(
                    key: const ValueKey('offer-target-everyone'),
                    showCheckmark: false,
                    selected: target == -1,
                    label: const Text('Everyone'),
                    onSelected: (_) => setState(() => target = -1),
                  ),
                  for (var i = 0; i < s.players.length; i++)
                    if (i != s.active)
                      ChoiceChip(
                        key: ValueKey('offer-target-$i'),
                        showCheckmark: false,
                        selected: target == i,
                        label: Text(s.players[i].id),
                        avatar: seatMarker(i),
                        onSelected: (_) => setState(() => target = i),
                      ),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ],
          if (widget.onKindSelected != null && !compactLandscape)
            SizedBox(
              height: 20,
              child: Text(
                bank
                    ? 'Rate $rate:$receipt · Bank stock: $bankAvailable'
                    : 'Tap + to add goods. Tap − to take one back.',
                key: const ValueKey('trade-summary-stable'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: gameColor(context, const Color(0xffabbfc2)),
                ),
              ),
            ),
          if (widget.onKindSelected != null && !compactLandscape)
            Visibility(
              visible: bank,
              maintainState: true,
              maintainAnimation: true,
              maintainSize: true,
              child: Padding(
                padding: EdgeInsets.zero,
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Exchanges',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('bank-bundles-minus'),
                      tooltip: 'Fewer exchanges',
                      onPressed: () {
                        if (bankTimes > 1) setState(() => bankTimes--);
                      },
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text(
                      '$bankTimes',
                      key: const ValueKey('bank-bundle-count'),
                    ),
                    IconButton(
                      key: const ValueKey('bank-bundles-plus'),
                      tooltip: 'More exchanges',
                      onPressed: () {
                        if (bankTimes < 99 &&
                            available >= rate * (bankTimes + 1) &&
                            bankAvailable >= receipt * (bankTimes + 1)) {
                          setState(() => bankTimes++);
                        } else {
                          widget.onBlocked(
                            context,
                            'No more exchanges are available for these goods.',
                          );
                        }
                      },
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
              ),
            ),
          LayoutBuilder(
            builder: (context, constraints) {
              void updateBundle(Map<Resource, int> next, bool giving) {
                setState(() {
                  final primary = giving ? give : take;
                  final extras = giving ? extraGive : extraTake;
                  final replacement = next.containsKey(primary) || next.isEmpty
                      ? primary
                      : next.keys.first;
                  extras
                    ..clear()
                    ..addAll(next)
                    ..remove(replacement);
                  if (giving) {
                    give = replacement;
                    giveCount = next[replacement] ?? 0;
                  } else {
                    take = replacement;
                    takeCount = next[replacement] ?? 0;
                  }
                });
              }

              return TradePicker(
                holdings: s.current.stores,
                gives: bank ? {give: required} : gives,
                wants: bank ? {take: receipt * bankTimes} : wants,
                bank: bank,
                rates: {
                  for (final good in Resource.values)
                    good: MatchEngine.tradeRate(s, s.active, good),
                },
                receipts: {
                  for (final good in Resource.values)
                    good: MatchEngine.bankTradeReceipt(s, good),
                },
                onChange: (good, giving, delta) {
                  if (bank) {
                    setState(() {
                      if (giving) {
                        give = good;
                      } else {
                        take = good;
                      }
                      bankTimes = 1;
                    });
                    return;
                  }
                  final next = Map<Resource, int>.of(giving ? gives : wants);
                  final count = (next[good] ?? 0) + delta;
                  if (count <= 0) {
                    next.remove(good);
                  } else if (count <= 99) {
                    next[good] = count;
                  } else {
                    widget.onBlocked(
                      context,
                      'You can select up to 99 of each good.',
                    );
                    return;
                  }
                  updateBundle(next, giving);
                },
              );
            },
          ),
          const SizedBox(height: 8),
          if (!valid)
            Text(switch (true) {
              _ when !bank && (gives.isEmpty || wants.isEmpty) =>
                'Add goods in both the Give and Get columns.',
              _ => switch (true) {
                _ when give == take => 'Choose different goods.',
                _ => switch (true) {
                  _ when available < required => 'Insufficient goods to offer.',
                  _ =>
                    bank && bankAvailable < receipt * bankTimes
                        ? 'Bank stock is too low.'
                        : 'Check the trade terms.',
                },
              },
            }, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: switch (true) {
          _ when compactLandscape => const EdgeInsets.fromLTRB(8, 2, 8, 4),
          _ =>
            widget.onKindSelected == null
                ? const EdgeInsets.all(16)
                : const EdgeInsets.fromLTRB(12, 4, 12, 8),
        },
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SizedBox(
              width: double.infinity,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    key: const ValueKey('trade-offer-preview'),
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    children: [
                      ResourceLabel(
                        switch (true) {
                          _ when bank => 'Give $required ${give.displayName}',
                          _ =>
                            'Give ${gives.isEmpty ? "…" : tradeBundleText(gives)}',
                        },
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Icon(Icons.arrow_forward_rounded, size: 16),
                      ResourceLabel(
                        switch (true) {
                          _ when bank =>
                            'Get ${receipt * bankTimes} ${take.displayName}',
                          _ =>
                            'Get ${wants.isEmpty ? "…" : tradeBundleText(wants)}',
                        },
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Semantics(
                    identifier: 'trade-submit',
                    child: FilledButton(
                      key: ValueKey('trade-submit'),
                      onPressed: () {
                        final reason = widget.blockReason();
                        if (reason != null || !valid) {
                          widget.onBlocked(
                            context,
                            reason ??
                                (bank
                                    ? 'Choose different goods that you and the bank can afford.'
                                    : 'Choose different goods to give and receive, and check your supply.'),
                          );
                          return;
                        }
                        Navigator.of(context).pop<MatchEvent>(
                          bank
                              ? BankExchange(give, take, times: bankTimes)
                              : ProposeTrade(
                                  target,
                                  give,
                                  giveCount,
                                  take,
                                  takeCount,
                                  counterOf: widget.counter?.id,
                                  counterActor: widget.counter?.target == -1
                                      ? s.active
                                      : null,
                                  giveBundle: gives,
                                  wantBundle: wants,
                                ),
                        );
                      },
                      child: Text(switch (true) {
                        _ when bank => 'Exchange',
                        _ =>
                          widget.counter == null
                              ? 'Send offer'
                              : 'Send counter',
                      }),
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
}
