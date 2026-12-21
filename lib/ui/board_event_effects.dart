import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/match.dart';
import 'text_cache.dart';

/// Spark, shockwave and floating icon effects drawn over the real map.
///
/// Deliberately separate from match rules: playback, LAN state and saves are
/// unaffected, and each new committed event restarts a short animation.
class BoardEventEffects extends StatefulWidget {
  const BoardEventEffects({
    super.key,
    required this.eventIndex,
    required this.event,
    required this.anchor,
  });

  final int eventIndex;
  final MatchEvent? event;
  final Offset anchor;

  @override
  State<BoardEventEffects> createState() => _BoardEventEffectsState();
}

class _BoardEventEffectsState extends State<BoardEventEffects>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion;

  MatchEvent? get _visibleEvent => switch (widget.event) {
    null ||
    RollDice() ||
    EndTurn() ||
    BankExchange() ||
    ProposeTrade() ||
    RespondTrade() ||
    WithdrawTrade() ||
    DevelopTown() => null,
    final event => event,
  };

  @override
  void initState() {
    super.initState();
    _motion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1050),
      value: 1,
    );
  }

  @override
  void didUpdateWidget(covariant BoardEventEffects oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.eventIndex <= oldWidget.eventIndex) return;
    if (_visibleEvent == null) {
      _motion.value = 1;
    } else {
      _motion.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _EventBurstPainter(
          event: _visibleEvent,
          anchor: widget.anchor,
          progress: _motion,
        ),
        child: const SizedBox.expand(),
      ),
    ),
  );
}

class _EventBurstPainter extends CustomPainter {
  _EventBurstPainter({
    required this.event,
    required this.anchor,
    required this.progress,
  }) : super(repaint: progress);

  final MatchEvent? event;
  final Offset anchor;
  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final event = this.event;
    final t = progress.value;
    if (event == null || t >= 1) return;
    final invasion = event is ResolveInvasion;
    final theft = event is MoveBandit;
    final construction =
        event is PlaceRoad ||
        event is PlaceVillage ||
        event is UpgradeSite ||
        event is FortifyTown;
    final combat =
        invasion ||
        theft ||
        event is RecruitGuard ||
        event is MoveGuard ||
        event is PlayStrategyCard;
    final color = switch (true) {
      _ when invasion => const Color(0xffff7656),
      _ => switch (true) {
        _ when theft => const Color(0xffffa783),
        _ => switch (true) {
          _ when construction => const Color(0xff75ecc4),
          _ => combat ? const Color(0xffc5adff) : const Color(0xfff3cf88),
        },
      },
    };
    final glyph = switch (true) {
      _ when invasion => '🔥',
      _ => switch (true) {
        _ when theft => '🦹',
        _ => switch (true) {
          _ when construction => '✨',
          _ => combat ? '⚔️' : '✦',
        },
      },
    };
    final center = Offset(
      anchor.dx.clamp(0.0, size.width),
      anchor.dy.clamp(0.0, size.height),
    );
    final fade = (1 - t).clamp(0.0, 1.0);
    final impulse = Curves.easeOutCubic.transform(t);
    final ringCount = switch (true) {
      _ when invasion => 4,
      _ => theft ? 3 : 2,
    };
    for (var ring = 0; ring < ringCount; ring++) {
      final stagger = ((t - ring * .095) / (1 - ring * .095)).clamp(0.0, 1.0);
      if (t < ring * .095) continue;
      final radius = (invasion ? 38 : 16) + (invasion ? 200 : 72) * stagger;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (4.5 - stagger * 3.5).clamp(1.0, 4.5)
          ..color = color.withValues(alpha: (.65 * (1 - stagger)).clamp(0, 1)),
      );
    }
    final sparkCount = switch (true) {
      _ when invasion => 18,
      _ => theft ? 12 : 9,
    };
    for (var i = 0; i < sparkCount; i++) {
      final angle = i * 2 * math.pi / sparkCount + (invasion ? t * .3 : 0);
      final distance = (invasion ? 135 : 64) * impulse;
      final position =
          center +
          Offset(math.cos(angle), math.sin(angle)) * distance +
          Offset(0, -12 * t);
      final size = (invasion ? 6.5 : 4.5) * fade + 1;
      canvas.save();
      canvas.translate(position.dx, position.dy);
      canvas.rotate(angle + t * math.pi);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: size, height: size * 1.7),
          const Radius.circular(2),
        ),
        Paint()..color = color.withValues(alpha: fade),
      );
      canvas.restore();
    }
    final fontSize = invasion ? 54.0 : 37.0;
    TextSpan span(Color ink) => TextSpan(
      text: glyph,
      style: TextStyle(fontSize: fontSize, color: ink),
    );
    // The glyph keeps one layout for the whole burst. A colour change only
    // repaints, so the fading ink does not lay the glyph out again.
    final text = _glyphs.get(
      (glyph, fontSize),
      () => TextPainter(text: span(color), textDirection: TextDirection.ltr),
    )..text = span(color.withValues(alpha: fade));
    final origin =
        center - Offset(text.width / 2, text.height / 2 + 30 * impulse);
    // Only the glyph needs group opacity. Keep the offscreen buffer small.
    canvas.saveLayer(
      (origin & Size(text.width, text.height)).inflate(2),
      Paint()..color = Colors.white.withValues(alpha: fade),
    );
    text.paint(canvas, origin);
    canvas.restore();
  }

  static final _glyphs = LaidOutTextCache(capacity: 16);

  @override
  bool shouldRepaint(covariant _EventBurstPainter oldDelegate) =>
      event != oldDelegate.event || anchor != oldDelegate.anchor;
}
