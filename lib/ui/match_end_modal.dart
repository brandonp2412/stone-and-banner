import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'game_colors.dart';

import '../engine/match.dart';

/// Full-screen, non-dismissible result ceremony. Pure presentation: no match
/// events, rewards or replay state are changed when it appears or closes.
///
/// Portrait and landscape share one design: the crest art leads, then the
/// outcome, a ranked standings list and the same action set. Landscape places
/// the art beside the content instead of above it.
class MatchEndModal extends StatefulWidget {
  const MatchEndModal({
    super.key,
    required this.state,
    required this.winner,
    required this.victory,
    required this.onReview,
    this.viewerSeat,
    this.onHome,
    this.onPlayAgain,
  });

  final MatchState state;
  final int winner;
  final bool victory;
  final VoidCallback onReview;

  /// The local player's seat, when there is exactly one. Marks their row and,
  /// on defeat, states where they placed.
  final int? viewerSeat;
  final VoidCallback? onHome;
  final VoidCallback? onPlayAgain;

  @override
  State<MatchEndModal> createState() => _MatchEndModalState();
}

class _MatchEndModalState extends State<MatchEndModal>
    with TickerProviderStateMixin {
  late final AnimationController _entrance;
  late final AnimationController _confetti;

  static const gold = Color(0xfff4ce80);
  static const dusk = Color(0xffcba4f6);

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _confetti = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _entrance.value = 1;
      _confetti.value = 1;
    } else if (_entrance.value == 0 && !_entrance.isAnimating) {
      _entrance.forward();
      // One celebratory fall over the art, then stillness. Defeat is quiet.
      if (widget.victory) _confetti.forward();
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    _confetti.dispose();
    super.dispose();
  }

  int get _target => widget.state.balance.renownTarget;

  Color get _panel => gameColor(
    context,
    widget.victory ? const Color(0xff192e38) : const Color(0xff202b3c),
  );

  int _score(int seat) => MatchEngine.score(widget.state, seat);

  /// Winner first, then by score. Equal scores share a rank (1, 2, 2, 4); the
  /// winner's rank is never shared.
  List<(int rank, int seat)> _rankStandings() {
    final seats = List<int>.generate(widget.state.players.length, (s) => s)
      ..sort((a, b) {
        if (a == widget.winner) return -1;
        if (b == widget.winner) return 1;
        final byScore = _score(b).compareTo(_score(a));
        return byScore == 0 ? a.compareTo(b) : byScore;
      });
    final ranked = <(int, int)>[];
    for (final (index, seat) in seats.indexed) {
      final shared = index > 1 && _score(seat) == _score(seats[index - 1]);
      ranked.add((shared ? ranked.last.$1 : index + 1, seat));
    }
    return ranked;
  }

  static String _ordinal(int n) {
    final teen = n % 100 >= 11 && n % 100 <= 13;
    final suffix = teen
        ? 'th'
        : switch (n % 10) {
            1 => 'st',
            2 => 'nd',
            3 => 'rd',
            _ => 'th',
          };
    return '$n$suffix';
  }

  String _detailLine(List<(int, int)> standings) {
    final round = 'Round ${widget.state.round}';
    final viewer = widget.viewerSeat;
    if (!widget.victory && viewer != null && viewer != widget.winner) {
      final rank = standings.firstWhere((r) => r.$2 == viewer).$1;
      return 'You finished ${_ordinal(rank)} of ${standings.length}  ·  $round';
    }
    return '${_score(widget.winner)} / $_target Renown  ·  $round';
  }

  Widget _hero(Color accent, Color panel, {required bool landscape}) {
    final art = Image.asset(
      'assets/art/stone_banner_crest.jpg',
      fit: BoxFit.cover,
      alignment: const Alignment(0, -.25),
      semanticLabel: 'Stone and Banner crest',
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (widget.victory)
          art
        else
          // Muted, cooler crest: the same banner, not flying for you.
          ColorFiltered(
            colorFilter: const ColorFilter.matrix([
              .45, .45, .1, 0, 0, //
              .3, .55, .15, 0, 0, //
              .3, .4, .4, 0, 0, //
              0, 0, 0, 1, 0, //
            ]),
            child: art,
          ),
        if (!widget.victory)
          ColoredBox(color: const Color(0xff2a1f45).withValues(alpha: .35)),
        // Fade the art into the panel so it reads as one surface.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: landscape ? Alignment.centerLeft : Alignment.topCenter,
              end: landscape ? Alignment.centerRight : Alignment.bottomCenter,
              stops: const [.6, 1],
              colors: [panel.withValues(alpha: 0), panel],
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _confetti,
              builder: (context, _) => CustomPaint(
                painter: _HeroConfetti(
                  progress: _confetti.value,
                  active: widget.victory,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 10,
          bottom: 10,
          child: Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: const Color(0xcc0d171d),
              shape: BoxShape.circle,
              border: Border.all(color: gold.withValues(alpha: .7)),
            ),
            child: Icon(
              widget.victory
                  ? Icons.emoji_events_rounded
                  : Icons.shield_moon_rounded,
              size: landscape ? 20 : 22,
              color: widget.victory ? gold : dusk,
            ),
          ),
        ),
      ],
    );
  }

  Widget _header(
    Color accent,
    String winnerName,
    List<(int, int)> standings, {
    required bool compact,
    required bool centered,
  }) {
    final align = centered ? TextAlign.center : TextAlign.start;
    final muted = gameColor(context, const Color(0xffb5c9c8));
    return Column(
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            widget.victory ? 'VICTORY' : 'DEFEAT',
            key: const ValueKey('match-finale-outcome'),
            maxLines: 1,
            style: TextStyle(
              fontSize: compact ? 28 : 38,
              fontWeight: FontWeight.w900,
              letterSpacing: 3,
              height: 1.05,
              color: accent,
            ),
          ),
        ),
        SizedBox(height: compact ? 2 : 6),
        Text(
          '$winnerName claims the realm',
          key: const ValueKey('match-finale-winner'),
          textAlign: align,
          softWrap: true,
          style: TextStyle(
            fontSize: compact ? 14 : 17,
            fontWeight: FontWeight.w800,
            height: 1.2,
            color: gameColor(context, Colors.white),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          _detailLine(standings),
          key: const ValueKey('match-finale-detail'),
          textAlign: align,
          style: TextStyle(fontSize: compact ? 11 : 12.5, color: muted),
        ),
      ],
    );
  }

  Widget _standingRow(Color accent, int rank, int seat, bool compact) {
    final score = _score(seat);
    final winner = seat == widget.winner;
    final you = seat == widget.viewerSeat;
    final ink = gameColor(context, Colors.white);
    final muted = gameColor(context, const Color(0xffafc6c8));
    final strong = winner ? accent : ink;
    final rankSize = compact ? 12.0 : 13.0;
    return Container(
      key: ValueKey('match-finale-standing-$seat'),
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: compact ? 4 : 8),
      decoration: BoxDecoration(
        color: winner ? accent.withValues(alpha: .13) : null,
        borderRadius: BorderRadius.circular(10),
        border: winner
            ? Border.all(color: accent.withValues(alpha: .55))
            : null,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 26,
            child: winner
                ? Icon(Icons.workspace_premium_rounded, size: 18, color: accent)
                : Text(
                    '$rank',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: rankSize,
                      color: muted,
                    ),
                  ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        widget.state.players[seat].id,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: compact ? 12 : 14,
                          fontWeight: winner || you
                              ? FontWeight.w800
                              : FontWeight.w500,
                          color: strong,
                        ),
                      ),
                    ),
                    if (you && !winner) ...[
                      const SizedBox(width: 6),
                      Text(
                        'You',
                        style: TextStyle(
                          fontSize: compact ? 10 : 11,
                          fontWeight: FontWeight.w700,
                          color: muted,
                        ),
                      ),
                    ],
                  ],
                ),
                SizedBox(height: compact ? 3 : 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: (score / _target).clamp(0.0, 1.0),
                    minHeight: compact ? 3 : 4,
                    backgroundColor: muted.withValues(alpha: .18),
                    color: winner ? accent : muted.withValues(alpha: .7),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '$score',
            style: TextStyle(
              fontSize: compact ? 15 : 18,
              fontWeight: FontWeight.w900,
              color: winner ? accent : muted,
            ),
          ),
        ],
      ),
    );
  }

  /// Ranked rows, read top to bottom. With two columns the order runs down
  /// the left column first, so rank still reads in one direction.
  Widget _standings(
    Color accent,
    List<(int, int)> rows,
    bool compact, {
    int columns = 1,
  }) {
    Widget column(Iterable<(int, int)> part) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (rank, seat) in part) ...[
          _standingRow(accent, rank, seat, compact),
          SizedBox(height: compact ? 2 : 4),
        ],
      ],
    );
    if (columns == 1) return column(rows);
    final split = (rows.length / 2).ceil();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: column(rows.take(split))),
        SizedBox(width: compact ? 6 : 8),
        Expanded(child: column(rows.skip(split))),
      ],
    );
  }

  Widget _actions(
    Color accent, {
    required bool compact,
    bool singleRow = false,
  }) {
    final height = compact ? 36.0 : 46.0;
    final secondaryInk = gameColor(context, const Color(0xffdce8e9));
    final secondarySide = BorderSide(
      color: gameColor(context, const Color(0xff6b939a)),
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    final primaryIsReview = widget.onPlayAgain == null;
    Widget label(String text) =>
        Text(text, maxLines: 1, overflow: TextOverflow.fade, softWrap: false);
    final review = Semantics(
      identifier: 'match-finale-review',
      child: primaryIsReview
          ? FilledButton.icon(
              key: const ValueKey('match-finale-review'),
              onPressed: widget.onReview,
              icon: const Icon(Icons.map_outlined, size: 18),
              label: label('View board'),
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: gameColor(context, const Color(0xff17242b)),
                minimumSize: Size.fromHeight(height),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: shape,
              ),
            )
          : OutlinedButton.icon(
              key: const ValueKey('match-finale-review'),
              onPressed: widget.onReview,
              icon: const Icon(Icons.map_outlined, size: 18),
              label: label('View board'),
              style: OutlinedButton.styleFrom(
                foregroundColor: secondaryInk,
                side: secondarySide,
                minimumSize: Size.fromHeight(height),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: shape,
              ),
            ),
    );
    final home = widget.onHome == null
        ? null
        : Semantics(
            identifier: 'match-finale-home',
            child: OutlinedButton.icon(
              key: const ValueKey('match-finale-home'),
              onPressed: widget.onHome,
              icon: const Icon(Icons.home_rounded, size: 18),
              label: label('Home'),
              style: OutlinedButton.styleFrom(
                foregroundColor: secondaryInk,
                side: secondarySide,
                minimumSize: Size.fromHeight(height),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: shape,
              ),
            ),
          );
    final playAgain = widget.onPlayAgain == null
        ? null
        : Semantics(
            identifier: 'match-finale-play-again',
            child: FilledButton.icon(
              key: const ValueKey('match-finale-play-again'),
              onPressed: widget.onPlayAgain,
              icon: const Icon(Icons.replay_rounded, size: 18),
              label: label('Play again'),
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: gameColor(context, const Color(0xff17242b)),
                minimumSize: Size.fromHeight(height),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: shape,
              ),
            ),
          );
    const gap = 12.0;
    if (singleRow) {
      return Row(
        children: [
          if (playAgain != null) ...[
            Expanded(flex: 3, child: playAgain),
            const SizedBox(width: gap),
          ],
          Expanded(flex: 2, child: review),
          if (home != null) ...[
            const SizedBox(width: gap),
            Expanded(flex: 2, child: home),
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (playAgain != null) ...[playAgain, const SizedBox(height: gap)],
        Row(
          children: [
            Expanded(child: review),
            if (home != null) ...[
              const SizedBox(width: gap),
              Expanded(child: home),
            ],
          ],
        ),
      ],
    );
  }

  Widget _portrait(Color accent, String winnerName, List<(int, int)> rows) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              key: const ValueKey('match-finale-portrait-scroll'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: 1.6,
                    child: _hero(accent, _panel, landscape: false),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                    child: _header(
                      accent,
                      winnerName,
                      rows,
                      compact: false,
                      centered: true,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: _standings(accent, rows, false),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: _actions(accent, compact: false),
          ),
        ],
      );

  Widget _landscape(
    Color accent,
    String winnerName,
    List<(int, int)> rows,
    bool compact,
    double width,
  ) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(
        width: math.min(compact ? 170.0 : 240.0, width * .36),
        child: _hero(accent, _panel, landscape: true),
      ),
      Expanded(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 14 : 20,
            compact ? 10 : 18,
            compact ? 14 : 20,
            compact ? 10 : 16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(
                accent,
                winnerName,
                rows,
                compact: compact,
                centered: false,
              ),
              SizedBox(height: compact ? 6 : 12),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final scaler = MediaQuery.textScalerOf(context);
                    final rowHeight =
                        scaler.scale(compact ? 12 : 14) * 1.4 +
                        (compact ? 16 : 27);
                    final oneColumn = rows.length * rowHeight <= box.maxHeight;
                    return SingleChildScrollView(
                      child: _standings(
                        accent,
                        rows,
                        compact,
                        columns: oneColumn ? 1 : 2,
                      ),
                    );
                  },
                ),
              ),
              SizedBox(height: compact ? 6 : 10),
              _actions(accent, compact: compact, singleRow: true),
            ],
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final accent = gameColor(context, widget.victory ? gold : dusk);
    final winnerName = widget.state.players[widget.winner].id;
    final points = _score(widget.winner);
    final rows = _rankStandings();
    final available = MediaQuery.sizeOf(context);
    final portrait =
        available.height > available.width && available.width < 700;
    final compact = available.height < 420;
    final maxWidth = portrait ? 440.0 : 720.0;
    final landscapeHeight = compact ? 300.0 : 400.0;
    final height = portrait
        ? math.min(available.height * .94, available.height - 16)
        : math.min(landscapeHeight, available.height - 16);
    const radius = 18.0;
    return Stack(
      children: [
        ModalBarrier(
          key: const ValueKey('match-finale-barrier'),
          color: gameColor(context, const Color(0xd90a131a)),
          dismissible: false,
        ),
        Center(
          child: AnimatedBuilder(
            animation: _entrance,
            builder: (context, child) {
              final t = Curves.easeOutCubic.transform(_entrance.value);
              return Opacity(
                opacity: _entrance.value.clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(0, 20 * (1 - t)),
                  child: Transform.scale(scale: .94 + .06 * t, child: child),
                ),
              );
            },
            child: Dialog(
              key: const ValueKey('match-finale-dialog'),
              insetPadding: const EdgeInsets.symmetric(horizontal: 10),
              backgroundColor: _panel,
              shadowColor: Colors.black,
              elevation: 12,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(radius),
                side: BorderSide(
                  color: accent.withValues(alpha: .55),
                  width: 1.2,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: maxWidth,
                  maxHeight: height,
                ),
                child: Semantics(
                  label:
                      '${widget.victory ? 'Victory' : 'Defeat'}. '
                      '$winnerName wins with $points renown.',
                  explicitChildNodes: true,
                  child: portrait
                      ? _portrait(accent, winnerName, rows)
                      : _landscape(
                          accent,
                          winnerName,
                          rows,
                          compact,
                          math.min(maxWidth, available.width - 20),
                        ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A single fall of gold leaf over the crest art. Confined to the art so it
/// never crosses text, and finished after one pass.
class _HeroConfetti extends CustomPainter {
  const _HeroConfetti({required this.progress, required this.active});
  final double progress;
  final bool active;

  static const _colors = [Color(0xfff4ce80), Color(0xffffe7b0), Colors.white];

  @override
  void paint(Canvas canvas, Size size) {
    if (!active || progress <= 0 || progress >= 1) return;
    canvas.clipRect(Offset.zero & size);
    const count = 34;
    for (var i = 0; i < count; i++) {
      final lane = (i * .61803398875) % 1.0;
      final delay = (i * .2731) % .45;
      final t = ((progress - delay) / (1 - delay)).clamp(0.0, 1.0);
      if (t <= 0 || t >= 1) continue;
      final fall = Curves.easeIn.transform(t);
      final y = -12 + fall * (size.height + 24);
      final x = lane * size.width + math.sin((t * 3 + i * .7) * math.pi) * 10;
      final fade = switch (t) {
        < .15 => t / .15,
        > .8 => (1 - t) / .2,
        _ => 1.0,
      };
      final paint = Paint()
        ..color = _colors[i % 3].withValues(alpha: .85 * fade);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(t * 9 + i);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: i % 4 == 0 ? 4 : 3,
            height: i % 4 == 0 ? 10 : 7,
          ),
          const Radius.circular(1),
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _HeroConfetti oldDelegate) =>
      progress != oldDelegate.progress || active != oldDelegate.active;
}
