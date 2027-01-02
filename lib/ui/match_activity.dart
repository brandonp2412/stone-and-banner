import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'game_colors.dart';

import '../engine/board.dart';
import 'labels.dart';
import '../engine/match.dart';
import '../engine/cards.dart';
import '../engine/bot_emotes.dart';
import 'trade_feedback.dart';
import 'emote_icon.dart';
import '../engine/emotes.dart';

/// Presentation-only feedback: every cue is derived from a committed event.
/// No animation enters the reducer, replay, random seed, or network protocol.
class MatchActivity extends StatefulWidget {
  const MatchActivity({
    super.key,
    required this.state,
    required this.viewerSeat,
    this.computerSeats = const <int>{},
    this.targetSeat,
    this.emotesOnly = false,
    this.showEmotes = true,
    this.showActivity = true,
    this.fastForwardingBots = false,
    this.emote,
    this.emoteSerial = 0,
    this.emoteSeat,
    this.networkEmotes = false,
    this.emoteLog = const [],
    this.toastAnchor,
    this.toastColumn,
    this.toastColor,
  });

  final MatchState state;
  final int viewerSeat;
  final Set<int> computerSeats;
  final int? targetSeat;
  final bool emotesOnly, showEmotes, showActivity, fastForwardingBots;
  final String? emote;
  final int emoteSerial;
  final int? emoteSeat;
  final bool networkEmotes;

  /// Room reactions, so several announced at once each show.
  final List<EmoteEvent> emoteLog;

  /// Where a reaction toast hangs: below the reacting player's card. Without
  /// it, reactions show in the one shared notice.
  final LayerLink Function(int seat)? toastAnchor;

  /// Toasts in the same column of player cards replace each other.
  final int Function(int seat)? toastColumn;

  /// The reacting player's colour, for the toast's outline.
  final Color Function(int seat)? toastColor;

  @override
  State<MatchActivity> createState() => _MatchActivityState();
}

class _ActivityCue {
  const _ActivityCue({
    required this.index,
    required this.emoji,
    required this.title,
    required this.detail,
    required this.color,
    required this.seat,
    this.isEmote = false,
  });

  final int index, seat;
  final bool isEmote;
  final String emoji, title, detail;
  final Color color;
}

class _MatchActivityState extends State<MatchActivity> {
  _ActivityCue? _cue;
  Timer? _dismiss;
  final _toasts = <int, ({_ActivityCue? cue, int seat})>{};
  final _toastTimers = <int, Timer>{};
  bool get _usesToasts =>
      widget.toastAnchor != null &&
      widget.targetSeat == null &&
      !widget.emotesOnly;
  Timer? _reply;
  void _scheduleBotEmote(BotEmote? reaction, {bool replace = false}) {
    if (replace) _reply?.cancel();
    if (reaction == null || (_reply?.isActive ?? false)) return;
    _reply = Timer(reaction.delay, () {
      if (mounted && widget.showEmotes && !widget.fastForwardingBots) {
        _showEmote(reaction.emoji, reaction.seat);
      }
    });
  }

  void _showEmote(String emoji, int seat) {
    if (seat < 0 || seat >= widget.state.players.length) return;
    if (widget.targetSeat != null && widget.targetSeat != seat) return;
    if (_usesToasts) {
      final column = widget.toastColumn?.call(seat) ?? seat;
      _toastTimers[column]?.cancel();
      setState(
        () => _toasts[column] = (
          seat: seat,
          cue: _ActivityCue(
            index: -DateTime.now().microsecondsSinceEpoch,
            emoji: emoji,
            title: widget.state.players[seat].id,
            seat: seat,
            isEmote: true,
            detail: '',
            color: gameColor(context, const Color(0xff67dbbf)),
          ),
        ),
      );
      _toastTimers[column] = Timer(const Duration(seconds: 3), () {
        if (mounted) {
          setState(() => _toasts[column] = (seat: seat, cue: null));
        }
      });
      return;
    }
    _dismiss?.cancel();
    setState(
      () => _cue = _ActivityCue(
        index: -DateTime.now().microsecondsSinceEpoch,
        emoji: emoji,
        title: widget.state.players[seat].id,
        seat: seat,
        isEmote: true,
        detail: '',
        color: gameColor(context, const Color(0xff67dbbf)),
      ),
    );
    _dismiss = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _cue = null);
    });
  }

  @override
  void didUpdateWidget(covariant MatchActivity oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.showEmotes &&
        widget.emoteSerial != oldWidget.emoteSerial &&
        widget.emote != null) {
      _reply?.cancel();
      final fresh = [
        for (final e in widget.emoteLog)
          if (e.serial > oldWidget.emoteSerial &&
              e.serial <= widget.emoteSerial)
            e,
      ];
      if (widget.networkEmotes && fresh.isNotEmpty) {
        for (final e in fresh) {
          _showEmote(e.emoji, e.seat);
        }
      } else {
        _showEmote(widget.emote!, widget.emoteSeat ?? widget.viewerSeat);
      }
      if (!widget.networkEmotes &&
          widget.emoteSeat == null &&
          widget.targetSeat == null) {
        _scheduleBotEmote(
          BotEmotes.reply(
            widget.state.board.seed,
            widget.computerSeats,
            widget.viewerSeat,
            widget.emote!,
            widget.emoteSerial,
          ),
          replace: true,
        );
      }
    }
    if (widget.fastForwardingBots && _cue?.isEmote == false) {
      _dismiss?.cancel();
      _cue = null;
    }
    if (widget.emotesOnly ||
        !widget.showActivity ||
        widget.fastForwardingBots) {
      return;
    }
    final state = widget.state;
    if (state.events.length <= oldWidget.state.events.length) return;
    final event = state.events.last;
    final actor = switch (true) {
      _ when event is DiscardResources => event.player,
      _ => switch (true) {
        _ when event is RespondTactical => event.player,
        _ => switch (true) {
          _ when event is RespondTrade => event.player,
          _ => switch (true) {
            _ when event is ProposeTrade && event.counterActor != null =>
              event.counterActor!,
            _ => event is RollDice ? state.active : oldWidget.state.active,
          },
        },
      },
    };
    final responseProposal = event is RespondTrade
        ? proposalForResponse(state, event)
        : null;
    final humanTradeResponse =
        responseProposal != null &&
        tradeProposerForEvent(state, state.events.indexOf(responseProposal)) ==
            widget.viewerSeat;
    if (oldWidget.fastForwardingBots &&
        widget.computerSeats.contains(actor) &&
        !humanTradeResponse) {
      return;
    }
    if (!widget.networkEmotes &&
        widget.showEmotes &&
        widget.targetSeat == null) {
      final reaction = BotEmotes.action(
        oldWidget.state,
        state,
        widget.computerSeats,
      );
      _scheduleBotEmote(reaction);
    }
    final cue = _describe(state, event, actor, oldWidget.state);
    if (cue == null ||
        (widget.targetSeat != null && cue.seat != widget.targetSeat)) {
      return;
    }
    _dismiss?.cancel();
    setState(() => _cue = cue);
    _dismiss = Timer(
      Duration(
        milliseconds: switch (true) {
          _ when event is RespondTrade && event.accept => 8000,
          _ => event is ProposeTrade || event is RespondTrade ? 5000 : 2200,
        },
      ),
      () {
        if (mounted) setState(() => _cue = null);
      },
    );
  }

  _ActivityCue? _describe(
    MatchState state,
    MatchEvent event,
    int actor,
    MatchState previous,
  ) {
    final index = state.events.length;
    final isAi = widget.computerSeats.contains(actor);
    final player = state.players[actor].id;
    final prefix = isAi ? player : player;
    const gold = Color(0xffeac587);
    const teal = Color(0xff67dbbf);
    const coral = Color(0xffffa28e);
    const blue = Color(0xffa7c8ff);
    const violet = Color(0xffd1b2f5);

    _ActivityCue cue(
      String emoji,
      String title,
      String detail, {
      Color color = gold,
    }) => _ActivityCue(
      index: index,
      seat: actor,
      emoji: emoji,
      title: title,
      detail: detail,
      color: color,
    );

    switch (event) {
      case DiscardResources():
        if (event.player == widget.viewerSeat) return null;
        final name = state.players[event.player].id;
        final jokes = [
          '$name just paid the bandit tax. Embarrassing.',
          '$name got mugged by basic arithmetic.',
          '$name donated to the Bad Decisions Fund.',
          '$name’s pockets have officially surrendered.',
        ];
        return cue(
          '📦',
          jokes[index % jokes.length],
          '${event.goods.values.fold<int>(0, (a, b) => a + b)} resources gone. Absolutely tragic.',
          color: blue,
        );
      // Ordinary moves already animate on the board; no duplicate pop-up.
      case RollDice():
        final newlyRelieved = state.reliefUsed.difference(previous.reliefUsed);
        if (newlyRelieved.contains(widget.viewerSeat)) {
          return cue(
            '🌾',
            'Catch-up aid: +1 resource',
            'A dry-roll safety net for players behind on points',
            color: teal,
          );
        }
        return null;
      case PlaceVillage():
        if (previous.phase == MatchPhase.setupVillage &&
            previous.setupStep >= previous.players.length &&
            actor == widget.viewerSeat) {
          final earned = <String>[];
          for (final good in Resource.values) {
            final amount =
                (state.players[actor].stores[good] ?? 0) -
                (previous.players[actor].stores[good] ?? 0);
            if (amount > 0) earned.add('$amount ${good.displayName}');
          }
          if (earned.isNotEmpty) {
            return cue(
              '🌾',
              'Starting town harvest',
              earned.join(', '),
              color: teal,
            );
          }
        }
        return null;
      case PlaceRoad():
      case UpgradeSite():
      case DevelopTown():
      case FortifyTown():
      case RecruitGuard():
      case ActivateGuard():
      case PromoteGuard():
      case MoveGuard():
        return null;
      case MoveBandit():
        // Bandit movement and theft are already animated on the board; only
        // a Guard stopping the theft by itself needs saying.
        for (final MapEntry(key: vertex, value: guard)
            in state.guards.entries) {
          if (guard.blocks >
              (previous.guards[vertex]?.blocks ?? guard.blocks)) {
            final left = guard.autoBlocksLeft;
            return cue(
              '🛡️',
              "${state.players[guard.owner].id}'s Guard blocks a theft",
              switch (left) {
                0 => 'Its next block will exhaust it',
                1 => 'It blocks 1 more by itself',
                _ => 'It blocks $left more by itself',
              },
              color: teal,
            );
          }
        }
        return null;
      case RespondTactical():
        if (event.choice == TacticalChoice.intercept) {
          return cue(
            '🛡️',
            '$prefix blocks a theft',
            'Guard to the rescue',
            color: teal,
          );
        }
        if (event.choice == TacticalChoice.counter) {
          return cue(
            '🃏',
            '$prefix plays a counter',
            'Nice try!',
            color: violet,
          );
        }
        if (event.choice == TacticalChoice.retreat) {
          return cue(
            '🛡️',
            '$prefix falls back',
            'A pushed Guard picks its ground',
            color: blue,
          );
        }
        if (event.choice == TacticalChoice.aid) {
          return cue(
            '🤝',
            '$prefix sends reinforcements',
            'Every defender counts',
            color: teal,
          );
        }
        return cue(
          '🎭',
          '$prefix makes a choice',
          'The story continues',
          color: blue,
        );
      case TimeoutTactical():
        return cue(
          '⌛',
          'Response window closes',
          'The realm moves on',
          color: coral,
        );
      case ResolveInvasion():
        return cue('🔥', 'Raider assault!', state.lastInvasion, color: coral);
      case BankExchange():
        return cue(
          '🪙',
          '$prefix visits the market',
          'A trade with the bank',
          color: gold,
        );
      case ProposeTrade():
        // The incoming-trade dialog already announces computer proposals.
        if (isAi) return null;
        if (actor != widget.viewerSeat &&
            event.target != -1 &&
            event.target != widget.viewerSeat) {
          return null;
        }
        return cue(
          '🤝',
          '$prefix sends an offer',
          '${tradeBundleText(event.gives)} for ${event.wantsText}',
          color: violet,
        );
      case RespondTrade():
        final message = tradeFeedbackForResponse(
          state,
          event,
          viewer: widget.viewerSeat,
        );
        if (message == null) return null;
        final offer = proposalForResponse(state, event);
        final offeredByViewer =
            offer != null &&
            tradeProposerForEvent(state, state.events.indexOf(offer)) ==
                widget.viewerSeat;
        return cue(
          event.accept ? '🎉' : '📨',
          switch (true) {
            _ when event.accept =>
              offeredByViewer ? 'YOUR TRADE WAS ACCEPTED!' : 'TRADE ACCEPTED!',
            _ => 'Offer declined',
          },
          message,
          color: event.accept ? teal : coral,
        );
      case WithdrawTrade():
        return cue('📦', '$prefix withdraws an offer', '', color: violet);
      case PlayStrategyCard():
        final playedHand = previous.players[actor].cards;
        final card = event.handIndex >= 0 && event.handIndex < playedHand.length
            ? playedHand[event.handIndex].definition
            : null;
        if (state.cardDeckVersion >= 3) {
          final target =
              event.target ??
              (card?.power == CardPower.exhaust ||
                      card?.power == CardPower.turncoat
                  ? previous.guards[event.vertex]?.owner
                  : null);
          final rival = target == null ? null : state.players[target].id;
          final pending = state.tactical?.card != null;
          final detail = switch (card?.power) {
            CardPower.exhaust =>
              pending
                  ? '$rival gets a chance to keep their Guard on duty.'
                  : '$rival sends a Guard home early.',
            CardPower.seizeGood =>
              pending
                  ? '$rival gets a chance to object.'
                  : '$rival hands over one good under protest.',
            CardPower.sabotageRoad => 'Road sabotage targets $rival.',
            CardPower.razeVillage => 'Village raid targets $rival.',
            CardPower.siege => 'Siege targets $rival.',
            CardPower.annex => 'Annexation targets $rival.',
            CardPower.massRaid => 'Every rival with goods pays one.',
            CardPower.massExhaust =>
              'The rival Guards on this hex are off duty.',
            CardPower.moveBandit => 'The Bandit has a new address.',
            CardPower.turncoat =>
              pending
                  ? '$rival gets a chance to keep their Guard.'
                  : 'One of $rival\'s Guards changes sides.',
            CardPower.setRoll =>
              event.roll == null
                  ? 'The dice have been looked after.'
                  : 'The next roll will be ${event.roll}.',
            CardPower.swapNumbers => 'Two hexes swap their numbers.',
            CardPower.rallyAll => 'Every rested Guard is back on duty.',
            CardPower.monopoly =>
              event.receive == null
                  ? 'Every rival hands over up to two of one good.'
                  : 'Every rival hands over up to two '
                        '${event.receive!.displayName}.',
            _ => rival == null ? '' : '$rival is told to see the clerk.',
          };
          return cue(
            '🃏',
            card == null
                ? '$prefix plays a card'
                : '$prefix plays ${card.name}',
            detail,
            color: violet,
          );
        }
        if (event.handIndex >= 0 &&
            event.handIndex < playedHand.length &&
            {
              CardPower.freeRoad,
              CardPower.freeFort,
              CardPower.activate,
              CardPower.promote,
              CardPower.exhaust,
              CardPower.moveBandit,
              CardPower.massExhaust,
            }.contains(playedHand[event.handIndex].definition.power)) {
          return null; // Board effects are already visible in situ.
        }
        if (card?.power == CardPower.massRaid) {
          return cue(
            '👑',
            '$prefix unleashes the Royal Audit!',
            'Every rival pays a random good. The taxman takes no prisoners.',
            color: coral,
          );
        }
        if (card?.power == CardPower.massExhaust) {
          return cue(
            '😤',
            '$prefix suspends a whole squad!',
            'Rival Guards on this hex are on involuntary holiday.',
            color: violet,
          );
        }
        if (card?.id == 'sheep-napping') {
          return cue(
            '🐑',
            '$prefix launches a sheep conspiracy!',
            'One rival is about to lose a good to the woolly underworld.',
            color: gold,
          );
        }
        if (card?.id == 'castle-of-spite') {
          return cue(
            '🏰',
            '$prefix builds the Spite Castle!',
            'An expensive-looking monument to petty rivalry.',
            color: gold,
          );
        }
        return cue(
          '🃏',
          '$prefix plays a card',
          'A strategy unfolds',
          color: violet,
        );
      case DiscardStrategyCard():
        return cue(
          '🍂',
          '$prefix discards a card',
          'Making room for new plans',
          color: blue,
        );
      case EndTurn():
      case RedactedNetworkEvent():
        return null;
    }
  }

  @override
  void dispose() {
    _dismiss?.cancel();
    for (final timer in _toastTimers.values) {
      timer.cancel();
    }
    _reply?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.targetSeat != null) {
      final cue = _cue;
      final name = cue == null ? '' : widget.state.players[cue.seat].id;
      final description = cue == null
          ? ''
          : cue.title
                .replaceFirst(name, '')
                .replaceFirst(RegExp(r'^[:\s]+'), '')
                .trim();
      return IgnorePointer(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: switch (true) {
            _ when cue == null => const SizedBox.shrink(
              key: ValueKey('player-cue-empty'),
            ),
            _ => Align(
              key: ValueKey('player-cue-${cue.index}'),
              alignment: cue.isEmote ? Alignment.center : Alignment.centerLeft,
              child: Semantics(
                label: cue.isEmote ? '$name reacts ${cue.emoji}' : cue.title,
                child: switch (true) {
                  _ when cue.isEmote => FittedBox(
                    fit: BoxFit.scaleDown,
                    child: MediaQuery.withNoTextScaling(
                      child: GameEmoteIcon(cue.emoji, size: 17),
                    ),
                  ),
                  _ => DecoratedBox(
                    decoration: BoxDecoration(
                      color: gameColor(context, const Color(0xff172a33)),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: gameColor(context, cue.color)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 2,
                      ),
                      child: SizedBox(
                        width: 110,
                        child: Row(
                          children: [
                            GameEmoteIcon(cue.emoji, size: 18),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(
                                description.isNotEmpty
                                    ? description
                                    : cue.detail,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  height: 1.05,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                },
              ),
            ),
          },
        ),
      );
    }
    if (widget.emotesOnly) {
      final cue = _cue;
      return IgnorePointer(
        child: Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 230),
            child: cue == null
                ? const SizedBox.shrink(key: ValueKey('center-emote-empty'))
                : Column(
                    key: ValueKey('center-emote-${cue.index}'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GameEmoteIcon(cue.emoji, size: 94),
                      const SizedBox(height: 5),
                      _emoteName(context, widget.state.players[cue.seat].id),
                    ],
                  ),
          ),
        ),
      );
    }
    final notice = IgnorePointer(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 380),
        reverseDuration: const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutBack,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, -.55),
            end: Offset.zero,
          ).animate(animation),
          child: FadeTransition(opacity: animation, child: child),
        ),
        child: _cue == null
            ? const SizedBox.shrink(key: ValueKey('activity-empty'))
            : _ActivityCard(key: ValueKey(_cue!.index), cue: _cue!),
      ),
    );
    if (!_usesToasts || _toasts.isEmpty) return notice;
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        notice,
        for (final MapEntry(key: column, value: toast) in _toasts.entries)
          CompositedTransformFollower(
            key: ValueKey('reaction-column-$column'),
            link: widget.toastAnchor!(toast.seat),
            showWhenUnlinked: false,
            targetAnchor: Alignment.bottomCenter,
            followerAnchor: Alignment.topCenter,
            offset: const Offset(0, 3),
            child: IgnorePointer(
              child: _ReactionToast(
                cue: widget.showEmotes ? toast.cue : null,
                color: widget.toastColor?.call(toast.seat),
              ),
            ),
          ),
      ],
    );
  }
}

// The board has both bright terrain and dark water behind the name.
Widget _emoteName(BuildContext context, String name) {
  final light = Theme.of(context).brightness == Brightness.light;
  final label = Text(
    name,
    style: TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w900,
      color: gameColor(context, Colors.white),
      shadows: light
          ? null
          : const [Shadow(blurRadius: 9, color: Colors.black)],
    ),
  );
  if (!light) return label;
  return DecoratedBox(
    decoration: BoxDecoration(
      color: gameColor(context, const Color(0xff172a33)),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: label,
    ),
  );
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({super.key, required this.cue});
  final _ActivityCue cue;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    key: const ValueKey('match-activity-notice'),
    decoration: BoxDecoration(
      color: gameColor(context, const Color(0xff172a33)),
      borderRadius: BorderRadius.circular(22),
      border: cue.isEmote
          ? null
          : Border.all(
              color: gameColor(context, cue.color).withValues(alpha: .65),
            ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x9a000000),
          blurRadius: 28,
          offset: Offset(0, 10),
        ),
      ],
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: MediaQuery.sizeOf(context).width < 900 ? 8 : 15,
        vertical: MediaQuery.sizeOf(context).width < 900 ? 6 : 10,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TweenAnimationBuilder<double>(
            key: ValueKey('bounce-${cue.index}'),
            tween: Tween(begin: .5, end: 1),
            duration: const Duration(milliseconds: 600),
            curve: Curves.elasticOut,
            builder: (context, scale, child) =>
                Transform.scale(scale: scale, child: child),
            child: GameEmoteIcon(
              cue.emoji,
              size: MediaQuery.sizeOf(context).width < 900 ? 22 : 32,
            ),
          ),
          SizedBox(width: MediaQuery.sizeOf(context).width < 900 ? 6 : 12),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  cue.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: gameColor(context, Colors.white),
                    fontSize: MediaQuery.sizeOf(context).width < 900 ? 12 : 15,
                  ),
                ),
                if (cue.detail.isNotEmpty)
                  Text(
                    cue.detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: gameColor(context, const Color(0xffc7d8d9)),
                      fontSize: MediaQuery.sizeOf(context).width < 900
                          ? 10
                          : 12,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// A reaction slides down from under its player's card.
class _ReactionToast extends StatelessWidget {
  const _ReactionToast({required this.cue, this.color});
  final _ActivityCue? cue;
  final Color? color;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedSwitcher(
      duration: const Duration(milliseconds: 340),
      reverseDuration: const Duration(milliseconds: 240),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, -1),
          end: Offset.zero,
        ).animate(animation),
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: switch (cue) {
        null => const SizedBox(key: ValueKey('reaction-empty'), width: 1),
        final cue => Semantics(
          key: ValueKey('reaction-toast-${cue.index}'),
          label: '${cue.title} reacts ${cue.emoji}',
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: gameColor(context, const Color(0xff172a33)),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: color ?? gameColor(context, const Color(0xff67dbbf)),
                width: 2,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x9a000000),
                  blurRadius: 14,
                  offset: Offset(0, 5),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              child: MediaQuery.withNoTextScaling(
                child: GameEmoteIcon(cue.emoji, size: 34),
              ),
            ),
          ),
        ),
      },
    ),
  );
}
