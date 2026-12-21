import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'game_colors.dart';

/// A contextual explanation that leaves the surrounding layout in place.
class FocusHint extends StatefulWidget {
  const FocusHint({
    super.key,
    required this.target,
    required this.onOpen,
    required this.onDismiss,
    required this.title,
    required this.explanation,
    this.actionLabel = 'Got it',
  });
  final String title, explanation, actionLabel;
  final GlobalKey target;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  @override
  State<FocusHint> createState() => _FocusHintState();
}

class _FocusHintState extends State<FocusHint>
    with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
  );
  late final _opacity = _fade.drive(CurveTween(curve: Curves.easeOut));
  late final _cardSlide = _opacity.drive(
    Tween(begin: const Offset(0, .04), end: Offset.zero),
  );
  Rect? _target;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_target != null && MediaQuery.disableAnimationsOf(context)) {
      _fade.value = 1;
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  void _measure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = widget.target.currentContext?.findRenderObject();
      final overlay = context.findRenderObject();
      if (target is! RenderBox || overlay is! RenderBox || !target.hasSize) {
        return;
      }
      final rect =
          (target.localToGlobal(Offset.zero, ancestor: overlay) & target.size)
              .inflate(5);
      if (rect == _target) return;
      final firstMeasurement = _target == null;
      setState(() => _target = rect);
      if (MediaQuery.disableAnimationsOf(context)) {
        _fade.value = 1;
      } else if (firstMeasurement) {
        _fade.forward();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    _measure();
    final target = _target;
    if (target == null) return const AbsorbPointer(child: SizedBox.expand());
    return LayoutBuilder(
      builder: (context, bounds) {
        final padding = MediaQuery.paddingOf(context);
        final landscape =
            bounds.maxHeight < 500 || target.height > bounds.maxHeight / 2;
        final width = math.min(landscape ? 288.0 : 340.0, bounds.maxWidth - 32);
        final above = target.center.dy > bounds.maxHeight / 2;
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: () {},
                child: CustomPaint(
                  // A group fade here would rasterize the entire screen into
                  // an offscreen buffer while gameplay is animating underneath.
                  painter: _FocusPainter(target, _opacity),
                ),
              ),
            ),
            Positioned.fromRect(
              rect: target,
              child: Semantics(
                label: widget.actionLabel,
                button: true,
                child: GestureDetector(
                  onTap: widget.onOpen,
                  behavior: HitTestBehavior.opaque,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            Positioned(
              left:
                  (landscape ? target.right + 16 : target.center.dx - width / 2)
                      .clamp(16.0, bounds.maxWidth - width - 16),
              width: width,
              top: switch (true) {
                _ when landscape => padding.top + 16,
                _ =>
                  above ? null : math.max(padding.top + 16, target.bottom + 16),
              },
              bottom: switch (true) {
                _ when landscape => null,
                _ =>
                  above
                      ? math.max(
                          padding.bottom + 16,
                          bounds.maxHeight - target.top + 16,
                        )
                      : null,
              },
              child: SlideTransition(
                position: _cardSlide,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.max(100, switch (true) {
                      _ when landscape =>
                        bounds.maxHeight - padding.vertical - 32,
                      _ =>
                        above
                            ? target.top - padding.top - 32
                            : bounds.maxHeight -
                                  target.bottom -
                                  padding.bottom -
                                  32,
                    }),
                  ),
                  child: Material(
                    elevation: 12,
                    color: gameColor(context, const Color(0xff20363e)),
                    borderRadius: BorderRadius.circular(16),
                    child: SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    widget.title,
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w600,
                                      color: gameColor(
                                        context,
                                        const Color(0xffefd6a3),
                                      ),
                                    ),
                                  ),
                                ),
                                Semantics(
                                  identifier: 'hint-dismiss',
                                  child: IconButton(
                                    key: ValueKey('hint-dismiss'),
                                    tooltip: 'Dismiss hint',
                                    onPressed: widget.onDismiss,
                                    icon: const Icon(Icons.close, size: 20),
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              widget.explanation,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.4,
                                color: gameColor(
                                  context,
                                  const Color(0xffdce8e9),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerRight,
                              child: Semantics(
                                identifier: 'hint-action',
                                child: FilledButton(
                                  key: ValueKey('hint-action'),
                                  onPressed: widget.onOpen,
                                  child: Text(widget.actionLabel),
                                ),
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
        );
      },
    );
  }
}

class _FocusPainter extends CustomPainter {
  _FocusPainter(this.target, this.opacity) : super(repaint: opacity);
  final Rect target;
  final Animation<double> opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = opacity.value;
    if (alpha == 0) return;
    final backdrop = Path()..addRect(Offset.zero & size);
    final focus = RRect.fromRectAndRadius(target, const Radius.circular(10));
    const backdropColor = Color(0xb8101e25);
    final hole = Path()..addRRect(focus);
    canvas.drawPath(
      Path.combine(PathOperation.difference, backdrop, hole),
      Paint()..color = backdropColor.withValues(alpha: backdropColor.a * alpha),
    );
    canvas.drawRRect(
      focus,
      Paint()
        ..color = const Color(0xffefd6a3).withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_FocusPainter oldDelegate) =>
      oldDelegate.target != target || oldDelegate.opacity != opacity;
}
