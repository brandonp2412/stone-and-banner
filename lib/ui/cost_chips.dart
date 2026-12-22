import 'package:material_ui/material_ui.dart';

import '../engine/board.dart';
import 'game_colors.dart';
import 'labels.dart';
import 'resource_icon.dart';

/// Ink for a good the player is short of.
Color shortageColor(BuildContext context) =>
    gameColor(context, const Color(0xffffb199), light: const Color(0xff93272b));

/// A cost with one chip per good. Goods the player is short of turn coral and
/// show how many they have, such as 1/3.
class CostChips extends StatelessWidget {
  const CostChips(
    this.cost, {
    super.key,
    required this.stores,
    this.label,
    this.names = false,
  });

  final Map<Resource, int> cost;
  final Map<Resource, int> stores;

  /// Says what the cost buys when one button covers several purchases.
  final String? label;

  /// Adds the name of each good when they all fit on one line.
  final bool names;

  static const _style = TextStyle(fontSize: 12, height: 1.2);
  static const _strong = TextStyle(
    fontSize: 12,
    height: 1.2,
    fontWeight: FontWeight.w700,
  );
  static const _gap = 4.0;
  static const _padding = 5.0;

  String _amount(Resource good, int need) {
    final have = stores[good] ?? 0;
    return have < need ? '$have/$need' : '$need';
  }

  bool _namesFit(BuildContext context, double maxWidth) {
    final scaler = MediaQuery.textScalerOf(context);
    final base = DefaultTextStyle.of(context).style;
    double measure(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: base.merge(style)),
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    var width = 0.0;
    for (final MapEntry(key: good, value: need) in cost.entries) {
      width +=
          measure(_amount(good, need), _strong) +
          measure(good.displayName, _style) +
          scaler.scale(15) +
          2 * (_padding + 1 + _gap) +
          _gap;
    }
    return width <= maxWidth;
  }

  @override
  Widget build(BuildContext context) {
    if (!names) return _chips(context, false);
    return LayoutBuilder(
      builder: (context, constraints) =>
          _chips(context, _namesFit(context, constraints.maxWidth)),
    );
  }

  Widget _chips(BuildContext context, bool showNames) {
    final muted = gameColor(context, const Color(0xffadc4c6));
    final chips = Wrap(
      spacing: _gap,
      runSpacing: _gap,
      children: [
        for (final MapEntry(key: good, value: need) in cost.entries)
          _chip(context, good, need, showNames, muted),
      ],
    );
    final label = this.label;
    if (label == null) return chips;
    // The label keeps its own column, so chips that wrap line up under the
    // first chip instead of under the label.
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: MediaQuery.textScalerOf(context).scale(60),
          ),
          child: Padding(
            // Matches the padding and border above the text in a chip.
            padding: const EdgeInsets.only(top: 3),
            child: Text(label, style: _style.copyWith(color: muted)),
          ),
        ),
        const SizedBox(width: _gap),
        Flexible(child: chips),
      ],
    );
  }

  Widget _chip(
    BuildContext context,
    Resource good,
    int need,
    bool showName,
    Color muted,
  ) {
    final have = stores[good] ?? 0;
    final short = have < need;
    final coral = shortageColor(context);
    return Semantics(
      label: '$need ${good.displayName}${short ? ', you have $have' : ''}',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: _padding,
            vertical: 2,
          ),
          decoration: BoxDecoration(
            color: short
                ? coral.withValues(alpha: .14)
                : gameColor(
                    context,
                    const Color(0xff263d45),
                    light: const Color(0xffe6dfd2),
                  ),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: short
                  ? coral.withValues(alpha: .6)
                  : gameColor(
                      context,
                      const Color(0xff40565b),
                    ).withValues(alpha: .6),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _amount(good, need),
                style: _strong.copyWith(
                  color: short
                      ? coral
                      : gameColor(context, const Color(0xffdce8e9)),
                ),
              ),
              const SizedBox(width: _gap),
              ResourceIcon(
                good,
                size: MediaQuery.textScalerOf(context).scale(15),
              ),
              if (showName) ...[
                const SizedBox(width: _gap),
                Text(
                  good.displayName,
                  style: _style.copyWith(color: short ? coral : muted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
