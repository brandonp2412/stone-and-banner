import 'dart:async';

import 'labels.dart';

import 'package:material_ui/material_ui.dart';

import 'game_colors.dart';

import '../engine/board.dart';
import '../engine/match.dart';

/// Animate only goods actually credited by the reducer, including bank limits.
class ResourceHarvest extends StatefulWidget {
  const ResourceHarvest({
    super.key,
    required this.state,
    required this.seat,
    required this.anchors,
    this.deferAnimation = false,
  });
  final bool deferAnimation;
  final Map<Resource, LayerLink> anchors;
  final MatchState state;
  final int seat;

  @override
  State<ResourceHarvest> createState() => _ResourceHarvestState();
}

class _ResourceHarvestState extends State<ResourceHarvest>
    with SingleTickerProviderStateMixin {
  // The label is stationary and fully opaque for most of its lifetime.
  // Do not request vsync frames during that hold.
  late final _opacity =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 120),
        reverseDuration: const Duration(milliseconds: 240),
      )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && _visible && mounted) {
          setState(() => _visible = false);
        }
      });
  Timer? _hold;
  bool _visible = false;
  Map<Resource, int> _gains = {};

  void _cancel() {
    _hold?.cancel();
    _hold = null;
    _visible = false;
    _opacity.value = 0;
  }

  void _show() {
    _cancel();
    _visible = true;
    _opacity.forward(from: 0);
    _hold = Timer(const Duration(milliseconds: 1760), () {
      _hold = null;
      if (mounted) _opacity.reverse();
    });
  }

  @override
  void didUpdateWidget(covariant ResourceHarvest oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.seat != oldWidget.seat ||
        widget.state.seed != oldWidget.state.seed ||
        widget.state.rollCount < oldWidget.state.rollCount ||
        MediaQuery.disableAnimationsOf(context)) {
      _cancel();
      _gains = {};
      return;
    }
    if (widget.state.rollCount > oldWidget.state.rollCount) {
      _cancel();
      _gains = {
        for (final good in Resource.values)
          if ((widget.state.players[widget.seat].stores[good] ?? 0) >
              (oldWidget.state.players[widget.seat].stores[good] ?? 0))
            good:
                (widget.state.players[widget.seat].stores[good] ?? 0) -
                (oldWidget.state.players[widget.seat].stores[good] ?? 0),
      };
    } else if (!oldWidget.deferAnimation || widget.deferAnimation) {
      return;
    }
    if (_gains.isNotEmpty && !widget.deferAnimation) _show();
  }

  @override
  void dispose() {
    _hold?.cancel();
    _opacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    // Keep the positioned labels and their text layout stable while fading.
    // The composited follower continues tracking the bouncing inventory tile.
    return IgnorePointer(
      child: RepaintBoundary(
        child: Stack(
          children: [
            for (final entry in _gains.entries)
              Positioned(
                left: 0,
                top: 0,
                child: CompositedTransformFollower(
                  link: widget.anchors[entry.key]!,
                  showWhenUnlinked: false,
                  targetAnchor: Alignment.topCenter,
                  followerAnchor: Alignment.bottomCenter,
                  offset: const Offset(0, -12),
                  child: FadeTransition(
                    opacity: _opacity,
                    child: RepaintBoundary(
                      child: Container(
                        key: ValueKey('resource-gain-${entry.key.name}'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: gameColor(context, const Color(0xff294c43)),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: gameColor(context, const Color(0xff70d8bf)),
                          ),
                        ),
                        child: Text(
                          '+${entry.value} ${entry.key.displayName}',
                          style: TextStyle(
                            color: gameColor(context, const Color(0xffeafff5)),
                            fontWeight: FontWeight.bold,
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

/// Celebrate gains on the inventory tile that received them.
class ResourceRewardPulse extends StatefulWidget {
  const ResourceRewardPulse({
    super.key,
    this.anchor,
    this.deferAnimation = false,
    this.suppressAnimation = false,
    required this.count,
    required this.seat,
    required this.color,
    required this.child,
  });

  final bool deferAnimation;
  final bool suppressAnimation;
  final LayerLink? anchor;
  final int count;
  final int seat;
  final Color color;
  final Widget child;

  @override
  State<ResourceRewardPulse> createState() => _ResourceRewardPulseState();
}

class _ResourceRewardPulseState extends State<ResourceRewardPulse>
    with SingleTickerProviderStateMixin {
  bool _pendingGain = false;
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    value: 1,
  );

  @override
  void didUpdateWidget(covariant ResourceRewardPulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.seat != oldWidget.seat ||
        widget.suppressAnimation ||
        (oldWidget.suppressAnimation && !widget.deferAnimation) ||
        MediaQuery.disableAnimationsOf(context)) {
      _pendingGain = false;
      _motion.value = 1;
    } else {
      if (widget.count > oldWidget.count) _pendingGain = true;
      if (widget.deferAnimation) {
        _motion.value = 1;
      } else if (_pendingGain) {
        _pendingGain = false;
        _motion.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _motion,
      child: widget.anchor == null
          ? RepaintBoundary(child: widget.child)
          : CompositedTransformTarget(
              link: widget.anchor!,
              child: RepaintBoundary(child: widget.child),
            ),
      builder: (context, child) {
        final t = _motion.value;
        final pulse = t < .2
            ? Curves.easeOut.transform(t / .2)
            : 1 - Curves.easeInOut.transform((t - .2) / .8);
        return Transform.translate(
          offset: Offset(0, -5 * pulse),
          child: Transform.scale(
            scale: 1 + .1 * pulse,
            child: CustomPaint(
              painter: _ResourcePulseGlow(widget.color, pulse),
              child: child,
            ),
          ),
        );
      },
    ),
  );
}

// One gradient halo instead of eight overlapping translucent rounded fills.
// The tile itself covers the center; the glow stays behind the moving tile.
class _ResourcePulseGlow extends CustomPainter {
  const _ResourcePulseGlow(this.color, this.pulse);

  final Color color;
  final double pulse;
  @override
  void paint(Canvas canvas, Size size) {
    if (pulse <= 0) return;
    final spread = 16 * pulse;
    final bounds = (Offset.zero & size).inflate(spread);
    canvas.save();
    canvas.translate(bounds.center.dx, bounds.center.dy);
    canvas.scale(bounds.width / 2, bounds.height / 2);
    canvas.drawCircle(
      Offset.zero,
      1,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: .38 * pulse),
            color.withValues(alpha: .22 * pulse),
            color.withValues(alpha: 0),
          ],
          stops: const [0, .72, 1],
        ).createShader(const Rect.fromLTRB(-1, -1, 1, 1)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ResourcePulseGlow old) =>
      old.color != color || old.pulse != pulse;
}
