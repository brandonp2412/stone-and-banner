import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/board.dart';
import '../engine/cards.dart';
import '../engine/game.dart';

class StrategyCardArt extends StatelessWidget {
  const StrategyCardArt({super.key, required this.card});

  final StrategyCard card;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _CardIllustration(card));
}

class _CardIllustration extends CustomPainter {
  const _CardIllustration(this.card);

  final StrategyCard card;

  @override
  void paint(Canvas canvas, Size size) {
    final (ground, shade, ink) = switch (card.track) {
      StrategyDeck.innovation => (
        const Color(0xff163c35),
        const Color(0xff3e7560),
        const Color(0xffd7edcb),
      ),
      StrategyDeck.commerce => (
        const Color(0xff513425),
        const Color(0xff936233),
        const Color(0xffffdfa4),
      ),
      StrategyDeck.governance => (
        const Color(0xff243653),
        const Color(0xff4b6994),
        const Color(0xffdfebff),
      ),
    };
    final bounds = Offset.zero & size;
    final frame = RRect.fromRectAndRadius(bounds, const Radius.circular(8));
    canvas.save();
    canvas.clipRRect(frame);
    canvas.drawRect(bounds, Paint()..color = ground);

    final scale = math.min(size.width / 48, size.height / 64);
    canvas.translate(
      (size.width - 48 * scale) / 2,
      (size.height - 64 * scale) / 2,
    );
    canvas.scale(scale);
    final field = Path()
      ..moveTo(7, 52)
      ..lineTo(7, 27)
      ..arcToPoint(const Offset(41, 27), radius: const Radius.circular(17))
      ..lineTo(41, 52)
      ..close();
    canvas.drawPath(field, Paint()..color = shade);
    canvas.drawPath(
      field,
      Paint()
        ..color = ink.withValues(alpha: .45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8,
    );
    final line = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = ink;

    void trace(List<Offset> points, {bool solid = false}) {
      final path = Path()..addPolygon(points, solid);
      canvas.drawPath(path, solid ? fill : line);
    }

    void circle(double x, double y, double radius, {bool solid = false}) {
      canvas.drawCircle(Offset(x, y), radius, solid ? fill : line);
    }

    canvas.save();
    canvas.translate(24, 33);
    switch (card.power) {
      case CardPower.fixedGoods:
      case CardPower.chooseBasic:
        // A sheaf for food, ingots for building supplies, and a folio for paper.
        if (card.goods.containsKey(Resource.paper)) {
          trace([
            const Offset(-9, -9),
            const Offset(5, -9),
            const Offset(9, -5),
            const Offset(9, 9),
            const Offset(-9, 9),
            const Offset(-9, -9),
          ]);
          trace([const Offset(-5, -3), const Offset(4, -3)]);
          trace([const Offset(-5, 1), const Offset(5, 1)]);
          trace([const Offset(-5, 5), const Offset(2, 5)]);
        } else if (card.goods.containsKey(Resource.brick) ||
            card.goods.containsKey(Resource.ore)) {
          for (final (x, y) in [(-9.0, 3.0), (1.0, 3.0), (-4.0, -5.0)]) {
            trace([
              Offset(x, y),
              Offset(x + 8, y),
              Offset(x + 8, y + 5),
              Offset(x, y + 5),
              Offset(x, y),
            ]);
          }
        } else {
          trace([const Offset(0, 10), const Offset(0, -9)]);
          for (final y in [-7.0, -2.0, 3.0]) {
            trace([
              Offset(-7, y - 3),
              Offset(-4, y + 2),
              Offset(0, y + 4),
              Offset(4, y + 2),
              Offset(7, y - 3),
            ]);
          }
        }
      case CardPower.chooseCommodity:
        trace([
          const Offset(-10, -3),
          const Offset(-6, -8),
          const Offset(6, -8),
          const Offset(10, -3),
          const Offset(0, 9),
          const Offset(-10, -3),
          const Offset(10, -3),
        ]);
        trace([const Offset(-3, -8), const Offset(0, 9), const Offset(3, -8)]);
      case CardPower.sabotageRoad:
        trace([
          const Offset(-12, 9),
          const Offset(-2, 1),
          const Offset(-7, -4),
          const Offset(1, -11),
        ]);
        trace([const Offset(3, 11), const Offset(11, 4), const Offset(5, -2)]);
        trace([const Offset(-4, 5), const Offset(5, -5)]);
        trace([const Offset(-4, -5), const Offset(5, 5)]);
      case CardPower.razeVillage:
      case CardPower.siege:
      case CardPower.annex:
        trace([
          const Offset(-11, 0),
          const Offset(0, -10),
          const Offset(11, 0),
        ]);
        trace([
          const Offset(-8, -2),
          const Offset(-8, 10),
          const Offset(8, 10),
          const Offset(8, -2),
        ]);
        if (card.power == CardPower.annex) {
          trace([const Offset(-4, 4), const Offset(3, 4), const Offset(0, 1)]);
          trace([const Offset(3, 4), const Offset(0, 7)]);
        } else {
          trace([
            const Offset(2, -8),
            const Offset(-3, 0),
            const Offset(2, 2),
            const Offset(-2, 10),
          ]);
          if (card.power == CardPower.siege) {
            trace([
              const Offset(-13, 10),
              const Offset(-13, -9),
              const Offset(-8, -9),
            ]);
            trace([
              const Offset(13, 10),
              const Offset(13, -9),
              const Offset(8, -9),
            ]);
          }
        }
      case CardPower.freeRoad:
        trace([
          const Offset(-10, 10),
          const Offset(5, 2),
          const Offset(-4, -3),
          const Offset(4, -9),
        ]);
        trace([
          const Offset(1, 10),
          const Offset(11, 3),
          const Offset(2, -3),
          const Offset(7, -9),
        ]);
        circle(-8, -8, 2, solid: true);
      case CardPower.freeFort:
        trace([
          const Offset(-10, 9),
          const Offset(-10, -8),
          const Offset(-6, -8),
          const Offset(-6, -4),
          const Offset(-2, -4),
          const Offset(-2, -8),
          const Offset(2, -8),
          const Offset(2, -4),
          const Offset(6, -4),
          const Offset(6, -8),
          const Offset(10, -8),
          const Offset(10, 9),
          const Offset(-10, 9),
        ]);
        trace([
          const Offset(-3, 9),
          const Offset(-3, 2),
          const Offset(3, 2),
          const Offset(3, 9),
        ]);
      case CardPower.portSwap:
        trace([
          const Offset(-11, 3),
          const Offset(11, 3),
          const Offset(7, 8),
          const Offset(-7, 8),
          const Offset(-11, 3),
        ]);
        trace([
          const Offset(1, 3),
          const Offset(1, -10),
          const Offset(-7, 0),
          const Offset(1, 0),
        ]);
        trace([const Offset(4, -6), const Offset(8, 0), const Offset(4, 0)]);
      case CardPower.swap:
      case CardPower.leverageSwap:
        for (final direction in [1.0, -1.0]) {
          canvas.save();
          canvas.scale(direction, direction);
          trace([const Offset(-9, -4), const Offset(9, -4)]);
          trace([const Offset(4, -9), const Offset(9, -4), const Offset(4, 1)]);
          canvas.restore();
        }
      case CardPower.activate:
      case CardPower.promote:
      case CardPower.exhaust:
      case CardPower.massExhaust:
        trace([
          const Offset(-9, -8),
          const Offset(9, -8),
          const Offset(8, 3),
          const Offset(5, 7),
          const Offset(0, 11),
          const Offset(-5, 7),
          const Offset(-8, 3),
          const Offset(-9, -8),
        ]);
        if (card.power == CardPower.promote) {
          trace([const Offset(-4, 2), const Offset(0, -3), const Offset(4, 2)]);
        } else if (card.power == CardPower.activate) {
          trace([const Offset(-4, 0), const Offset(4, 0)]);
          trace([const Offset(0, -4), const Offset(0, 4)]);
        } else {
          trace([const Offset(-4, 0), const Offset(4, 0)]);
          if (card.power == CardPower.massExhaust) {
            trace([const Offset(-13, -4), const Offset(-12, 4)]);
            trace([const Offset(13, -4), const Offset(12, 4)]);
          }
        }
      case CardPower.moveBandit:
        trace([const Offset(0, -10), const Offset(0, 10)]);
        trace([
          const Offset(-9, -7),
          const Offset(5, -7),
          const Offset(10, -3),
          const Offset(5, 1),
          const Offset(-9, 1),
          const Offset(-9, -7),
        ]);
      case CardPower.seizeGood:
        if (card.id == 'sheep-napping') {
          for (final x in [-7.0, -3.0, 2.0]) {
            circle(x, -1, 4, solid: true);
          }
          circle(7, -3, 3, solid: true);
          trace([const Offset(-6, 1), const Offset(-6, 6)]);
          trace([const Offset(2, 1), const Offset(2, 6)]);
        } else {
          trace([
            const Offset(-6, -9),
            const Offset(6, -9),
            const Offset(3, -3),
            const Offset(9, 4),
            const Offset(7, 9),
            const Offset(-7, 9),
            const Offset(-9, 4),
            const Offset(-3, -3),
            const Offset(-6, -9),
          ]);
          trace([const Offset(-3, -3), const Offset(3, -3)]);
          circle(0, 4, 2);
        }
      case CardPower.massRaid:
        trace([
          const Offset(-8, -9),
          const Offset(8, -9),
          const Offset(8, 9),
          const Offset(4, 6),
          const Offset(0, 9),
          const Offset(-4, 6),
          const Offset(-8, 9),
          const Offset(-8, -9),
        ]);
        for (final y in [-5.0, -1.0, 3.0]) {
          trace([Offset(-4, y), Offset(4, y)]);
        }
      case CardPower.setRoll:
        // A die showing five.
        trace([
          const Offset(-9, -9),
          const Offset(9, -9),
          const Offset(9, 9),
          const Offset(-9, 9),
          const Offset(-9, -9),
        ]);
        for (final (x, y) in [(-4.5, -4.5), (4.5, -4.5), (0.0, 0.0)]) {
          circle(x, y, 1.7, solid: true);
        }
        circle(-4.5, 4.5, 1.7, solid: true);
        circle(4.5, 4.5, 1.7, solid: true);
      case CardPower.swapNumbers:
        // Two number tokens trading places.
        circle(-6, -4, 5);
        circle(6, -4, 5);
        trace([const Offset(-8, 6), const Offset(8, 6)]);
        trace([const Offset(5, 3), const Offset(8, 6), const Offset(5, 9)]);
        trace([const Offset(-5, 3), const Offset(-8, 6), const Offset(-5, 9)]);
      case CardPower.turncoat:
        _shield(canvas, line, 0, 0, 1);
        trace([const Offset(-4, 0), const Offset(4, 0)]);
        trace([const Offset(1, -3), const Offset(4, 0), const Offset(1, 3)]);
      case CardPower.rallyAll:
        _shield(canvas, line, -7, 2, .55);
        _shield(canvas, line, 7, 2, .55);
        _shield(canvas, line, 0, -3, .7);
      case CardPower.monopoly:
        // A funnel gathering one good from everyone.
        trace([
          const Offset(-11, -8),
          const Offset(11, -8),
          const Offset(2, 2),
          const Offset(2, 10),
          const Offset(-2, 10),
          const Offset(-2, 2),
          const Offset(-11, -8),
        ]);
        circle(-5, -12, 1.4, solid: true);
        circle(0, -12, 1.4, solid: true);
        circle(5, -12, 1.4, solid: true);
    }
    canvas.restore();
    trace([const Offset(16, 57), const Offset(32, 57)]);
    circle(24, 5, 1.2, solid: true);
    canvas.restore();
  }

  /// A Guard's shield outline centred on ([x], [y]).
  static void _shield(Canvas canvas, Paint line, double x, double y, double k) {
    final path = Path()
      ..addPolygon([
        for (final (px, py) in const [
          (-9.0, -8.0),
          (9.0, -8.0),
          (8.0, 3.0),
          (5.0, 7.0),
          (0.0, 11.0),
          (-5.0, 7.0),
          (-8.0, 3.0),
        ])
          Offset(x + px * k, y + py * k),
      ], true);
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(_CardIllustration oldDelegate) => oldDelegate.card != card;
}
