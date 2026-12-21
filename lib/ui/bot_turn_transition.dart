import 'package:material_ui/material_ui.dart';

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
    with TickerProviderStateMixin {
  late final _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  late final Animation<double> _entranceOpacity = _entrance.drive(
    CurveTween(curve: Curves.easeOutCubic),
  );
  late final Animation<double> _scale = _entranceOpacity.drive(
    Tween<double>(begin: .92, end: 1),
  );
  late final _reveal =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1250),
        value: 1,
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) setState(() {});
      });
  late final Animation<double> _opacity = _reveal.drive(
    TweenSequence<double>([
      TweenSequenceItem(tween: ConstantTween(1), weight: 55),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1,
          end: 0,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 45,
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
    _entrance.reset();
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
    if (starts || (oldWidget.interrupted && botsActing)) {
      _completed = 0;
      _running = true;
      _reveal.stop();
      _reveal.value = 0;
      _entrance.forward(from: 0);
    } else if (!_running) {
      // Once control returns, never keep the fading card over a human action.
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
    _entrance.dispose();
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_available || (!_running && _reveal.isCompleted)) {
      return const SizedBox.shrink();
    }
    // Fade only the small card: no full-board dimming or flashing.
    final colors = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: FadeTransition(
                opacity: _opacity,
                child: FadeTransition(
                  opacity: _entranceOpacity,
                  child: ScaleTransition(
                    scale: _scale,
                    child: RepaintBoundary(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Material(
                          key: const ValueKey('bot-turn-transition'),
                          color: colors.surface,
                          elevation: 2,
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
                                  Icons.fast_forward_rounded,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 12),
                                Flexible(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Bot turns',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
                                      ),
                                      Text(
                                        'Skipping computer turns…',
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
              ),
            ),
          ],
        ),
      ),
    );
  }
}
