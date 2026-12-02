import 'resource_label.dart';

import 'package:flutter/material.dart';

import 'game_colors.dart';

import '../engine/board.dart';
import '../engine/match.dart';
import 'trade_feedback.dart';

/// Outgoing and incoming offers live in one mobile-first trade stack.
class TradeMarket extends StatelessWidget {
  const TradeMarket({
    super.key,
    required this.state,
    required this.onBank,
    required this.onOffer,
    required this.onCounter,
    required this.onEvent,
    required this.viewerSeat,
    this.allowOffers = true,
    this.onBlocked,
    this.allowCounters = true,
    this.privateOpponentHands = false,
    this.computerSeats = const <int>{},
    this.onlyIncomingOfferId,
    this.hiddenIncomingOfferId,
  });

  final MatchState state;
  final bool allowOffers;
  final void Function(BuildContext, String)? onBlocked;
  final bool allowCounters;

  /// Rivals are redacted in online views; only the host may check their stock.
  final bool privateOpponentHands;
  final Set<int> computerSeats;
  final VoidCallback onBank, onOffer;
  final ValueChanged<TradeProposal> onCounter;
  final ValueChanged<MatchEvent> onEvent;
  final int viewerSeat;

  /// In the notification dialog, show just this offer and its response actions.
  /// The Trade tab still shows all pending offers.
  final int? onlyIncomingOfferId;

  /// This offer is already shown in the incoming-trade dialog.
  final int? hiddenIncomingOfferId;

  static const ink = Color(0xff172b33);
  static const border = Color(0xff37515a);
  static const gold = Color(0xffe5c183);

  @override
  Widget build(BuildContext context) {
    final isCurrentPlayerTurn =
        state.tactical == null &&
        state.phase == MatchPhase.actions &&
        state.active == viewerSeat;
    final ownTurn = allowOffers && isCurrentPlayerTurn;
    final hasOutgoing = state.offers.any((o) => o.proposer == viewerSeat);
    final incoming = state.offers
        .where(
          (o) =>
              o.canRespond(viewerSeat) &&
              o.id != hiddenIncomingOfferId &&
              (onlyIncomingOfferId == null || o.id == onlyIncomingOfferId),
        )
        .toList();
    final outgoing = onlyIncomingOfferId == null
        ? state.offers.where((o) => o.proposer == viewerSeat).toList()
        : <TradeProposal>[];
    final botsConsidering = outgoing.any(
      (offer) => computerSeats.any(offer.canRespond),
    );
    final history = onlyIncomingOfferId == null
        ? recentTradeFeedback(state, viewer: viewerSeat)
        : <({String message, bool accepted})>[];
    final compactLandscape =
        MediaQuery.sizeOf(context).width < 900 &&
        MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Primary actions must stay on the first visible row even in
        // 320px-high landscape and with large accessibility text.
        // On compact screens an out-of-turn recipient only needs to
        // respond. Omit two disabled trade buttons so the reply actions
        // are not pushed underneath the fixed inventory tray.
        if (onlyIncomingOfferId == null &&
            (allowOffers || !compactLandscape || incoming.isEmpty))
          Row(
            children: [
              Expanded(
                child: Semantics(
                  identifier: 'create-player-offer',
                  child: FilledButton(
                    key: const ValueKey('create-player-offer'),
                    onPressed: onOffer,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      backgroundColor: gameColor(context, gold),
                      foregroundColor: gameColor(
                        context,
                        const Color(0xff1c2830),
                      ),
                    ),
                    child: Text(
                      'Player trade',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  identifier: 'create-bank-trade',
                  child: OutlinedButton(
                    key: ValueKey('create-bank-trade'),
                    onPressed: onBank,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    child: Text(
                      'Bank trade',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ],
          ),
        if (!compactLandscape &&
            ownTurn &&
            incoming.isEmpty &&
            outgoing.isEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'Bots consider offers immediately. Players can accept or counter offers.',
            style: TextStyle(
              color: gameColor(context, const Color(0xffacc4c9)),
              fontSize: 12,
            ),
          ),
        ],
        if (hasOutgoing && onlyIncomingOfferId == null)
          Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              botsConsidering
                  ? 'Thinking about your offer…'
                  : 'Your offer is awaiting a reply.',
              style: TextStyle(color: gameColor(context, gold), fontSize: 12),
            ),
          ),
        if (incoming.isNotEmpty) ...[
          const SizedBox(height: 9),
          _heading(
            context,
            'NEEDS YOUR ANSWER',
            Icons.mark_email_unread_outlined,
          ),
          for (final offer in incoming)
            _offerCard(
              context,
              offer,
              incoming: true,
              enabled:
                  state.phase == MatchPhase.actions &&
                  state.tactical == null &&
                  (isCurrentPlayerTurn || offer.proposer == state.active),
            ),
        ],
        if (outgoing.isNotEmpty) ...[
          const SizedBox(height: 9),
          _heading(
            context,
            botsConsidering ? 'CONSIDERING YOUR OFFER' : 'YOUR PENDING OFFER',
            Icons.schedule_outlined,
          ),
          for (final offer in outgoing)
            _offerCard(context, offer, incoming: false, enabled: ownTurn),
        ],
        if (history.isNotEmpty) ...[
          SizedBox(height: compactLandscape ? 7 : 14),
          Container(
            key: const ValueKey('trade-result'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: gameColor(context, ink),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: gameColor(context, border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _heading(context, 'RECENT TRADES', Icons.history),
                for (final (index, entry) in history.indexed) ...[
                  if (index > 0) const Divider(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        entry.accepted
                            ? Icons.check_circle_outline
                            : Icons.cancel_outlined,
                        size: 17,
                        color: gameColor(
                          context,
                          entry.accepted ? const Color(0xff6de0ae) : gold,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          entry.message,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
        if (onlyIncomingOfferId == null &&
            incoming.isEmpty &&
            outgoing.isEmpty) ...[
          SizedBox(height: compactLandscape ? 6 : 16),
          if (compactLandscape)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Text(
                'No active offers. Choose Player trade or Bank trade above.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: gameColor(context, const Color(0xffadc4c6)),
                  fontSize: 12,
                ),
              ),
            )
          else
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: gameColor(context, ink),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: gameColor(context, border)),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.local_post_office_outlined,
                    color: gameColor(context, gold),
                    size: 26,
                  ),
                  SizedBox(height: 6),
                  Text(
                    'No offers on the table',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 3),
                  Text(
                    'Offer a trade. Goods change hands only if it is accepted.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: gameColor(context, const Color(0xffadc4c6)),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _heading(BuildContext context, String label, IconData icon) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Row(
      children: [
        Icon(icon, size: 15, color: gameColor(context, gold)),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: gameColor(context, gold),
            letterSpacing: 1.2,
            fontSize: 10,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );

  Widget _offerCard(
    BuildContext context,
    TradeProposal offer, {
    required bool incoming,
    required bool enabled,
  }) {
    final counterAvailable =
        enabled &&
        allowCounters &&
        !state.offers.any((o) => o.proposer == viewerSeat);
    final canAccept =
        enabled &&
        canPayTrade(state.players[viewerSeat].stores, offer.wants) &&
        (privateOpponentHands ||
            canPayTrade(state.players[offer.proposer].stores, offer.gives));
    return Card(
      key: ValueKey('trade-offer-${offer.id}'),
      margin: const EdgeInsets.only(bottom: 9),
      color: gameColor(context, ink),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(17),
        side: BorderSide(
          color: incoming
              ? gameColor(context, gold).withValues(alpha: .7)
              : gameColor(context, border),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  incoming
                      ? Icons.markunread_mailbox_outlined
                      : Icons.outbox_outlined,
                  size: 17,
                  color: gameColor(context, gold),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    switch (true) {
                      _ when incoming =>
                        'From ${state.players[offer.proposer].id}',
                      _ =>
                        offer.target == -1
                            ? 'To everyone · first acceptance wins'
                            : 'To ${state.players[offer.target].id}',
                    },
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                ),
                if (offer.isCounter)
                  Text(
                    'COUNTER',
                    style: TextStyle(
                      fontSize: 9,
                      color: gameColor(context, gold),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: _goods(
                    context,
                    incoming ? 'YOU RECEIVE' : 'YOU GIVE',
                    offer.gives,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Icon(
                    Icons.swap_horiz_rounded,
                    color: gameColor(context, gold),
                    size: 23,
                  ),
                ),
                Expanded(
                  child: _goods(
                    context,
                    incoming ? 'YOU GIVE' : 'YOU GET',
                    offer.wants,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            if (incoming)
              Wrap(
                spacing: 7,
                runSpacing: 5,
                children: [
                  OutlinedButton(
                    key: ValueKey('decline-offer-${offer.id}'),
                    onPressed: () {
                      if (enabled) {
                        onEvent(
                          RespondTrade(viewerSeat, false, offerId: offer.id),
                        );
                      } else {
                        onBlocked?.call(
                          context,
                          'This offer is no longer available.',
                        );
                      }
                    },
                    child: Text('Decline'),
                  ),
                  OutlinedButton(
                    key: ValueKey('counter-offer-${offer.id}'),
                    onPressed: () {
                      if (counterAvailable) {
                        onCounter(offer);
                      } else {
                        onBlocked?.call(
                          context,
                          'You cannot counter this offer right now.',
                        );
                      }
                    },
                    child: Text('Counter'),
                  ),
                  FilledButton(
                    key: ValueKey('accept-offer-${offer.id}'),
                    onPressed: () {
                      if (canAccept) {
                        onEvent(
                          RespondTrade(viewerSeat, true, offerId: offer.id),
                        );
                      } else {
                        onBlocked?.call(
                          context,
                          enabled
                              ? 'There are not enough goods to complete this trade.'
                              : 'This offer is no longer available.',
                        );
                      }
                    },
                    child: Text('Accept'),
                  ),
                ],
              )
            else ...[
              Text(
                'Your goods stay available until this trade is accepted.',
                style: TextStyle(
                  color: gameColor(context, const Color(0xffb7c9ce)),
                  fontSize: 11,
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: ValueKey('withdraw-offer-${offer.id}'),
                  onPressed: () {
                    if (enabled) {
                      onEvent(WithdrawTrade(offer.id));
                    } else {
                      onBlocked?.call(
                        context,
                        'You cannot withdraw this offer right now.',
                      );
                    }
                  },
                  icon: const Icon(Icons.undo, size: 17),
                  label: Text('Withdraw'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _goods(BuildContext context, String label, Map<Resource, int> goods) =>
      Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          color: gameColor(context, const Color(0xff223b41)),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                color: gameColor(context, const Color(0xffadbdc1)),
                fontWeight: FontWeight.w700,
                letterSpacing: .6,
                fontSize: 9,
              ),
            ),
            const SizedBox(height: 6),
            ResourceLabel(
              tradeBundleText(goods),
              adaptive: true,
              style: TextStyle(
                color: gameColor(context, Colors.white),
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
          ],
        ),
      );
}
