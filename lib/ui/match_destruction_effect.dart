part of 'match_screen.dart';

const _lossRed = Color(0xffff4b3e);

Offset _lossCenter(BoardGeometry g, MatchState state, CardDestruction loss) {
  if (loss.site != null) return g.vertex(state.topology.vertices[loss.target]);
  final edge = state.topology.edges[loss.target];
  return (g.vertex(state.topology.vertices[edge.a]) +
          g.vertex(state.topology.vertices[edge.b])) /
      2;
}

extension _LossBanner on _MatchViewState {
  // The mark takes over once the animation has finished with that spot.
  bool _showsLossMark(CardDestruction loss) =>
      loss.owner == viewerSeat && loss != _destruction;

  Widget _lossBanner(CardDestruction loss, BoardGeometry geometry) {
    final piece = loss.site?.structure.name ?? 'road';
    final attacker = switch (loss.attacker) {
      final seat? => s.players[seat].id,
      null => 'A rival',
    };
    final title = 'Your $piece was ${loss.annexed ? 'captured' : 'destroyed'}';
    final detail = loss.annexed
        ? '$attacker now owns it'
        : '$attacker attacked you';
    final height = geometry.size.height;
    final upperHalf = _lossCenter(geometry, s, loss).dy < height / 2;
    // Keep clear of the card notice along the top of the map. A narrow map
    // also has its Actions and Done buttons too close together to sit
    // between, so stay above them.
    final bottomInset = geometry.size.width >= 560 ? 8.0 : 64.0;
    final still = MediaQuery.disableAnimationsOf(context);
    // Matches the card notice, which grows on wide screens.
    final compact = MediaQuery.sizeOf(context).width < 900;
    final red = gameColor(context, _lossRed, light: const Color(0xffc8281d));
    return Positioned.fill(
      child: IgnorePointer(
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, compact ? 56 : 82, 12, bottomInset),
          child: Align(
            // Opposite half of the board, so it never covers the lost piece.
            alignment: upperHalf ? Alignment.bottomCenter : Alignment.topCenter,
            child: FadeTransition(
              opacity: _destructionMotion.drive(
                TweenSequence<double>([
                  TweenSequenceItem(tween: Tween(begin: 0, end: 1), weight: 5),
                  TweenSequenceItem(tween: ConstantTween(1), weight: 86),
                  TweenSequenceItem(tween: Tween(begin: 1, end: 0), weight: 9),
                ]),
              ),
              child: ScaleTransition(
                scale: still
                    ? const AlwaysStoppedAnimation(1)
                    : _destructionMotion.drive(
                        Tween(begin: 1.25, end: 1.0).chain(
                          CurveTween(
                            curve: const Interval(
                              0,
                              .1,
                              curve: Curves.easeOutBack,
                            ),
                          ),
                        ),
                      ),
                child: RepaintBoundary(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Semantics(
                      liveRegion: true,
                      child: _lossCard(loss, title, detail, red, compact),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Styled like the card notices at the top of the map, with a red accent.
  Widget _lossCard(
    CardDestruction loss,
    String title,
    String detail,
    Color red,
    bool compact,
  ) => DecoratedBox(
    key: const ValueKey('own-loss-banner'),
    decoration: BoxDecoration(
      color: gameColor(context, const Color(0xff172a33)),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: red, width: 1.5),
      boxShadow: const [
        BoxShadow(
          color: Color(0x9a000000),
          blurRadius: 28,
          offset: Offset(0, 10),
        ),
      ],
    ),
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        compact ? 8 : 12,
        compact ? 7 : 10,
        compact ? 16 : 20,
        compact ? 7 : 10,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: compact ? 30 : 38,
            height: compact ? 30 : 38,
            decoration: BoxDecoration(color: red, shape: BoxShape.circle),
            child: Icon(
              loss.annexed ? Icons.flag_rounded : Icons.close_rounded,
              color: Colors.white,
              size: compact ? 20 : 26,
            ),
          ),
          SizedBox(width: compact ? 9 : 12),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: gameColor(context, Colors.white),
                  fontSize: compact ? 15 : 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 1),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (loss.attacker case final seat?) ...[
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: seatColors[seat],
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    detail,
                    style: TextStyle(
                      color: gameColor(context, const Color(0xffc7d8d9)),
                      fontSize: compact ? 12 : 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Marks where the viewer lost a piece until they have finished a turn.
class _LossMarkPainter extends CustomPainter {
  const _LossMarkPainter(this.state, this.losses);

  final MatchState state;
  final List<CardDestruction> losses;

  @override
  void paint(Canvas canvas, Size size) {
    final g = BoardGeometry(size);
    for (final loss in losses) {
      final center = _lossCenter(g, state, loss);
      final radius = (g.radius * .42).clamp(18.0, 44.0);
      if (!loss.annexed) {
        final scorch = Rect.fromCircle(center: center, radius: radius);
        canvas.drawCircle(
          center,
          radius,
          Paint()
            ..shader = const RadialGradient(
              colors: [Color(0xcc16110f), Color(0x9916110f), Color(0x0016110f)],
              stops: [0, .5, 1],
            ).createShader(scorch),
        );
      }
      for (final (color, width) in [
        (const Color(0xcc1b0503), 6.0),
        (_lossRed, 3.0),
      ]) {
        final paint = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round;
        canvas.drawCircle(center, radius, paint);
        if (!loss.annexed) {
          final arm = radius * .34;
          canvas.drawLine(
            center - Offset(arm, arm),
            center + Offset(arm, arm),
            paint,
          );
          canvas.drawLine(
            center + Offset(arm, -arm),
            center + Offset(-arm, arm),
            paint,
          );
        }
      }
      if (loss.annexed) {
        _paintCaptureFlag(
          canvas,
          center + Offset(radius * .72, -radius * .3),
          radius * .9,
          seatColors[state.sites[loss.target]!.owner],
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LossMarkPainter oldDelegate) =>
      oldDelegate.state.topology != state.topology ||
      !listEquals(oldDelegate.losses, losses);
}

void _paintCaptureFlag(Canvas canvas, Offset foot, double height, Color color) {
  final top = foot - Offset(0, height);
  final cloth = Path()
    ..moveTo(top.dx, top.dy)
    ..lineTo(top.dx + height * .62, top.dy + height * .2)
    ..lineTo(top.dx, top.dy + height * .44)
    ..close();
  canvas.drawLine(
    foot,
    top,
    Paint()
      ..color = const Color(0xff1b0f0a)
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round,
  );
  canvas.drawPath(cloth, Paint()..color = color);
  canvas.drawPath(
    cloth,
    Paint()
      ..color = const Color(0xff1b0f0a)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeJoin = StrokeJoin.round,
  );
}

/// Recreates the lost piece at its original board position, then tears it apart
/// or hands it to its captor. The viewer's own losses are spotlit first.
class _DestructionPainter extends CustomPainter {
  _DestructionPainter(
    this.state,
    this.loss,
    this.motion, {
    required this.personal,
  }) : super(repaint: motion);

  final MatchState state;
  final CardDestruction loss;
  final Animation<double> motion;
  final bool personal;

  @override
  void paint(Canvas canvas, Size size) {
    if (motion.value >= 1) return;
    final g = BoardGeometry(size);
    // Own losses hold on the intact piece first, and on the aftermath last.
    final t = personal
        ? ((motion.value - .22) / .52).clamp(0.0, 1.0)
        : motion.value;
    if (personal) _paintSpotlight(canvas, size, g);
    final site = loss.site;
    final edge = site == null ? state.topology.edges[loss.target] : null;
    final a = edge == null ? null : g.vertex(state.topology.vertices[edge.a]);
    final b = edge == null ? null : g.vertex(state.topology.vertices[edge.b]);
    final center = _lossCenter(g, state, loss);
    final scale = switch (site?.structure) {
      Structure.capital => 1.5,
      Structure.town => 1.25,
      _ => 1.0,
    };
    final radius =
        (g.radius * .9).clamp(38.0, 90.0) * scale * (personal ? 1.35 : 1);
    final blast = ((t - .15) / .85).clamp(0.0, 1.0);
    final fade = 1 - blast;
    final ownerColor = seatColors[loss.owner];
    final shake = math.sin(t * 95) * 3 * (1 - blast);
    final collapse = Curves.easeInCubic.transform((t / .58).clamp(0.0, 1.0));

    if (loss.annexed) {
      _paintCapture(canvas, g, center, radius, t);
    } else if (site != null) {
      final bounds = _siteSpriteBounds(g, center, site);
      final sprite = _tabletopArt['${site.structure.name}${site.owner}'];
      canvas.save();
      canvas.translate(
        center.dx + shake,
        center.dy + collapse * bounds.height * .4,
      );
      canvas.rotate(shake * .025);
      canvas.scale(1 + collapse * .14, 1 - collapse * .92);
      canvas.translate(-center.dx, -center.dy);
      if (sprite != null) {
        canvas.drawImageRect(
          sprite,
          Rect.fromLTWH(
            0,
            0,
            sprite.width.toDouble(),
            sprite.height.toDouble(),
          ),
          bounds,
          Paint()..color = Colors.white.withValues(alpha: 1 - collapse),
        );
      } else {
        canvas.drawRect(
          bounds,
          Paint()..color = ownerColor.withValues(alpha: 1 - collapse),
        );
      }
      canvas.restore();
    } else {
      // Break the original road into separate tumbling chunks.
      for (var i = 0; i < 7; i++) {
        final start = Offset.lerp(a!, b!, i / 7)!;
        final end = Offset.lerp(a, b, (i + .86) / 7)!;
        final shift =
            Offset(math.sin(i * 3.8) * 25, math.cos(i * 2.6) * 26) * collapse;
        canvas.drawLine(
          start + shift,
          end + shift,
          Paint()
            ..color = ownerColor.withValues(alpha: 1 - collapse)
            ..strokeWidth = 5 + fade * 3
            ..strokeCap = StrokeCap.round,
        );
      }
    }

    if (blast > 0 && !loss.annexed) {
      final expansion = Curves.easeOutCubic.transform(blast);
      final glow = Rect.fromCircle(
        center: center,
        radius: radius * (.3 + expansion),
      );
      canvas.drawCircle(
        center,
        glow.width / 2,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xffffe9a0).withValues(alpha: fade * .8),
              const Color(0xfff64618).withValues(alpha: fade * .5),
              Colors.transparent,
            ],
          ).createShader(glow),
      );
      for (var ring = 0; ring < 3; ring++) {
        final wave = (blast - ring * .09).clamp(0.0, 1.0);
        if (wave == 0) continue;
        canvas.drawCircle(
          center,
          radius * (.15 + Curves.easeOutCubic.transform(wave)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3 * (1 - wave) + .5
            ..color = const Color(0xffff8849)
                .withValues(alpha: (1 - wave) * .65),
        );
      }
      final random = math.Random(loss.target + loss.eventCount);
      for (var i = 0; i < 32; i++) {
        final angle = random.nextDouble() * 2 * math.pi;
        final speed = .35 + random.nextDouble() * .8;
        final distance = radius * speed * expansion;
        final point =
            center +
            Offset(
              math.cos(angle) * distance,
              math.sin(angle) * distance -
                  radius * .5 * blast +
                  radius * .4 * blast * blast,
            );
        final chunk = 2 + random.nextDouble() * 6 * scale;
        canvas.save();
        canvas.translate(point.dx, point.dy);
        canvas.rotate(angle + blast * 5);
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset.zero,
            width: chunk,
            height: chunk * .6,
          ),
          Paint()
            ..color = (i % 3 == 0 ? ownerColor : const Color(0xffffa34a))
                .withValues(alpha: fade),
        );
        canvas.restore();
      }
      for (var i = 0; i < 8; i++) {
        final point =
            center +
            Offset(
              math.sin(i * 2.4) * radius * .25 * expansion,
              -radius * (.1 + blast * (.4 + i * .08)),
            );
        canvas.drawCircle(
          point,
          radius * (.12 + blast * .22),
          Paint()
            ..color = const Color(0xff20212b).withValues(alpha: fade * .22),
        );
      }
    }

    // The viewer's own loss has a full banner instead of this small label.
    if (personal) return;
    final name = site?.structure.name.toUpperCase() ?? 'ROAD';
    final message = loss.annexed ? '$name CAPTURED' : '$name DESTROYED';
    TextSpan span(Color ink) => TextSpan(
      text: message,
      style: TextStyle(
        color: ink,
        fontFamily: 'NotoSans',
        fontSize: 13,
        fontWeight: FontWeight.w900,
        letterSpacing: .6,
        shadows: const [Shadow(color: Colors.black, blurRadius: 5)],
      ),
    );
    // One layout serves every frame; the fading ink only repaints.
    const ink = Color(0xffffe4ce);
    final text = _bannerText.get(
      message,
      () => TextPainter(text: span(ink), textDirection: TextDirection.ltr),
    )..text = span(ink.withValues(alpha: (fade * 2).clamp(0.0, 1.0)));
    final position =
        center -
        Offset(text.width / 2, radius * .65 + blast * 12 + text.height);
    final clamped = Offset(
      position.dx.clamp(2.0, math.max(2.0, size.width - text.width - 2)),
      position.dy.clamp(2.0, math.max(2.0, size.height - text.height)),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (clamped & Size(text.width, text.height)).inflate(5),
        const Radius.circular(5),
      ),
      Paint()..color = const Color(0xff481710).withValues(alpha: fade * .9),
    );
    text.paint(canvas, clamped);
  }

  /// Closes a ring on the piece under attack. It settles at the size of the
  /// mark left behind, and stays small so it fits beside the map's edge.
  void _paintSpotlight(Canvas canvas, Size size, BoardGeometry g) {
    final m = motion.value;
    final center = _lossCenter(g, state, loss);
    final hold = math.min(m / .08, (1 - m) / .12).clamp(0.0, 1.0);
    final mark = (g.radius * .42).clamp(18.0, 44.0);
    final close = Curves.easeOutCubic.transform((m / .2).clamp(0.0, 1.0));
    final pulse = m < .22 ? 0.0 : math.sin((m - .22) * 40) * 1.5;
    final radius = ui.lerpDouble(mark * 1.8, mark, close)! + pulse;
    for (final (color, width) in [
      (const Color(0xcc1b0503), 6.0),
      (_lossRed, 3.0),
    ]) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = color.withValues(alpha: color.a * hold),
      );
    }
  }

  /// The board already shows the captor's building. Peel the old one off it
  /// and plant the captor's flag.
  void _paintCapture(
    Canvas canvas,
    BoardGeometry g,
    Offset center,
    double radius,
    double t,
  ) {
    final site = loss.site!;
    final captor = seatColors[loss.attacker ?? site.owner];
    final bounds = _siteSpriteBounds(g, center, site);
    final sweep = Curves.easeInOut.transform((t / .5).clamp(0.0, 1.0));
    if (sweep < 1) {
      final line = bounds.bottom - bounds.height * sweep;
      final sprite = _tabletopArt['${site.structure.name}${site.owner}'];
      canvas.save();
      canvas.clipRect(
        Rect.fromLTRB(bounds.left, bounds.top, bounds.right, line),
      );
      if (sprite != null) {
        _paintTabletop(canvas, sprite, bounds);
      } else {
        canvas.drawRect(bounds, Paint()..color = seatColors[site.owner]);
      }
      canvas.restore();
      if (sweep > 0) {
        canvas.drawLine(
          Offset(bounds.left - 6, line),
          Offset(bounds.right + 6, line),
          Paint()
            ..color = captor
            ..strokeWidth = 4
            ..strokeCap = StrokeCap.round,
        );
      }
    }
    final wave = ((t - .45) / .55).clamp(0.0, 1.0);
    if (wave > 0 && wave < 1) {
      canvas.drawCircle(
        center,
        radius * (.3 + Curves.easeOutCubic.transform(wave)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7 * (1 - wave) + 1
          ..color = captor.withValues(alpha: 1 - wave),
      );
    }
    final plant = ((t - .4) / .2).clamp(0.0, 1.0);
    if (plant > 0) {
      final drop = 1 - Curves.bounceOut.transform(plant);
      _paintCaptureFlag(
        canvas,
        Offset(bounds.right - 2, bounds.center.dy - drop * bounds.height),
        bounds.height * .9,
        captor,
      );
    }
  }

  static final _bannerText = LaidOutTextCache(capacity: 16);

  @override
  bool shouldRepaint(covariant _DestructionPainter oldDelegate) =>
      oldDelegate.loss != loss ||
      oldDelegate.state != state ||
      oldDelegate.personal != personal;
}
