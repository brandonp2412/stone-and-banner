import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'game_colors.dart';

/// Presentation only: the caller supplies the engine's saved dice result.
class DiceRoll extends StatefulWidget {
  const DiceRoll({
    super.key,
    required this.first,
    required this.second,
    this.onComplete,
  });

  final int first;
  final int second;
  final VoidCallback? onComplete;

  @override
  State<DiceRoll> createState() => _DiceRollState();
}

class _DiceRollState extends State<DiceRoll>
    with SingleTickerProviderStateMixin {
  late final _controller =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 850),
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          if (widget.onComplete != null) {
            widget.onComplete!();
          } else {
            Navigator.of(context).pop();
          }
        }
      });
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.value = 1;
      });
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const colors = [Color(0xffefd6a3), Color(0xff70d8bf)];
    final labelStyle = Theme.of(context).textTheme.headlineSmall?.copyWith(
      color: gameColor(context, Colors.white),
      shadows: Theme.of(context).brightness == Brightness.dark
          ? const [Shadow(blurRadius: 4, color: Colors.black)]
          : null,
    );
    final labelDecoration = BoxDecoration(
      color: gameColor(
        context,
        const Color(0x9914242b),
        light: const Color(0xfffffaf2),
      ),
      borderRadius: BorderRadius.circular(12),
    );
    Widget label(String text) => Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: labelDecoration,
        child: Text(text, style: labelStyle),
      ),
    );

    Widget dice(double t, Widget message) {
      final landed = t >= .65;
      final remaining = landed ? 0.0 : 1 - t / .65;
      final travel = math.pow(remaining, 3).toDouble();
      final height = landed
          ? 0.0
          : 120 * travel -
                48 * remaining * math.sin(t / .65 * math.pi * 3).abs();
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 2; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Transform.translate(
                      offset: Offset((i == 0 ? -180 : 160) * travel, height),
                      child: Transform.rotate(
                        angle: remaining * math.pi * (i == 0 ? 4 : -4),
                        child: RepaintBoundary(
                          child: CustomPaint(
                            size: const Size(64, 64),
                            painter: _DiePainter(switch (true) {
                              _ when !landed =>
                                1 + ((t * 30).floor() + i * 3) % 6,
                              _ => i == 0 ? widget.first : widget.second,
                            }, colors[i]),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          message,
        ],
      );
    }

    // The text is unchanged during flight, and the entire overlay is still
    // once the dice have landed. Keep those subtrees out of the tick rebuild.
    final rolling = label('Rolling…');
    late final settled = dice(
      1,
      label(
        widget.first == 0
            ? 'Awaiting the realm’s roll'
            : '${widget.first} + ${widget.second} = ${widget.first + widget.second}',
      ),
    );
    return Center(
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = _controller.value;
              return t >= .65 ? settled : dice(t, rolling);
            },
          ),
        ),
      ),
    );
  }
}

/// A still die face for static illustrations such as the rulebook.
class DieFace extends StatelessWidget {
  const DieFace(this.value, {super.key, this.size = 28, this.second = false});

  final int value;
  final double size;

  /// Paints the second die's colour, matching the roll overlay.
  final bool second;

  @override
  Widget build(BuildContext context) {
    final face = CustomPaint(
      size: Size.square(size),
      painter: _DiePainter(
        value,
        second ? const Color(0xff70d8bf) : const Color(0xffefd6a3),
      ),
    );
    if (Theme.of(context).brightness == Brightness.dark) return face;
    // Pale faces need an edge to read on light surfaces.
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .22),
        border: Border.all(color: const Color(0x5924383d)),
      ),
      child: face,
    );
  }
}

class _DiePainter extends CustomPainter {
  const _DiePainter(this.value, this.color);
  final int value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final corner = Radius.circular(size.width * .22);
    canvas.drawShadow(
      Path()..addRRect(RRect.fromRectAndRadius(rect, corner)),
      Colors.black,
      size.width / 8,
      true,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, corner),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(color, Colors.white, .3)!, color],
        ).createShader(rect),
    );
    final pips = <Offset>[
      if (value.isOdd) const Offset(.5, .5),
      if (value >= 2) ...[const Offset(.25, .25), const Offset(.75, .75)],
      if (value >= 4) ...[const Offset(.75, .25), const Offset(.25, .75)],
      if (value == 6) ...[const Offset(.25, .5), const Offset(.75, .5)],
    ];
    for (final pip in pips) {
      canvas.drawCircle(
        Offset(pip.dx * size.width, pip.dy * size.height),
        size.width * .065,
        Paint()..color = const Color(0xff14242b),
      );
    }
  }

  @override
  bool shouldRepaint(_DiePainter oldDelegate) =>
      value != oldDelegate.value || color != oldDelegate.color;
}
