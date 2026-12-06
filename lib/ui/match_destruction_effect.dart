part of 'match_screen.dart';

/// Recreates the lost piece at its original board position and tears it apart.
class _DestructionPainter extends CustomPainter {
  _DestructionPainter(this.state, this.loss, this.motion)
    : super(repaint: motion);

  final MatchState state;
  final CardDestruction loss;
  final Animation<double> motion;

  @override
  void paint(Canvas canvas, Size size) {
    final t = motion.value;
    if (t >= 1) return;
    final g = BoardGeometry(size);
    final site = loss.site;
    final edge = site == null ? state.topology.edges[loss.target] : null;
    final a = edge == null ? null : g.vertex(state.topology.vertices[edge.a]);
    final b = edge == null ? null : g.vertex(state.topology.vertices[edge.b]);
    final center = site == null
        ? (a! + b!) / 2
        : g.vertex(state.topology.vertices[loss.target]);
    final scale = switch (site?.structure) {
      Structure.capital => 1.5,
      Structure.town => 1.25,
      _ => 1.0,
    };
    final radius = (g.radius * .9).clamp(38.0, 90.0) * scale;
    final blast = ((t - .15) / .85).clamp(0.0, 1.0);
    final fade = 1 - blast;
    final ownerColor = seatColors[loss.owner];
    final shake = math.sin(t * 95) * 3 * (1 - blast);
    final collapse = Curves.easeInCubic.transform((t / .58).clamp(0.0, 1.0));

    if (site != null) {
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

    if (blast > 0) {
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

  static final _bannerText = LaidOutTextCache(capacity: 16);

  @override
  bool shouldRepaint(covariant _DestructionPainter oldDelegate) =>
      oldDelegate.loss != loss || oldDelegate.state != state;
}
