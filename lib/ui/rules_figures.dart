import 'package:material_ui/material_ui.dart';

import '../engine/advanced.dart';
import '../engine/board.dart';
import '../engine/cards.dart';
import '../engine/game.dart';
import '../engine/match.dart';
import 'dice_roll.dart';
import 'game_colors.dart';
import 'labels.dart';
import 'match_screen.dart' show seatColors;
import 'resource_icon.dart';
import 'strategy_card_art.dart';

/// Rulebook illustrations. Every figure repeats facts that the rule text
/// already states, so figures stay out of the semantics tree.

const _art = 'assets/art/tabletop';

Color trackAccent(BuildContext context, StrategyDeck track) => switch (track) {
  StrategyDeck.innovation => gameColor(context, const Color(0xff8ebdff)),
  StrategyDeck.commerce => gameColor(context, const Color(0xff6de0ae)),
  StrategyDeck.governance => gameColor(context, const Color(0xffe5c183)),
};

String _trackName(StrategyDeck track) =>
    '${track.name[0].toUpperCase()}${track.name.substring(1)}';

StrategyCard? _card(String name) {
  for (final track in StrategyDeck.values) {
    for (final card in StrategyCards.deckForVersion(
      track,
      StrategyCards.currentVersion,
    )) {
      if (card.name == name) return card;
    }
  }
  // Counter cards named in older rules text may only exist in legacy decks.
  for (final card in StrategyCards.definitions) {
    if (card.name == name) return card;
  }
  return null;
}

StrategyCard _firstCard(StrategyDeck track) =>
    StrategyCards.deckForVersion(track, StrategyCards.currentVersion).first;

Widget _image(String name, {double width = 40, double? height}) => Image.asset(
  '$_art/$name.webp',
  width: width,
  height: height ?? width,
  fit: BoxFit.contain,
  filterQuality: FilterQuality.medium,
  excludeFromSemantics: true,
);

/// Leading illustration for a rulebook section.
class RuleSectionArt extends StatelessWidget {
  const RuleSectionArt(this.section, {super.key});

  final String section;

  @override
  Widget build(BuildContext context) {
    final deck = section.startsWith('deck-')
        ? StrategyDeck.values.byName(section.substring(5))
        : null;
    final child = switch (section) {
      'setup' => _image('village'),
      'renown' => _image('crownRoad'),
      'harvest' => _image('fields'),
      'bandit' => _image('bandit'),
      'building' => _image('town'),
      'trade' => _image('harbor'),
      'developments' => _image('capital'),
      'guards' => const _GuardToken(strength: 2, color: Color(0xff40d5b4)),
      'invasions' => _image('defense'),
      'reactions' => _GuardToken(strength: 1, color: seatColors[1]),
      'cards' => _CardThumb(_firstCard(StrategyDeck.innovation), width: 28),
      _ when deck != null => _CardThumb(_firstCard(deck), width: 28),
      _ => const SizedBox.shrink(),
    };
    return ExcludeSemantics(
      child: SizedBox.square(dimension: 40, child: Center(child: child)),
    );
  }
}

/// The illustration for one rule entry, or null when it has none.
Widget? ruleFigure(String section, String title) {
  final figure = switch ((section, title)) {
    ('setup', 'Your first two placements') => const _SetupFigure(),
    ('setup', 'What you can do on your turn') => const _TurnFigure(),
    ('renown', 'How to score') => const _ScoreFigure(),
    ('renown', 'Crown Road (longest road)') => const _CrownRoadFigure(),
    ('harvest', 'What each terrain produces') => const _TerrainFigure(),
    ('harvest', 'Collecting a harvest') => const _HarvestFigure(),
    ('harvest', 'Paper, cloth and coin') => const _CommodityFigure(),
    ('harvest', 'Relief after dry rolls') => const _ReliefFigure(),
    ('bandit', 'Discarding goods') => const _DiscardFigure(),
    ('bandit', 'Moving the Bandit and stealing') => const _BanditFigure(),
    ('building', 'Road') => const _CostFigure('road', MatchEngine.roadCost),
    ('building', 'Village') => const _CostFigure(
      'village',
      MatchEngine.villageCost,
    ),
    ('building', 'Town') => const _CostFigure('town', MatchEngine.townCost),
    ('building', 'Capital') => const _CostFigure(
      'capital',
      MatchEngine.capitalCost,
    ),
    ('building', 'Fortification') => const _CostFigure(
      'defense',
      MatchEngine.fortCost,
    ),
    ('trade', 'Bank exchange') => const _ExchangeFigure(),
    ('trade', 'Offers, counteroffers and expiry') => const _OfferFigure(),
    ('developments', 'Unlocking a track') => const _UnlockFigure(),
    ('guards', 'Recruit and activate') => const _RecruitFigure(),
    ('guards', 'Promote, move and displace') => const _RankFigure(),
    ('invasions', 'When the fleet attacks') => const _FleetFigure(),
    ('invasions', 'Defending and earning Guardian’s Honour') =>
      const _DefenceFigure(),
    ('invasions', 'What happens if the defence fails') => const _DamageFigure(),
    ('reactions', 'Intercepting theft') => const _InterceptFigure(),
    ('reactions', 'Countering a Strategy Card') => const _CounterFigure(),
    ('reactions', 'Pledging emergency aid') => const _AidFigure(),
    ('cards', 'Drawing and playing cards') => const _DrawFigure(),
    _ => null,
  };
  return figure == null ? null : ExcludeSemantics(child: figure);
}

/// The development track an entry title introduces, such as Innovation.
StrategyDeck? developmentTrack(String section, String title) {
  if (section != 'developments') return null;
  for (final track in StrategyDeck.values) {
    if (title.startsWith(_trackName(track))) return track;
  }
  return null;
}

/// Track header plus the five tiers as numbered rows in the track colour.
class RuleTierList extends StatelessWidget {
  const RuleTierList({super.key, required this.track, required this.text});

  final StrategyDeck track;
  final String text;

  static const _numerals = ['I', 'II', 'III', 'IV', 'V'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = trackAccent(context, track);
    final lines = [
      for (final line in text.split('\n'))
        if (RegExp(r'^(\d)\. (.*)$', dotAll: true).firstMatch(line)
            case final match?)
          (int.parse(match[1]!), match[2]!),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: _Plate(
            rows: [
              [
                _image(track.sourceLand.name, width: 40),
                _Goods({track.sourceLand.produces!: 1}),
                const _Arrow(),
                _Goods({track.commodity: 1}, size: 24),
                Text(
                  '${_trackName(track)} track',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        for (final (tier, line) in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 30,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: .16),
                    border: Border.all(color: accent.withValues(alpha: .7)),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _numerals[tier - 1],
                    semanticsLabel: 'Tier $tier.',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: accent,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    line,
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Small card illustration beside a Strategy Card entry.
class RuleCardArt extends StatelessWidget {
  const RuleCardArt(this.name, {super.key});

  final String name;

  @override
  Widget build(BuildContext context) {
    final card = _card(name);
    if (card == null) return const SizedBox.shrink();
    return ExcludeSemantics(child: _CardThumb(card, width: 44));
  }
}

class _CardThumb extends StatelessWidget {
  const _CardThumb(this.card, {required this.width});

  final StrategyCard card;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: width * 4 / 3,
    child: StrategyCardArt(card: card),
  );
}

// Building blocks

class _Plate extends StatelessWidget {
  const _Plate({required this.rows});

  final List<List<Widget>> rows;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            // Rows keep their reading order on narrow phones and shrink
            // rather than break an arrow sequence across lines.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                spacing: 10,
                children: [
                  for (final child in rows[i])
                    // Centre connectors on the art, not on art plus caption.
                    if (child is! _Item && rows[i].any((c) => c is _Item))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 20),
                        child: child,
                      )
                    else
                      child,
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// An illustration with a short caption under it.
class _Item extends StatelessWidget {
  const _Item(this.caption, {required this.child, this.color});

  final String caption;
  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        child,
        const SizedBox(height: 4),
        Text(
          caption,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelSmall?.copyWith(
            color: color ?? theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({this.icon = Icons.arrow_forward_rounded});

  final IconData icon;

  @override
  Widget build(BuildContext context) => Icon(
    icon,
    size: 18,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
  );
}

class _Symbol extends StatelessWidget {
  const _Symbol(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.titleMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w700,
    ),
  );
}

/// Goods drawn as one icon per unit, grouped by kind.
class _Goods extends StatelessWidget {
  const _Goods(this.goods, {this.size = 22, this.faded = 0});

  final Map<Resource, int> goods;
  final double size;

  /// How many units at the end of the row to draw as returned.
  final int faded;

  @override
  Widget build(BuildContext context) {
    final units = [
      for (final entry in goods.entries)
        for (var i = 0; i < entry.value; i++) entry.key,
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < units.length; i++)
          Padding(
            padding: EdgeInsets.only(
              left: switch (i) {
                0 => 0,
                _ when units[i] == units[i - 1] => 1,
                _ => 6,
              },
            ),
            child: Opacity(
              opacity: i >= units.length - faded ? .38 : 1,
              child: ResourceIcon(units[i], size: size),
            ),
          ),
      ],
    );
  }
}

class _Seat extends StatelessWidget {
  const _Seat(this.seat);

  final int seat;
  static const size = 20.0;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: seatColors[seat],
      shape: BoxShape.circle,
      border: Border.all(color: const Color(0xff182a32), width: 2),
    ),
    child: Text(
      '${seat + 1}',
      style: TextStyle(
        fontSize: size * .5,
        height: 1,
        fontWeight: FontWeight.w800,
        color: const Color(0xff102028),
      ),
    ),
  );
}

/// A Guard as it appears on the board: a seat-coloured disc showing its
/// strength. Without a colour it is shown rested: a dark disc with a thin
/// grey ring.
class _GuardToken extends StatelessWidget {
  const _GuardToken({required this.strength, this.color, this.size = 26});

  final int strength;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xff0f1c22);
    final active = color != null;
    final accent = color ?? const Color(0xff879699);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: active ? accent : const Color(0xff1d2c33),
        shape: BoxShape.circle,
        border: Border.all(
          color: active ? ink : accent,
          width: size * (active ? .067 : .09),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x59000000),
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Text(
        '$strength',
        style: TextStyle(
          fontSize: size * .5,
          height: 1,
          fontWeight: FontWeight.w800,
          color: active ? ink : accent,
        ),
      ),
    );
  }
}

/// Art with a round value badge on its lower right.
class _Badged extends StatelessWidget {
  const _Badged({required this.child, required this.badge});

  final Widget child;
  final String badge;

  @override
  Widget build(BuildContext context) {
    final gold = gameColor(context, const Color(0xffe5c183));
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          right: -6,
          bottom: -4,
          child: Container(
            constraints: const BoxConstraints(minWidth: 22),
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 5),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: gold,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: const Color(0xff182a32), width: 2),
            ),
            child: Text(
              badge,
              style: TextStyle(
                fontSize: 12,
                height: 1,
                fontWeight: FontWeight.w800,
                color: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xff182a32)
                    : Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Dice extends StatelessWidget {
  const _Dice(this.first, this.second, {this.total = true});

  final int first;
  final int second;
  final bool total;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      DieFace(first, size: 26),
      const SizedBox(width: 6),
      DieFace(second, size: 26, second: true),
      if (total) ...[const SizedBox(width: 8), _Symbol('= ${first + second}')],
    ],
  );
}

class _Fleet extends StatelessWidget {
  const _Fleet(this.strength);

  final int strength;

  @override
  Widget build(BuildContext context) {
    final red = gameColor(context, const Color(0xffff977f));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: red.withValues(alpha: .14),
        border: Border.all(color: red.withValues(alpha: .8)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.sailing_rounded, size: 18, color: red),
          const SizedBox(width: 4),
          Text(
            '$strength',
            style: TextStyle(fontWeight: FontWeight.w800, color: red),
          ),
        ],
      ),
    );
  }
}

// Figures

class _SetupFigure extends StatelessWidget {
  const _SetupFigure();

  @override
  Widget build(BuildContext context) {
    Widget order(List<int> seats) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < seats.length; i++) ...[
          if (i > 0)
            Icon(
              Icons.chevron_right_rounded,
              size: 14,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          _Seat(seats[i]),
        ],
      ],
    );
    return _Plate(
      rows: [
        [
          _Item('First pass', child: order(const [0, 1, 2])),
          const _Arrow(),
          _Item(
            'Free Village + Road',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _image('village0', width: 40),
                _image('road', width: 40, height: 20),
              ],
            ),
          ),
        ],
        [
          _Item('Second pass', child: order(const [2, 1, 0])),
          const _Arrow(),
          _Item(
            'Free Town + Road',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _image('town0', width: 40),
                _image('road', width: 40, height: 20),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _TurnFigure extends StatelessWidget {
  const _TurnFigure();

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return _Plate(
      rows: [
        [
          const _Item('Roll', child: _Dice(4, 2, total: false)),
          const _Arrow(),
          _Item(
            'Act in any order',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                for (final icon in const [
                  Icons.route,
                  Icons.swap_horiz_rounded,
                  Icons.upgrade,
                  Icons.style_outlined,
                ])
                  Icon(icon, size: 22, color: ink),
              ],
            ),
          ),
          const _Arrow(),
          _Item(
            'End Turn',
            child: Icon(Icons.skip_next_rounded, size: 26, color: ink),
          ),
        ],
      ],
    );
  }
}

class _ScoreFigure extends StatelessWidget {
  const _ScoreFigure();

  @override
  Widget build(BuildContext context) {
    final gold = gameColor(context, const Color(0xffe5c183));
    return _Plate(
      rows: [
        [
          _Item(
            'Village',
            child: _Badged(badge: '1', child: _image('village0')),
          ),
          _Item(
            'Town',
            child: _Badged(badge: '2', child: _image('town0')),
          ),
          _Item(
            'Capital',
            child: _Badged(badge: '4', child: _image('capital0')),
          ),
          _Item(
            'Crown Road',
            child: _Badged(badge: '2', child: _image('crownRoad')),
          ),
          const _Arrow(),
          _Item(
            'Renown wins',
            color: gold,
            child: Container(
              width: 44,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: gold, width: 2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '17',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: gold,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _CrownRoadFigure extends StatelessWidget {
  const _CrownRoadFigure();

  @override
  Widget build(BuildContext context) => _Plate(
    rows: [
      [
        _Item(
          'Five or more Roads in a row',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 5; i++)
                Transform.rotate(
                  angle: i.isEven ? -.5 : .5,
                  child: _image('road', width: 28, height: 14),
                ),
            ],
          ),
        ),
        const _Arrow(),
        _Item(
          'Crown Road',
          child: _Badged(badge: '+2', child: _image('crownRoad', width: 44)),
        ),
      ],
    ],
  );
}

class _TerrainFigure extends StatelessWidget {
  const _TerrainFigure();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final land in Land.values)
          Container(
            width: 100,
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: .55,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              children: [
                _image(land.name, width: 52),
                const SizedBox(height: 4),
                Text(
                  terrainLabel(land),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (land.produces case final good?) ...[
                      ResourceIcon(good, size: 18),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      land.produces?.displayName ?? 'No goods',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _HarvestFigure extends StatelessWidget {
  const _HarvestFigure();

  @override
  Widget build(BuildContext context) => _Plate(
    rows: [
      [
        const _Item('Roll', child: _Dice(3, 5)),
        const _Arrow(),
        _Item(
          'Every matching tile',
          child: _Badged(badge: '8', child: _image('fields', width: 44)),
        ),
      ],
      [
        for (final (name, count) in const [
          ('village0', 1),
          ('town0', 2),
          ('capital0', 3),
        ])
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _image(name, width: 36),
              const SizedBox(width: 4),
              _Goods({Resource.wheat: count}, size: 18),
            ],
          ),
      ],
    ],
  );
}

class _CommodityFigure extends StatelessWidget {
  const _CommodityFigure();

  @override
  Widget build(BuildContext context) => _Plate(
    rows: [
      [
        for (final track in StrategyDeck.values)
          _Item(
            _trackName(track),
            color: trackAccent(context, track),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _image(track.sourceLand.name, width: 30),
                const SizedBox(width: 4),
                ResourceIcon(track.sourceLand.produces!, size: 20),
                const _Arrow(),
                ResourceIcon(track.commodity, size: 22),
              ],
            ),
          ),
      ],
    ],
  );
}

class _ReliefFigure extends StatelessWidget {
  const _ReliefFigure();

  @override
  Widget build(BuildContext context) => _Plate(
    rows: [
      [
        _Item(
          'Three rolls with nothing',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              for (final value in const [2, 5, 3])
                Opacity(opacity: .45, child: DieFace(value, size: 22)),
            ],
          ),
        ),
        const _Arrow(),
        const _Item('Relief', child: _Goods({Resource.wheat: 1}, size: 26)),
      ],
    ],
  );
}

class _DiscardFigure extends StatelessWidget {
  const _DiscardFigure();

  @override
  Widget build(BuildContext context) => _Plate(
    rows: [
      [
        const _Item('No harvest', child: _Dice(3, 4)),
        const _Arrow(),
        const _Item(
          'Over the safe size: return half',
          child: _Goods(
            {
              Resource.wood: 2,
              Resource.wheat: 2,
              Resource.wool: 1,
              Resource.ore: 2,
              Resource.brick: 2,
              Resource.cloth: 1,
            },
            size: 18,
            faded: 5,
          ),
        ),
      ],
    ],
  );
}

class _BanditOnTile extends StatelessWidget {
  const _BanditOnTile({this.size = 52});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Opacity(opacity: .6, child: _image('fields', width: size)),
        _image('bandit', width: size * .62),
      ],
    ),
  );
}

class _BanditFigure extends StatelessWidget {
  const _BanditFigure();

  @override
  Widget build(BuildContext context) => const _Plate(
    rows: [
      [
        _Item('Tile pays nothing', child: _BanditOnTile()),
        _Arrow(),
        _Item(
          'Rob one rival',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Seat(1),
              SizedBox(width: 6),
              _Goods({Resource.ore: 1}),
              _Arrow(),
              _Seat(0),
            ],
          ),
        ),
      ],
    ],
  );
}

class _CostFigure extends StatelessWidget {
  const _CostFigure(this.art, this.cost);

  final String art;
  final Map<Resource, int> cost;

  @override
  Widget build(BuildContext context) => _Plate(
    rows: [
      [_image(art, width: 52, height: 42), const _Symbol('='), _Goods(cost)],
    ],
  );
}

class _ExchangeFigure extends StatelessWidget {
  const _ExchangeFigure();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget rate(Widget lead, String label, Map<Resource, int> give) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(width: 40, child: Center(child: lead)),
        const SizedBox(width: 8),
        SizedBox(
          width: 116,
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        _Goods(give, size: 20),
        const _Arrow(),
        const _Goods({Resource.ore: 1}, size: 20),
      ],
    );
    return _Plate(
      rows: [
        [
          rate(
            Icon(
              Icons.account_balance_outlined,
              size: 26,
              color: theme.colorScheme.onSurface,
            ),
            'Bank 4:1',
            const {Resource.wood: 4},
          ),
        ],
        [
          rate(_image('harbor', width: 40), 'General dock 3:1', const {
            Resource.brick: 3,
          }),
        ],
        [
          rate(_image('harbor', width: 40), 'Wheat dock 2:1', const {
            Resource.wheat: 2,
          }),
        ],
      ],
    );
  }
}

class _OfferFigure extends StatelessWidget {
  const _OfferFigure();

  @override
  Widget build(BuildContext context) => _Plate(
    rows: [
      [
        const _Item(
          'Your offer',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Seat(0),
              SizedBox(width: 6),
              _Goods({Resource.wood: 2}),
            ],
          ),
        ),
        const _Arrow(icon: Icons.swap_horiz_rounded),
        const _Item(
          'Their goods',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Goods({Resource.ore: 1}),
              SizedBox(width: 6),
              _Seat(1),
            ],
          ),
        ),
        _Item(
          'Expires at turn end',
          child: Icon(
            Icons.hourglass_bottom_rounded,
            size: 22,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ],
  );
}

class _UnlockFigure extends StatelessWidget {
  const _UnlockFigure();

  @override
  Widget build(BuildContext context) => _Plate(
    rows: [
      [
        for (final track in StrategyDeck.values)
          _Item(
            _trackName(track),
            color: trackAccent(context, track),
            child: SizedBox(
              width: 64,
              height: 48,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    top: 0,
                    child: _image(track.sourceLand.name, width: 46),
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: _image('town0', width: 32),
                  ),
                ],
              ),
            ),
          ),
      ],
    ],
  );
}

class _RecruitFigure extends StatelessWidget {
  const _RecruitFigure();

  @override
  Widget build(BuildContext context) => _Plate(
    rows: [
      [
        _Item(
          'Recruit, inactive',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              const _GuardToken(strength: 1),
              _Goods(MatchEngine.recruitCost, size: 20),
            ],
          ),
        ),
        const _Arrow(),
        _Item(
          'Activate later',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              _GuardToken(strength: 1, color: seatColors[0]),
              _Goods(MatchEngine.activateCost, size: 20),
            ],
          ),
        ),
      ],
    ],
  );
}

class _RankFigure extends StatelessWidget {
  const _RankFigure();

  @override
  Widget build(BuildContext context) => _Plate(
    rows: [
      [
        for (final rank in GuardRank.values) ...[
          if (rank.index > 0) const _Arrow(),
          _Item(
            '${rank.name[0].toUpperCase()}${rank.name.substring(1)}',
            child: SizedBox(
              width: 40,
              height: 38,
              child: Center(
                child: _GuardToken(
                  strength: rank.strength,
                  color: seatColors[0],
                  size: 24.0 + rank.index * 7,
                ),
              ),
            ),
          ),
        ],
      ],
    ],
  );
}

class _FleetFigure extends StatelessWidget {
  const _FleetFigure();

  @override
  Widget build(BuildContext context) {
    final gold = gameColor(context, const Color(0xffffd08a));
    final red = gameColor(context, const Color(0xffff977f));
    return _Plate(
      rows: [
        [
          _Item(
            'Invasion after six rounds',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                for (var i = 0; i < 5; i++)
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: gold.withValues(alpha: .25 + i * .12),
                      shape: BoxShape.circle,
                      border: Border.all(color: gold),
                    ),
                  ),
                Icon(Icons.sailing_rounded, size: 22, color: red),
              ],
            ),
          ),
        ],
        [
          _Item('Town +1', child: _image('town0', width: 36)),
          _Item('Capital +1', child: _image('capital0', width: 36)),
          const _Arrow(),
          const _Item('Fleet strength', child: _Fleet(2)),
        ],
      ],
    );
  }
}

class _DefenceFigure extends StatelessWidget {
  const _DefenceFigure();

  @override
  Widget build(BuildContext context) => _Plate(
    rows: [
      [
        _Item(
          'Active Guards',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              _GuardToken(strength: 2, color: seatColors[0]),
              _GuardToken(strength: 1, color: seatColors[1]),
              _GuardToken(strength: 1, color: seatColors[2]),
            ],
          ),
        ),
        const _Symbol('+'),
        _Item('Fort', child: _image('defense', width: 32)),
        const _Symbol('+'),
        const _Item('Aid', child: _Goods({Resource.wheat: 1}, size: 24)),
        const _Symbol('='),
        const _Item('Fleet held', child: _Fleet(5)),
      ],
    ],
  );
}

class _DamageFigure extends StatelessWidget {
  const _DamageFigure();

  @override
  Widget build(BuildContext context) {
    final red = gameColor(context, const Color(0xffff977f));
    Widget downgrade(String from, String to) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _image(from, width: 38),
        Icon(Icons.trending_down_rounded, size: 20, color: red),
        _image(to, width: 38),
      ],
    );
    return _Plate(
      rows: [
        [
          _Item(
            'Fort falls first',
            child: Stack(
              alignment: Alignment.center,
              children: [
                Opacity(opacity: .5, child: _image('defense', width: 36)),
                Icon(Icons.close_rounded, size: 30, color: red),
              ],
            ),
          ),
          _Item('Capital to Town', child: downgrade('capital0', 'town0')),
          _Item('Town to Village', child: downgrade('town0', 'village0')),
        ],
      ],
    );
  }
}

class _InterceptFigure extends StatelessWidget {
  const _InterceptFigure();

  @override
  Widget build(BuildContext context) => _Plate(
    rows: [
      [
        const _Item('Bandit strikes', child: _BanditOnTile(size: 44)),
        const _Arrow(),
        _Item(
          'Corner Guard',
          child: _GuardToken(strength: 1, color: seatColors[0]),
        ),
        const _Arrow(),
        const _Item(
          'Goods kept',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _GuardToken(strength: 1),
              SizedBox(width: 6),
              _Goods({Resource.ore: 1}),
            ],
          ),
        ),
      ],
    ],
  );
}

class _CounterFigure extends StatelessWidget {
  const _CounterFigure();

  @override
  Widget build(BuildContext context) => _Plate(
    rows: [
      [
        for (final name in const ['Boundary Dispute', 'Defection'])
          if (_card(name) case final card?)
            _Item(name, child: _CardThumb(card, width: 36)),
      ],
    ],
  );
}

class _AidFigure extends StatelessWidget {
  const _AidFigure();

  @override
  Widget build(BuildContext context) => _Plate(
    rows: [
      [
        const _Goods({Resource.wheat: 1}),
        const _Symbol('+1'),
        const SizedBox(width: 8),
        const _Goods({Resource.ore: 1}),
        const _Symbol('+2'),
        const _Arrow(),
        _Item(
          'Up to +2 per raid',
          child: Icon(
            Icons.shield_outlined,
            size: 24,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ],
    ],
  );
}

class _DrawFigure extends StatelessWidget {
  const _DrawFigure();

  @override
  Widget build(BuildContext context) => _Plate(
    rows: [
      [
        for (final track in StrategyDeck.values)
          _Item(
            _trackName(track),
            color: trackAccent(context, track),
            child: DieFace(track.index + 1, size: 26),
          ),
        _Item(
          'No draw',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 3,
            children: [
              for (final value in const [4, 5, 6])
                Opacity(opacity: .45, child: DieFace(value, size: 20)),
            ],
          ),
        ),
      ],
    ],
  );
}
