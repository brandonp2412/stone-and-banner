import 'package:flutter/material.dart';

import '../engine/match.dart';

/// Presentation only: observe authoritative turn boundaries, including batches
/// that start and finish between two Flutter frames. Never delay the reducer.
class BotTurnTransition extends StatefulWidget {
  const BotTurnTransition({
    super.key,
    required this.state,
    required this.viewerSeat,
    required this.computerSeats,
    required this.enabled,
    required this.skipping,
    required this.interrupted,
  });

  final MatchState state;
  final int viewerSeat;
  final Set<int> computerSeats;
  final bool enabled, skipping, interrupted;

  @override
  State<BotTurnTransition> createState() => _BotTurnTransitionState();
}

class _BotTurnTransitionState extends State<BotTurnTransition>
    with SingleTickerProviderStateMixin {
  late final _reveal =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 560),
        value: 1,
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) setState(() {});
      });
  late final Animation<double> _opacity = _reveal.drive(
    TweenSequence<double>([
      TweenSequenceItem(tween: ConstantTween(1), weight: 30),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1,
          end: 0,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 70,
      ),
    ]),
  );
  bool _running = false;
  int _completed = 0;

  bool get _available =>
      widget.enabled &&
      !widget.interrupted &&
      widget.state.phase != MatchPhase.finished &&
      !MediaQuery.disableAnimationsOf(context);

  void _clear() {
    _running = false;
    _completed = 0;
    _reveal.value = 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_available) _clear();
  }

  @override
  void didUpdateWidget(covariant BotTurnTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.state;
    final after = widget.state;
    if (!_available ||
        before.seed != after.seed ||
        before.events.length > after.events.length ||
        oldWidget.viewerSeat != widget.viewerSeat ||
        after.turnSerial < before.turnSerial) {
      _clear();
      return;
    }

    // Every EndTurn advances exactly one position in the immutable turn order.
    // Count only completed computer turns, not actions or tactical responses.
    var index = before.turnOrder.indexOf(before.active);
    var bots = 0;
    final ends = after.turnSerial - before.turnSerial;
    for (var i = 0; i < ends; i++) {
      if (widget.computerSeats.contains(before.turnOrder[index])) bots++;
      index = (index + 1) % before.turnOrder.length;
    }
    final botsActing =
        widget.skipping && widget.computerSeats.contains(after.active);
    final starts =
        ends > 0 &&
        before.active == widget.viewerSeat &&
        before.phase == MatchPhase.actions &&
        (botsActing || bots > 0);
    if (starts) {
      _completed = 0;
      _running = true;
      _reveal.stop();
      _reveal.value = 0;
    } else if (!_running) {
      // Once control returns, never keep the old handoff over a human action.
      if (after.events.length != before.events.length) _clear();
      return;
    }
    _completed += bots;
    if (!botsActing) {
      _running = false;
      if (_completed == 0) {
        _clear();
      } else {
        _reveal.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_available || (!_running && _reveal.isCompleted)) {
      return const SizedBox.shrink();
    }
    // Update the composited opacity only; the card and full-size scrim
    // should not rebuild or repaint the board during the handoff fade.
    final colors = Theme.of(context).colorScheme;
    final title = _running
        ? 'Bot turns'
        : widget.state.active == widget.viewerSeat
        ? 'Your turn'
        : 'Turns complete';
    final turns = _completed == 1 ? '1 bot turn' : '$_completed bot turns';
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Paint a flat scrim with its alpha directly; fading a full-screen
            // opacity layer forces an unnecessary offscreen render target.
            AnimatedBuilder(
              animation: _opacity,
              builder: (_, _) => ColoredBox(
                color: Colors.black.withValues(alpha: .20 * _opacity.value),
              ),
            ),
            Center(
              child: FadeTransition(
                opacity: _opacity,
                child: RepaintBoundary(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Material(
                      key: const ValueKey('bot-turn-transition'),
                      color: colors.surface,
                      elevation: 6,
                      borderRadius: BorderRadius.circular(18),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _running
                                  ? Icons.fast_forward_rounded
                                  : Icons.flag_rounded,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                  Text(
                                    _completed == 0
                                        ? 'Round ${widget.state.round}'
                                        : '$turns completed · Round ${widget.state.round}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
