import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Custom emoji faces that look the same across platforms.
class GameEmoteIcon extends StatelessWidget {
  const GameEmoteIcon(this.emoji, {super.key, this.size = 24});

  final String emoji;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (emoji == '👉⌚') {
      return Semantics(
        label: 'Hurry up – pointing at a watch',
        excludeSemantics: true,
        child: SizedBox(
          width: size * 1.35,
          height: size,
          child: const CustomPaint(painter: _HurryUpPainter()),
        ),
      );
    }
    final expression = switch (emoji) {
      '😄' => _Expression.laugh,
      '😏' => _Expression.smirk,
      '😈' => _Expression.devil,
      '😤' => _Expression.angry,
      '😎' => _Expression.cool,
      '🙄' => _Expression.eyeRoll,
      '😂' => _Expression.tears,
      '🤔' => _Expression.thinking,
      _ => null,
    };
    if (expression == null) {
      return Text(
        emoji,
        style: TextStyle(
          fontSize: size,
          fontFamilyFallback: const [
            'Noto Color Emoji',
            'Apple Color Emoji',
            'Segoe UI Emoji',
          ],
        ),
      );
    }
    final useSystemEmoji =
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.linux &&
        expression != _Expression.angry &&
        expression != _Expression.cool &&
        expression != _Expression.eyeRoll &&
        expression != _Expression.tears &&
        expression != _Expression.thinking;
    return Semantics(
      label: expression.label,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: useSystemEmoji
            ? Center(
                child: Text(
                  emoji,
                  style: TextStyle(
                    fontFamily: 'Noto Color Emoji',
                    fontSize: size,
                    height: 1,
                  ),
                  textScaler: TextScaler.noScaling,
                ),
              )
            : CustomPaint(painter: _FacePainter(expression)),
      ),
    );
  }
}

enum _Expression {
  laugh('Laughing face'),
  smirk('Cheeky face'),
  devil('Cheeky devil emoji'),
  angry('Angry face'),
  cool('Sunglasses face'),
  eyeRoll('Rolling eyes'),
  tears('Laughing with tears'),
  thinking('Thinking face');

  const _Expression(this.label);

  final String label;
}

class _FacePainter extends CustomPainter {
  const _FacePainter(this.expression);

  static const _textureSize = 256;
  static final _textures = <_Expression, ui.Image>{};

  final _Expression expression;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    if (side <= 0) return;

    // Filter the supersampled faces when the badge or its animation shrinks them.
    final texture = _textures.putIfAbsent(expression, _rasterize);
    canvas.drawImageRect(
      texture,
      const Rect.fromLTWH(0, 0, _textureSize * 1.0, _textureSize * 1.0),
      Rect.fromCenter(
        center: size.center(Offset.zero),
        width: side,
        height: side,
      ),
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  ui.Image _rasterize() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(_textureSize / 100);
    _drawFace(canvas);
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(_textureSize, _textureSize);
    } finally {
      picture.dispose();
    }
  }

  void _drawFace(Canvas canvas) {
    final devil = expression == _Expression.devil;
    final center = Offset(50, devil ? 56 : 50);
    final radius = devil ? 40.0 : 46.0;
    final fill = Paint();

    if (devil) {
      final horns = Path()
        ..moveTo(15, 39)
        ..quadraticBezierTo(9, 21, 17, 5)
        ..quadraticBezierTo(25, 19, 39, 23)
        ..close()
        ..moveTo(85, 39)
        ..quadraticBezierTo(91, 21, 83, 5)
        ..quadraticBezierTo(75, 19, 61, 23)
        ..close();
      canvas.drawPath(horns, fill..color = const Color(0xffeb8f00));
    }

    // Match the saturated yellow/gold of the native hand and face emoji.
    // A darker lower rim provides depth without turning the whole face orange.
    canvas.drawCircle(center, radius, fill..color = const Color(0xffeb8f00));
    final surfaceCenter = center.translate(0, -1.5);
    final surfaceRadius = radius - 1.5;
    canvas.drawCircle(
      surfaceCenter,
      surfaceRadius,
      Paint()
        ..shader =
            const RadialGradient(
              center: Alignment(0, -.10),
              radius: .54,
              colors: [
                Color(0xfffde030),
                Color(0xfffde030),
                Color(0xfff9c92c),
                Color(0xfff4a621),
              ],
              stops: [0, .42, .83, 1],
            ).createShader(
              Rect.fromCircle(center: surfaceCenter, radius: surfaceRadius),
            ),
    );

    const featureColor = Color(0xff35220b);
    final stroke = Paint()
      ..color = featureColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;

    switch (expression) {
      case _Expression.laugh:
      case _Expression.tears:
        canvas.drawPath(
          Path()
            ..moveTo(22, 42)
            ..quadraticBezierTo(32, 27, 42, 42)
            ..moveTo(58, 42)
            ..quadraticBezierTo(68, 27, 78, 42),
          stroke,
        );
        final mouth = Path()
          ..moveTo(22, 56)
          ..quadraticBezierTo(50, 60, 78, 56)
          ..cubicTo(76, 72, 65, 85, 50, 85)
          ..cubicTo(35, 85, 24, 72, 22, 56)
          ..close();
        canvas.drawPath(mouth, fill..color = featureColor);
        canvas.save();
        canvas.clipPath(mouth);
        canvas.drawPath(
          Path()
            ..moveTo(23, 55)
            ..lineTo(77, 55)
            ..lineTo(74, 63)
            ..quadraticBezierTo(50, 71, 26, 63)
            ..close(),
          fill..color = const Color(0xfffff9ed),
        );
        canvas.drawOval(
          const Rect.fromLTWH(36, 76, 28, 16),
          fill..color = const Color(0xffe87873),
        );
        canvas.restore();
        if (expression == _Expression.tears) {
          for (final x in [15.0, 85.0]) {
            final drop = Path()
              ..moveTo(x, 42)
              ..quadraticBezierTo(x - 11, 61, x, 65)
              ..quadraticBezierTo(x + 11, 61, x, 42)
              ..close();
            canvas.drawPath(drop, fill..color = const Color(0xff39bce8));
          }
        }
      case _Expression.smirk:
        // Relaxed, slightly raised brows and a deliberate sideways glance.
        canvas.drawPath(
          Path()
            ..moveTo(19, 35)
            ..quadraticBezierTo(25, 29, 34, 29)
            ..moveTo(66, 29)
            ..quadraticBezierTo(75, 29, 81, 35),
          stroke..strokeWidth = 3.7,
        );
        canvas.drawPath(
          Path()
            ..moveTo(22, 45)
            ..quadraticBezierTo(31, 40, 41, 44)
            ..moveTo(59, 44)
            ..quadraticBezierTo(68, 40, 78, 45),
          stroke..strokeWidth = 4.4,
        );
        fill.color = featureColor;
        canvas.drawOval(const Rect.fromLTWH(31, 43, 10, 11), fill);
        canvas.drawOval(const Rect.fromLTWH(68, 43, 10, 11), fill);
        // A nearly level closed mouth that curls up on only one side.
        canvas.drawPath(
          Path()
            ..moveTo(36, 77)
            ..cubicTo(51, 79, 70, 77, 72, 66),
          stroke..strokeWidth = 6.2,
        );
      case _Expression.cool:
        final glasses = Paint()..color = const Color(0xff232b35);
        for (final x in [14.0, 55.0]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x, 32, 31, 24),
              const Radius.circular(7),
            ),
            glasses,
          );
        }
        canvas.drawLine(
          const Offset(44, 40),
          const Offset(56, 40),
          stroke
            ..color = glasses.color
            ..strokeWidth = 5,
        );
        canvas.drawPath(
          Path()
            ..moveTo(35, 69)
            ..quadraticBezierTo(51, 81, 69, 65),
          stroke
            ..color = featureColor
            ..strokeWidth = 6,
        );
      case _Expression.eyeRoll:
        for (final x in [33.0, 67.0]) {
          canvas.drawOval(
            Rect.fromCenter(center: Offset(x, 42), width: 25, height: 28),
            fill..color = const Color(0xfffffaf0),
          );
          canvas.drawCircle(Offset(x, 34), 6, fill..color = featureColor);
        }
        canvas.drawLine(const Offset(39, 72), const Offset(61, 72), stroke);
      case _Expression.thinking:
        canvas.drawOval(
          const Rect.fromLTWH(26, 39, 11, 13),
          fill..color = featureColor,
        );
        canvas.drawOval(const Rect.fromLTWH(62, 44, 11, 13), fill);
        canvas.drawPath(
          Path()
            ..moveTo(23, 32)
            ..lineTo(40, 26)
            ..moveTo(59, 37)
            ..lineTo(76, 37),
          stroke,
        );
        canvas.drawPath(
          Path()
            ..moveTo(36, 68)
            ..quadraticBezierTo(48, 62, 57, 68),
          stroke,
        );
        final hand = Path()
          ..moveTo(41, 82)
          ..lineTo(68, 73)
          ..lineTo(72, 62)
          ..quadraticBezierTo(79, 56, 82, 65)
          ..lineTo(79, 83)
          ..quadraticBezierTo(75, 94, 58, 95)
          ..lineTo(44, 93)
          ..close();
        canvas.drawPath(hand, fill..color = const Color(0xffffce48));
        canvas.drawPath(
          hand,
          Paint()
            ..color = const Color(0xffba791a)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      case _Expression.angry:
        canvas.drawPath(
          Path()
            ..moveTo(20, 31)
            ..lineTo(42, 43)
            ..moveTo(80, 31)
            ..lineTo(58, 43),
          stroke..strokeWidth = 6,
        );
        canvas.drawOval(
          const Rect.fromLTWH(28, 44, 11, 12),
          fill..color = featureColor,
        );
        canvas.drawOval(const Rect.fromLTWH(61, 44, 11, 12), fill);
        canvas.drawPath(
          Path()
            ..moveTo(35, 78)
            ..quadraticBezierTo(50, 64, 65, 78),
          stroke,
        );
        final steam = Paint()..color = const Color(0xfffff9ed);
        for (final dx in [-1.0, 1.0]) {
          canvas.drawCircle(Offset(50 + dx * 33, 65), 7, steam);
          canvas.drawCircle(Offset(50 + dx * 41, 60), 7, steam);
          canvas.drawCircle(Offset(50 + dx * 42, 71), 6, steam);
        }
      case _Expression.devil:
        final eyes = Path()
          ..moveTo(23, 43)
          ..lineTo(45, 52)
          ..quadraticBezierTo(36, 69, 27, 57)
          ..close()
          ..moveTo(77, 43)
          ..lineTo(55, 52)
          ..quadraticBezierTo(64, 69, 73, 57)
          ..close();
        canvas.drawPath(eyes, fill..color = featureColor);
        canvas.drawPath(
          Path()
            ..moveTo(30, 70)
            ..quadraticBezierTo(50, 85, 70, 68),
          stroke,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _FacePainter oldDelegate) =>
      oldDelegate.expression != expression;
}

/// A pointing hand and wristwatch, drawn locally so the combination is a
/// single recognizable reaction even without a platform emoji font.
class _HurryUpPainter extends CustomPainter {
  const _HurryUpPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 135, size.height / 100);
    final paint = Paint();
    const ink = Color(0xff3f3022);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(85, 3, 27, 94),
        const Radius.circular(8),
      ),
      paint..color = const Color(0xff596c78),
    );
    canvas.drawCircle(const Offset(98, 50), 29, paint..color = ink);
    canvas.drawCircle(
      const Offset(98, 50),
      25,
      paint..color = const Color(0xffb9d2df),
    );
    canvas.drawCircle(
      const Offset(98, 50),
      21,
      paint..color = const Color(0xfff7fbfc),
    );
    final hands = Paint()
      ..color = ink
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(98, 50), const Offset(98, 35), hands);
    canvas.drawLine(const Offset(98, 50), const Offset(108, 55), hands);
    final hand = Path()
      ..moveTo(6, 54)
      ..lineTo(19, 54)
      ..lineTo(29, 42)
      ..quadraticBezierTo(34, 36, 42, 40)
      ..lineTo(73, 40)
      ..quadraticBezierTo(83, 40, 83, 48)
      ..quadraticBezierTo(83, 55, 73, 55)
      ..lineTo(48, 55)
      ..lineTo(52, 61)
      ..quadraticBezierTo(59, 71, 49, 75)
      ..quadraticBezierTo(47, 84, 35, 84)
      ..lineTo(19, 80)
      ..lineTo(6, 80)
      ..close();
    canvas.drawPath(hand, paint..color = const Color(0xffffcf4b));
    canvas.drawPath(
      hand,
      Paint()
        ..color = const Color(0xffb87519)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawLine(
      const Offset(19, 55),
      const Offset(19, 79),
      Paint()
        ..color = const Color(0xffd99b27)
        ..strokeWidth = 2,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HurryUpPainter oldDelegate) => false;
}
