part of 'match_screen.dart';

const seatColors = [
  Color(0xff40d5b4),
  Color(0xffffc477),
  Color(0xffd5a6f7),
  Color(0xff8ebdff),
  Color(0xffff8299),
  Color(0xffe4df75),
];
const landColors = [
  Color(0xff437c60),
  Color(0xffb46c4d),
  Color(0xffb9a05e),
  Color(0xff90ab61),
  Color(0xff8395a2),
  Color(0xff81705c),
];

final _tabletopArt = <String, ui.Image>{};
final _tabletopRevision = ValueNotifier(0);
Future<void>? _tabletopLoad;

Future<void> loadTabletopArt() => _tabletopLoad ??= _loadTabletopArt();

Future<void> _loadTabletopArt() async {
  final names = [
    for (final land in Land.values) land.name,
    'road',
    'bandit',
    'harbor',
    'village',
    'town',
    'crownRoad',
    'defense',
    for (final structure in Structure.values)
      for (var seat = 0; seat < seatColors.length; seat++)
        '${structure.name}$seat',
  ];
  await Future.wait(
    names.map((name) async {
      final data = await rootBundle.load('assets/art/tabletop/$name.webp');
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      try {
        _tabletopArt[name] = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    }),
  );
  _tabletopRevision.value++;
}

void _paintTabletop(Canvas canvas, ui.Image image, Rect bounds) {
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    bounds,
    Paint()..filterQuality = FilterQuality.medium,
  );
}

Rect _spriteBounds(ui.Image image, Offset center, double width) =>
    Rect.fromCenter(
      center: center,
      width: width,
      height: width * image.height / image.width,
    );

Widget _tabletopIcon(String name, double size) => ValueListenableBuilder<int>(
  valueListenable: _tabletopRevision,
  builder: (context, revision, child) => RawImage(
    image: _tabletopArt[name],
    width: size,
    height: size,
    fit: BoxFit.contain,
    filterQuality: FilterQuality.medium,
  ),
);

/// The shared tabletop projection used for painting, hit testing and target lists.
class BoardGeometry {
  BoardGeometry(this.size);
  final Size size;
  static const horizontalScale = 1.28;
  static const verticalScale = .72;
  static const rim = 6.0;

  // Portrait has room for a more top-down table. Change the hex geometry
  // rather than scaling the canvas, so artwork and pieces stay isotropic.
  bool get isPortrait => size.height > size.width * 1.10;
  // Wide phone screens have unused water to the left and right. Expand
  // the table projection there while keeping circular markers isotropic.
  double get horizontalFactor => isPortrait
      ? 1.0
      : horizontalScale +
            .20 * ((size.aspectRatio - 2.0) / 1.0).clamp(0.0, 1.0);
  double get verticalFactor => isPortrait ? 1.10 : verticalScale;

  double get radius {
    if (isPortrait) {
      return math.min(
        size.width / (9.4 * horizontalFactor),
        math.max(1, size.height - 112) / (8 * verticalFactor),
      );
    }
    // Landscape boards fill the height, bar a thin rim. Ports on the top
    // and bottom coasts sit on their own side where the water runs out.
    return math.min(
      size.width / (9.2 * horizontalFactor),
      math.max(1, size.height - 2 * rim) / (8 * verticalFactor),
    );
  }

  static Rect terrainSourceRect(Rect source, Size destination) {
    final crop = source.deflate(source.shortestSide * .12);
    final fitted = applyBoxFit(BoxFit.cover, crop.size, destination);
    return Alignment.center.inscribe(fitted.source, crop);
  }

  Offset get center => Offset(size.width / 2, size.height / 2);
  Offset vertex(BoardVertex p) =>
      center +
      Offset(p.x * radius * horizontalFactor, p.y * radius * verticalFactor);
  Offset tile(HexCoord p) =>
      center +
      Offset(
        math.sqrt(3) * radius * (p.q + p.r / 2) * horizontalFactor,
        1.5 * radius * p.r * verticalFactor,
      );
}

/// True when [badge] overlaps the terrain hexagon drawn around [tileCenter].
/// Hexagons are scaled anisotropically like the rest of the table
/// projection, so the separating-axis test runs in unscaled hex space.
/// Touching edges without overlap is allowed.
bool rectOverlapsTerrainHex(BoardGeometry g, Rect badge, Offset tileCenter) {
  final sx = g.radius * g.horizontalFactor;
  final sy = g.radius * g.verticalFactor;
  final center = Offset(
    (badge.center.dx - tileCenter.dx) / sx,
    (badge.center.dy - tileCenter.dy) / sy,
  );
  final hw = badge.width / 2 / sx;
  final hh = badge.height / 2 / sy;
  final rect = [
    center + Offset(-hw, -hh),
    center + Offset(hw, -hh),
    center + Offset(hw, hh),
    center + Offset(-hw, hh),
  ];
  final hex = [
    for (var n = 0; n < 6; n++)
      Offset(
        math.cos((n * 60 - 30) * math.pi / 180),
        math.sin((n * 60 - 30) * math.pi / 180),
      ),
  ];
  for (final shape in [hex, rect]) {
    for (var i = 0; i < shape.length; i++) {
      final edge = shape[(i + 1) % shape.length] - shape[i];
      final axis = Offset(-edge.dy, edge.dx);
      double project(Offset p) => p.dx * axis.dx + p.dy * axis.dy;
      var lo = double.infinity;
      var hi = -double.infinity;
      for (final p in hex) {
        final v = project(p);
        if (v < lo) lo = v;
        if (v > hi) hi = v;
      }
      var rectLo = double.infinity;
      var rectHi = -double.infinity;
      for (final p in rect) {
        final v = project(p);
        if (v < rectLo) rectLo = v;
        if (v > rectHi) rectHi = v;
      }
      if (hi <= rectLo || rectHi <= lo) return false;
    }
  }
  return true;
}

Rect _siteSpriteBounds(BoardGeometry g, Offset c, Site site) {
  final size = g.size;
  final sprite = _tabletopArt['${site.structure.name}${site.owner}'];
  final width = switch (site.structure) {
    Structure.village => (g.radius * .54).clamp(28.0, 60.0),
    Structure.town => (g.radius * .68).clamp(35.0, 76.0),
    Structure.capital => (g.radius * .82).clamp(43.0, 90.0),
  };
  final height = sprite == null
      ? width * .75
      : width * sprite.height / sprite.width;
  // Keep the original building footprint anchored to the junction; the
  // new stone base and contact shadow extend below that footprint.
  final originalHeight = sprite != null && site.structure != Structure.village
      ? height * (sprite.height - 18) / sprite.height
      : height;
  final anchor = sprite == null
      ? .25
      : switch (site.structure) {
          Structure.village => .12,
          Structure.town => .20,
          Structure.capital => .24,
        };
  final center = Offset(
    c.dx.clamp(width / 2, math.max(width / 2, size.width - width / 2)),
    (c.dy - originalHeight * anchor + (height - originalHeight) / 2).clamp(
      height / 2,
      math.max(height / 2, size.height - height / 2),
    ),
  );
  return Rect.fromCenter(center: center, width: width, height: height);
}

Path _terrainHex(BoardGeometry g, Offset c) {
  final radius = g.radius;
  final hex = Path();
  for (var n = 0; n < 6; n++) {
    final angle = (n * 60 - 30) * math.pi / 180;
    final p =
        c +
        Offset(
          radius * math.cos(angle) * g.horizontalFactor,
          radius * math.sin(angle) * g.verticalFactor,
        );
    if (n == 0) {
      hex.moveTo(p.dx, p.dy);
    } else {
      hex.lineTo(p.dx, p.dy);
    }
  }
  hex.close();

  return hex;
}

typedef _TerrainSurface = ({
  Board board,
  Size size,
  double pixelRatio,
  int artRevision,
});

// Repaint boundaries retain the display list, so an animated frame can still
// rasterize every terrain clip and texture. Keep a viewport-sized image of
// the static terrain to composite under the changing pieces and effects.
class _TerrainLayer extends StatefulWidget {
  const _TerrainLayer({
    required this.surface,
    required this.banditTargeting,
    required this.banditTile,
  });

  final _TerrainSurface surface;
  final bool banditTargeting;
  final int banditTile;

  @override
  State<_TerrainLayer> createState() => _TerrainLayerState();
}

class _TerrainLayerState extends State<_TerrainLayer> {
  // Hot-seat handoffs remount the map. Retain the last static surface across
  // those remounts, with separate image handles for the cache and each layer.
  static (_TerrainSurface, ui.Image)? _recent;

  ui.Image? _image;
  bool _rasterizing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_rasterize());
  }

  @override
  void didUpdateWidget(_TerrainLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.surface == widget.surface) return;
    _image?.dispose();
    _image = null;
    unawaited(_rasterize());
  }

  Future<void> _rasterize() async {
    if (_rasterizing) return;
    final surface = widget.surface;
    if (_recent case (final cachedSurface, final image)
        when cachedSurface == surface) {
      setState(() => _image = image.clone());
      return;
    }
    final size = surface.size;
    if (surface.artRevision == 0 || size.isEmpty || !size.isFinite) return;
    _rasterizing = true;
    final recorder = ui.PictureRecorder();
    final width = (size.width * surface.pixelRatio).ceil();
    final height = (size.height * surface.pixelRatio).ceil();
    final canvas = Canvas(recorder)
      ..scale(width / size.width, height / size.height);
    _TerrainPainter(surface.board, false, 0).paint(canvas, size);
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(width, height);
      if (mounted && widget.surface == surface) {
        _recent?.$2.dispose();
        _recent = (surface, image.clone());
        setState(() => _image = image);
      } else {
        image.dispose();
      }
    } on Exception {
      // Keep drawing the terrain directly if this renderer cannot cache it.
    } finally {
      picture.dispose();
      _rasterizing = false;
      if (mounted && widget.surface != surface) unawaited(_rasterize());
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      isComplex: _image == null || widget.banditTargeting,
      painter: _TerrainPainter(
        widget.surface.board,
        widget.banditTargeting,
        widget.banditTile,
        image: widget.banditTargeting ? null : _image,
      ),
    ),
  );
}

class _TerrainPainter extends CustomPainter {
  _TerrainPainter(
    this.board,
    this.banditTargeting,
    this.banditTile, {
    this.image,
  }) : super(repaint: _tabletopRevision);

  final Board board;
  final bool banditTargeting;
  final int banditTile;
  final ui.Image? image;

  @override
  void paint(Canvas canvas, Size size) {
    if (image case final cached?) {
      _paintTabletop(canvas, cached, Offset.zero & size);
      return;
    }
    final g = BoardGeometry(size);
    for (var i = 0; i < board.tiles.length; i++) {
      final tile = board.tiles[i];
      final c = g.tile(tile.position);
      final hex = _terrainHex(g, c);
      final base = landColors[tile.land.index];
      canvas.drawPath(hex, Paint()..color = base);
      final terrain = _tabletopArt[tile.land.name];
      canvas.save();
      canvas.clipPath(hex);
      if (terrain != null) {
        // Terrain is scenery, not a game piece. Blend it into the land
        // colour and crop out the decorative tile frame so adjacent hexes
        // share a single, quiet boundary.
        final source = Rect.fromLTWH(
          0,
          0,
          terrain.width.toDouble(),
          terrain.height.toDouble(),
        );
        final bounds = hex.getBounds();
        canvas.drawImageRect(
          terrain,
          BoardGeometry.terrainSourceRect(source, bounds.size),
          bounds,
          Paint()
            ..filterQuality = FilterQuality.medium
            ..color = const Color(0x88ffffff),
        );
      } else {
        _Painter._terrain(canvas, c, g.radius, tile.land, g);
      }
      canvas.restore();
      canvas.drawPath(
        hex,
        Paint()
          ..color = const Color(0xff263b36).withValues(alpha: .8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1,
      );
      if (banditTargeting && i != banditTile) {
        canvas.drawPath(
          hex,
          Paint()
            ..color = const Color(0xffdce9b0)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_TerrainPainter old) =>
      !identical(old.board, board) ||
      old.image != image ||
      old.banditTargeting != banditTargeting ||
      (banditTargeting && old.banditTile != banditTile);
}

// Board painters repaint on every animation frame; keep the label layouts.
final _boardLabels = LaidOutTextCache(capacity: 256);

/// A Guard token: a small seat-coloured disc with its strength. A rested
/// Guard keeps its owner's colour as a thin ring and numeral on a dark disc,
/// so it stays attributable while clearly reading as inactive.
void _paintGuard(Canvas canvas, Offset c, GuardPiece guard, Color seat) {
  const radius = 9.0;
  const ink = Color(0xff0f1c22);
  canvas.drawCircle(
    c + const Offset(0, 1),
    radius + .5,
    Paint()
      ..color = const Color(0x73000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6),
  );
  if (guard.active) {
    canvas.drawCircle(c, radius, Paint()..color = seat);
    canvas.drawCircle(
      c,
      radius - 1.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8
        ..color = const Color(0x40ffffff),
    );
    canvas.drawCircle(
      c,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = ink,
    );
    _paintBoardLabel(canvas, '${guard.rank.strength}', c, 10.5, ink);
  } else {
    canvas.drawCircle(c, radius, Paint()..color = const Color(0xff1d2c33));
    canvas.drawCircle(
      c,
      radius - .8,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = seat,
    );
    _paintBoardLabel(canvas, '${guard.rank.strength}', c, 10.5, seat);
  }
}

void _paintBoardLabel(
  Canvas canvas,
  String value,
  Offset c,
  double size,
  Color color,
) {
  TextPainter layout() => TextPainter(
    text: TextSpan(
      text: value,
      style: TextStyle(
        color: color,
        fontSize: size,
        fontFamily: 'NotoSans',
        fontWeight: FontWeight.w800,
      ),
    ),
    textDirection: TextDirection.ltr,
  );
  // Fading labels are rare and brief; their changing ink is not cached.
  if (color.a < 1) {
    final p = layout()..layout();
    p.paint(canvas, c - Offset(p.width / 2, p.height / 2));
    p.dispose();
    return;
  }
  final p = _boardLabels.get((value, size, color), layout);
  p.paint(canvas, c - Offset(p.width / 2, p.height / 2));
}

// Each stationary token is rasterized at its actual physical-pixel position.
// Reusing these exact sprites preserves the original vector ink, gradients
// and shadow while avoiding repeated offscreen blur passes during a roll.
class _ProductionAtlas {
  const _ProductionAtlas(this.image, this.cell, this.ratio, this.origins);
  final ui.Image image;
  final int cell;
  final double ratio;
  final Map<int, Offset> origins;
  static const columns = 5;

  _ProductionAtlas clone() =>
      _ProductionAtlas(image.clone(), cell, ratio, origins);

  Rect _source(int index) => Rect.fromLTWH(
    (index % columns * cell).toDouble(),
    (index ~/ columns * cell).toDouble(),
    cell.toDouble(),
    cell.toDouble(),
  );

  void paint(Canvas canvas, List<int> indices) {
    if (indices.isEmpty) return;
    canvas.drawAtlas(
      image,
      [
        for (final index in indices)
          ui.RSTransform(
            1 / ratio,
            0,
            origins[index]!.dx / ratio,
            origins[index]!.dy / ratio,
          ),
      ],
      [for (final index in indices) _source(index)],
      null,
      null,
      null,
      Paint()..filterQuality = FilterQuality.none,
    );
  }

  void paintShadow(Canvas canvas, Offset center, double tokenRadius) {
    final extent = cell / ratio * tokenRadius / baseTokenRadius;
    canvas.drawImageRect(
      image,
      _source(origins.length),
      Rect.fromCenter(center: center, width: extent, height: extent),
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  double get baseTokenRadius => (cell - 4) / ratio * .30;
}

class _ProductionLayer extends StatefulWidget {
  const _ProductionLayer({
    required this.state,
    required this.size,
    required this.pixelRatio,
    required this.pulse,
  });
  final MatchState state;
  final Size size;
  final double pixelRatio;
  final Animation<double> pulse;

  @override
  State<_ProductionLayer> createState() => _ProductionLayerState();
}

class _ProductionLayerState extends State<_ProductionLayer> {
  static ((Board, Size, double), _ProductionAtlas)? _recent;

  _ProductionAtlas? _atlas;
  bool _rasterizing = false;
  (Board, Size, double) get _surface =>
      (widget.state.board, widget.size, widget.pixelRatio);

  @override
  void initState() {
    super.initState();
    unawaited(_rasterize());
  }

  @override
  void didUpdateWidget(_ProductionLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.state.board, oldWidget.size, oldWidget.pixelRatio) ==
        _surface) {
      return;
    }
    _atlas?.image.dispose();
    _atlas = null;
    unawaited(_rasterize());
  }

  Future<void> _rasterize() async {
    if (_rasterizing) return;
    final surface = _surface;
    if (_recent case (final cachedSurface, final atlas)
        when cachedSurface == surface) {
      setState(() => _atlas = atlas.clone());
      return;
    }
    final (board, size, ratio) = surface;
    final geometry = BoardGeometry(size);
    final radius = geometry.radius;
    if (!radius.isFinite || radius <= 0 || !ratio.isFinite || ratio <= 0) {
      return;
    }
    final cell = (radius * ratio).ceil() + 4;
    if (cell > 768) return;
    _rasterizing = true;
    final origins = <int, Offset>{};
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const columns = _ProductionAtlas.columns;
    for (var i = 0; i < board.tiles.length; i++) {
      final tile = board.tiles[i];
      final center = geometry.tile(tile.position) * ratio;
      final origin = Offset(
        center.dx.floorToDouble() - cell ~/ 2,
        center.dy.floorToDouble() - cell ~/ 2,
      );
      origins[i] = origin;
      final number = tile.productionNumber;
      if (number == null) continue;
      canvas.save();
      canvas.translate(
        i % columns * cell + center.dx - origin.dx,
        i ~/ columns * cell + center.dy - origin.dy,
      );
      canvas.scale(ratio);
      _paintProductionToken(canvas, Offset.zero, radius, number, 0);
      canvas.restore();
    }
    final shadow = board.tiles.length;
    canvas.save();
    canvas.translate(
      (shadow % columns + .5) * cell,
      (shadow ~/ columns + .5) * cell,
    );
    canvas.scale(ratio);
    _paintProductionShadow(canvas, Offset.zero, (cell - 4) / ratio * .30);
    canvas.restore();
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(
        cell * columns,
        cell * ((shadow + columns) ~/ columns),
      );
      if (mounted && _surface == surface) {
        final atlas = _ProductionAtlas(image, cell, ratio, origins);
        _recent?.$2.image.dispose();
        _recent = (surface, atlas.clone());
        setState(() => _atlas = atlas);
      } else {
        image.dispose();
      }
    } on Exception {
      // Keep the vector fallback on renderers that cannot rasterize pictures.
    } finally {
      picture.dispose();
      _rasterizing = false;
      if (mounted && _surface != surface) unawaited(_rasterize());
    }
  }

  @override
  void dispose() {
    _atlas?.image.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      RepaintBoundary(
        child: CustomPaint(
          painter: _ProductionPainter(widget.state, atlas: _atlas),
        ),
      ),
      RepaintBoundary(
        child: CustomPaint(
          key: const ValueKey('board-production-pulse'),
          painter: _ProductionPainter(
            widget.state,
            numberPulse: widget.pulse,
            atlas: _atlas,
          ),
        ),
      ),
    ],
  );
}

class _ProductionPainter extends CustomPainter {
  _ProductionPainter(this.state, {this.numberPulse, this.atlas})
    : super(repaint: numberPulse);

  final MatchState state;
  final Animation<double>? numberPulse;
  final _ProductionAtlas? atlas;

  @override
  void paint(Canvas canvas, Size size) {
    final g = BoardGeometry(size);
    final cached = <int>[];
    for (var i = 0; i < state.board.tiles.length; i++) {
      final tile = state.board.tiles[i];
      final c = g.tile(tile.position), radius = g.radius;
      if (tile.productionNumber case final int number) {
        final activated =
            tile.productionNumber == state.dice && i != state.banditTile;
        if (activated != (numberPulse != null)) continue;
        final pulseProgress = numberPulse?.value ?? 1.0;
        final pulse = pulseProgress < 1
            ? math.sin(pulseProgress * math.pi).abs()
            : 0.0;
        final atlas = this.atlas;
        if (pulse == 0 && atlas != null) {
          cached.add(i);
        } else {
          _paintProductionToken(canvas, c, radius, number, pulse, atlas: atlas);
        }
      }
    }
    atlas?.paint(canvas, cached);
  }

  @override
  bool shouldRepaint(_ProductionPainter old) =>
      !identical(old.state.board, state.board) ||
      old.state.dice != state.dice ||
      old.state.banditTile != state.banditTile ||
      old.numberPulse != numberPulse ||
      old.atlas != atlas;
}

void _paintProductionToken(
  Canvas canvas,
  Offset c,
  double radius,
  int number,
  double pulse, {
  _ProductionAtlas? atlas,
}) {
  if (pulse > 0) {
    canvas.drawCircle(
      c,
      radius * (.38 + .19 * pulse),
      Paint()
        ..color = const Color(0xffffed92).withValues(alpha: .44 * pulse)
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * (.045 + .055 * pulse),
    );
  }
  final tokenRadius = radius * (.30 + .045 * pulse);
  final face = Rect.fromCircle(center: c, radius: tokenRadius);
  if (atlas == null) {
    _paintProductionShadow(canvas, c, tokenRadius);
  } else {
    atlas.paintShadow(canvas, c, tokenRadius);
  }
  canvas.drawCircle(
    c,
    tokenRadius,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xffccae79), Color(0xff62482d)],
      ).createShader(face),
  );
  canvas.drawCircle(
    c,
    tokenRadius * .89,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(-.38, -.52),
        radius: 1.1,
        stops: const [0, .55, 1],
        colors: [
          const Color(0xfffff9e9),
          Color.lerp(const Color(0xfff0dfb7), const Color(0xffffedb0), pulse)!,
          Color.lerp(const Color(0xffccaa71), const Color(0xffecc267), pulse)!,
        ],
      ).createShader(face),
  );
  canvas.drawArc(
    Rect.fromCircle(center: c, radius: tokenRadius * .86),
    math.pi * 1.02,
    math.pi * .71,
    false,
    Paint()
      ..color = const Color(0xaafff4d8)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = tokenRadius * .04,
  );

  _paintProductionInk(canvas, c, radius, number, pulse);
}

// Keep the number and pips vector-sharp even at fractional pixel positions.
void _paintProductionInk(
  Canvas canvas,
  Offset c,
  double radius,
  int number,
  double pulse,
) {
  final tokenRadius = radius * (.30 + .045 * pulse);
  final ink = number == 6 || number == 8
      ? const Color(0xff9e3028)
      : const Color(0xff2e271e);
  // Keep the number steady and let the token face carry the pulse.
  final baseRadius = radius * .30;
  _paintBoardLabel(
    canvas,
    '$number',
    c - Offset(0, baseRadius * .18),
    baseRadius * 1.32,
    ink,
  );
  final pips = 6 - (7 - number).abs();
  final pipPaint = Paint()..color = ink;
  for (var dot = 0; dot < pips; dot++) {
    canvas.drawCircle(
      c + Offset((dot - (pips - 1) / 2) * tokenRadius * .25, tokenRadius * .49),
      tokenRadius * .083,
      pipPaint,
    );
  }
}

void _paintProductionShadow(Canvas canvas, Offset c, double tokenRadius) {
  canvas.drawCircle(
    c + Offset(tokenRadius * .06, tokenRadius * .17),
    tokenRadius,
    Paint()
      ..color = const Color(0x881c170f)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, tokenRadius * .12),
  );
}

class _Painter extends CustomPainter {
  _Painter(
    this.targets,
    this.mode,
    this.selectedGuard, {
    required this.roadReveal,
    required this.roadBreak,
    required this.brokenRoads,
    required this.roadBreakVertex,
    required this.roadCelebration,
    required this.highlightedRoads,
    this.showTargets = true,
    this.hoveredRoad,
    this.cardRoadTargets = const {},
    this.cardVertexTargets = const {},
    this.cardTileTargets = const {},
    this.animatedRoad,
    this.animatedRoadStart,
  }) : super(
         repaint: Listenable.merge([
           roadReveal,
           roadCelebration,
           roadBreak,
           _tabletopRevision,
         ]),
       );
  final _BoardLegalTargets targets;
  MatchState get state => targets.state;
  final bool showTargets;
  final int? hoveredRoad;
  final Set<int> cardRoadTargets, cardVertexTargets, cardTileTargets;
  final _Move mode;
  final int? selectedGuard;
  final int? animatedRoad;
  final int? animatedRoadStart;
  final Animation<double> roadReveal;
  final Animation<double> roadBreak;
  final List<int> brokenRoads;
  final int? roadBreakVertex;
  final Animation<double> roadCelebration;
  final List<int> highlightedRoads;

  late final Set<int> _legalVertices = switch (true) {
    _ when !showTargets => const <int>{},
    _ => switch (mode) {
      _Move.inspect => targets.junctions,
      _Move.village => targets.villages.toSet(),
      _Move.upgrade => targets.upgrades.toSet(),
      _Move.fortify => {
        for (final v in state.sites.keys)
          if (MatchEngine.legalFort(state, v)) v,
      },
      _Move.recruit => targets.recruits.toSet(),
      _Move.activate => {
        for (final v in state.guards.keys)
          if (MatchEngine.legalActivate(state, v)) v,
      },
      _Move.promote => {
        for (final v in state.guards.keys)
          if (MatchEngine.legalPromote(state, v)) v,
      },
      _Move.guardMove =>
        selectedGuard == null
            ? {
                for (final v in state.guards.keys)
                  if (state.guards[v]!.owner == state.active &&
                      state.guards[v]!.active &&
                      state.guards[v]!.actedTurn != state.turnSerial &&
                      MatchEngine.legalGuardDestinations(state, v).isNotEmpty)
                    v,
              }
            : MatchEngine.legalGuardDestinations(state, selectedGuard!).toSet(),
      _ => <int>{},
    },
  };

  @override
  void paint(Canvas canvas, Size size) {
    final g = BoardGeometry(size);
    // Only preview the edge under the pointer; previews are not built roads.
    final legalRoads = showTargets && hoveredRoad != null
        ? <int>{hoveredRoad!}
        : <int>{};
    for (final e in state.topology.edges) {
      final owner = state.roads[e.id];
      if (owner == null && !legalRoads.contains(e.id)) continue;
      final reversed = e.id == animatedRoad && animatedRoadStart == e.b;
      final a = g.vertex(state.topology.vertices[reversed ? e.b : e.a]);
      final b = g.vertex(state.topology.vertices[reversed ? e.a : e.b]);
      if (owner == null) {
        // A dotted, translucent candidate can never be mistaken for a built road.
        final delta = b - a;
        final length = delta.distance;
        for (var d = 3.0; d < length - 2; d += 12) {
          canvas.drawCircle(
            a + delta * (d / length),
            2.8,
            Paint()..color = const Color(0xffb3ffe5).withValues(alpha: .72),
          );
        }
        final midpoint = (a + b) / 2;
        canvas.drawCircle(
          midpoint,
          9,
          Paint()..color = const Color(0xff142e35).withValues(alpha: .9),
        );
        canvas.drawCircle(
          midpoint,
          9,
          Paint()
            ..color = const Color(0xffb3ffe5)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
        _paintBoardLabel(canvas, '+', midpoint, 10, const Color(0xffb3ffe5));
        continue;
      }
      final building = e.id == animatedRoad && roadReveal.value < 1;
      final tip = building ? Offset.lerp(a, b, roadReveal.value)! : b;
      // A single ownership stripe reads more clearly than a patterned
      // cobblestone sprite, especially when several routes meet.
      canvas.drawLine(
        a,
        tip,
        Paint()
          ..color = const Color(0xff1b2834)
          ..strokeWidth = 9
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        a,
        tip,
        Paint()
          ..color = seatColors[owner]
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round,
      );
      if (building) {
        canvas.drawCircle(
          tip,
          3.5 + 3 * (1 - roadReveal.value),
          Paint()..color = const Color(0xffffe6a5),
        );
      }
    }
    // Reveal the awarded continuous route in sequence, without game events.
    final celebration = roadCelebration.value;
    if (celebration > 0 && celebration < .80) {
      final fade = ((.80 - celebration) / .20).clamp(0.0, 1.0);
      final paint = Paint()
        ..color = const Color(0xffffe8a7).withValues(alpha: .75 * fade)
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round;
      final route = highlightedRoads;
      for (var index = 0; index < route.length; index++) {
        final edge = state.topology.edges[route[index]];
        final a = g.vertex(state.topology.vertices[edge.a]);
        final b = g.vertex(state.topology.vertices[edge.b]);
        final progress = ((celebration * 1.8 * route.length) - index).clamp(
          0.0,
          1.0,
        );
        if (progress <= 0) continue;
        canvas.drawLine(a, Offset.lerp(a, b, progress)!, paint);
      }
    }
    if (roadBreak.value > 0 && roadBreak.value < 1 && roadBreakVertex != null) {
      final t = roadBreak.value;
      final paint = Paint()
        ..color = const Color(0xffff554e).withValues(alpha: (1 - t) * .9)
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round;
      for (final id in brokenRoads) {
        final edge = state.topology.edges[id];
        final a = g.vertex(state.topology.vertices[edge.a]);
        final b = g.vertex(state.topology.vertices[edge.b]);
        final drift = Offset(0, 18 * t * t);
        canvas.drawLine(a + drift, Offset.lerp(a, b, .42)! + drift, paint);
        canvas.drawLine(Offset.lerp(a, b, .58)! + drift, b + drift, paint);
      }
      final c = g.vertex(state.topology.vertices[roadBreakVertex!]);
      final radius = 12 + 22 * t;
      canvas.drawCircle(
        c,
        radius,
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
      canvas.drawLine(c + const Offset(-8, -14), c + const Offset(3, 0), paint);
      canvas.drawLine(c + const Offset(3, 0), c + const Offset(-3, 4), paint);
      canvas.drawLine(c + const Offset(-3, 4), c + const Offset(8, 14), paint);
    }
    // Every junction is legal at the start of a match. Use restrained
    // markers so that dozens of bright dots do not overpower the hexes.
    final setupVillage = state.phase == MatchPhase.setupVillage;
    for (final v in state.topology.vertices) {
      final c = g.vertex(v);
      if (_legalVertices.contains(v.id)) {
        canvas.drawCircle(
          c,
          math.max(setupVillage ? 4 : 5, g.radius * (setupVillage ? .12 : .16)),
          Paint()
            ..color = const Color(0xffaeffdf)
                .withValues(alpha: setupVillage ? .12 : .20),
        );
        canvas.drawCircle(
          c,
          math.max(
            setupVillage ? 2.6 : 3.5,
            g.radius * (setupVillage ? .075 : .10),
          ),
          Paint()
            ..color = const Color(0xfff6fff0)
                .withValues(alpha: setupVillage ? .88 : 1),
        );
      }
      final site = state.sites[v.id];
      if (site == null) continue;
      final sprite = _tabletopArt['${site.structure.name}${site.owner}'];
      final bounds = _siteSpriteBounds(g, c, site);
      if (state.fortified.contains(v.id)) {
        final halo = bounds.inflate(10);
        canvas.drawOval(
          halo,
          Paint()
            ..shader = const RadialGradient(
              colors: [Color(0xfffff1ae), Color(0xe6ffcb54), Color(0x00ffab26)],
              stops: [0, .48, 1],
            ).createShader(halo),
        );
      }
      if (sprite != null) {
        _paintTabletop(canvas, sprite, bounds);
      } else {
        final building = RRect.fromRectAndRadius(
          bounds,
          const Radius.circular(3),
        );
        canvas.drawRRect(building, Paint()..color = const Color(0xff20313b));
        canvas.drawRRect(
          building.deflate(2),
          Paint()..color = seatColors[site.owner],
        );
      }
      if (state.reaverScars.contains(v.id)) {
        _paintBoardLabel(
          canvas,
          '!',
          c + Offset(bounds.width * .45, bounds.height * .2),
          14,
          const Color(0xffec6757),
        );
      }
    }
    for (final entry in state.guards.entries) {
      _paintGuard(
        canvas,
        g.vertex(state.topology.vertices[entry.key]),
        entry.value,
        seatColors[entry.value.owner],
      );
    }
    // Targets get a soft glow rather than heavy rings, so the pieces and
    // their ownership colours stay readable. Only the candidate set is
    // painted.
    const highlight = Color(0xffffe092);
    for (final edgeId in cardRoadTargets) {
      final edge = state.topology.edges[edgeId];
      final a = g.vertex(state.topology.vertices[edge.a]);
      final b = g.vertex(state.topology.vertices[edge.b]);
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = highlight.withValues(alpha: .32)
          ..strokeWidth = 12
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        a + (b - a) * .18,
        b - (b - a) * .18,
        Paint()
          ..color = highlight
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
    }
    for (final vertex in cardVertexTargets) {
      final spot = g.vertex(state.topology.vertices[vertex]);
      final radius = math.max(18.0, g.radius * .5);
      canvas.drawCircle(
        spot,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              highlight.withValues(alpha: .62),
              highlight.withValues(alpha: .3),
              highlight.withValues(alpha: 0),
            ],
            stops: const [0, .62, 1],
          ).createShader(Rect.fromCircle(center: spot, radius: radius)),
      );
      canvas.drawCircle(
        spot,
        radius * .6,
        Paint()
          ..color = highlight
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
    }
    for (final tile in cardTileTargets) {
      final spot = g.tile(state.board.tiles[tile].position);
      final radius = g.radius * .6;
      canvas.drawCircle(
        spot,
        radius,
        Paint()..color = highlight.withValues(alpha: .2),
      );
      canvas.drawCircle(
        spot,
        radius,
        Paint()
          ..color = highlight.withValues(alpha: .7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  // Geometric marks are fixed decorations for each terrain.
  // They never read or advance the match's random event stream.
  static void _terrain(
    Canvas canvas,
    Offset c,
    double r,
    Land land,
    BoardGeometry g,
  ) {
    final resource = switch (land) {
      Land.woodland => Resource.wood,
      Land.clayBeds => Resource.brick,
      Land.fields => Resource.wheat,
      Land.meadows => Resource.wool,
      Land.ridges => Resource.ore,
      Land.barren => null,
    };
    if (resource == null) return;
    for (final side in [-1.0, 1.0]) {
      paintResourceIcon(
        canvas,
        c + Offset(side * r * .60 * g.horizontalFactor, 0),
        r * .42,
        resource,
      );
    }
  }

  bool _sameTargets(Set<int> a, Set<int> b) =>
      a.length == b.length && a.containsAll(b);

  // Inventory and offer changes only affect this layer when they change
  // which junctions are highlighted.
  bool _samePieces(MatchState before, MatchState after) =>
      identical(before.board, after.board) &&
      identical(before.topology, after.topology) &&
      mapEquals(before.roads, after.roads) &&
      mapEquals(before.sites, after.sites) &&
      mapEquals(before.guards, after.guards) &&
      _sameTargets(before.fortified, after.fortified) &&
      _sameTargets(before.reaverScars, after.reaverScars);

  @override
  bool shouldRepaint(_Painter old) =>
      (!identical(old.state, state) &&
          (!_samePieces(old.state, state) ||
              (showTargets &&
                  !_sameTargets(old._legalVertices, _legalVertices)) ||
              (state.phase == MatchPhase.setupVillage) !=
                  (old.state.phase == MatchPhase.setupVillage))) ||
      old.mode != mode ||
      old.showTargets != showTargets ||
      old.hoveredRoad != hoveredRoad ||
      !_sameTargets(old.cardRoadTargets, cardRoadTargets) ||
      !_sameTargets(old.cardVertexTargets, cardVertexTargets) ||
      !_sameTargets(old.cardTileTargets, cardTileTargets) ||
      old.selectedGuard != selectedGuard ||
      old.animatedRoad != animatedRoad ||
      old.animatedRoadStart != animatedRoadStart ||
      old.roadReveal != roadReveal ||
      old.roadBreak != roadBreak ||
      old.roadBreakVertex != roadBreakVertex ||
      !identical(old.brokenRoads, brokenRoads) ||
      old.roadCelebration != roadCelebration ||
      !identical(old.highlightedRoads, highlightedRoads);
}

// A blocked roll shakes the bandit without redrawing the roads and pieces.
class _BanditPainter extends CustomPainter {
  _BanditPainter(this.board, this.tile, this.motion, this.humiliatedTile)
    : super(repaint: Listenable.merge([motion, _tabletopRevision]));

  final Board board;
  final int tile;
  final Animation<double> motion;
  final int? humiliatedTile;

  @override
  void paint(Canvas canvas, Size size) {
    final geometry = BoardGeometry(size);
    final center = geometry.tile(board.tiles[tile].position);
    final radius = geometry.radius;
    // Keep the production number unobscured; shame the bandit whenever
    // the blocked number rolls or a guard stops a theft.
    final bandit = board.tiles[tile].productionNumber == null
        ? center
        : center + Offset(radius * .51, -radius * .29);
    final progress = motion.value;
    final humiliation = humiliatedTile == tile && progress < 1
        ? math.sin(progress * math.pi).abs()
        : 0.0;
    canvas.save();
    canvas.translate(
      bandit.dx +
          math.sin(progress * math.pi * 12) * radius * .12 * humiliation,
      bandit.dy + radius * .08 * humiliation,
    );
    canvas.rotate(math.sin(progress * math.pi * 7) * .24 * humiliation);
    canvas.scale(1 + .23 * humiliation, 1 - .32 * humiliation);
    final sprite = _tabletopArt['bandit'];
    if (sprite != null) {
      _paintTabletop(
        canvas,
        sprite,
        _spriteBounds(sprite, Offset.zero, radius * .42),
      );
    } else {
      canvas.drawCircle(
        Offset.zero,
        radius * .22,
        Paint()..color = const Color(0xff262d37),
      );
      _paintBoardLabel(canvas, 'B', Offset.zero, radius * .22, Colors.white);
    }
    canvas.restore();
    if (humiliation > .03) {
      canvas.drawCircle(
        bandit,
        radius * (.25 + humiliation * .18),
        Paint()
          ..color = const Color(0xffff6565).withValues(alpha: humiliation)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5,
      );
      final stamp = Rect.fromCenter(
        center:
            bandit + Offset(-radius * .20, -radius * (.34 + .08 * humiliation)),
        width: radius * 1.22,
        height: radius * .37,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(stamp, const Radius.circular(6)),
        Paint()
          ..color = const Color(0xff9a292c)
              .withValues(alpha: .95 * humiliation),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(stamp, const Radius.circular(6)),
        Paint()
          ..color = const Color(0xffffefbf).withValues(alpha: humiliation)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      _paintBoardLabel(
        canvas,
        'NOPE!',
        stamp.center,
        radius * .27,
        Colors.white.withValues(alpha: humiliation),
      );
    }
  }

  @override
  bool shouldRepaint(_BanditPainter old) =>
      !identical(old.board, board) ||
      old.tile != tile ||
      old.motion != motion ||
      old.humiliatedTile != humiliatedTile;
}

// Docks depend on board geometry, icon art and the buildings that stand on
// the coast. Keep them out of the display list rebuilt by road previews and
// board-piece animations.
class _DockPainter extends CustomPainter {
  _DockPainter(
    this.board,
    this.topology, {
    this.raidHud,
    this.sites = const {},
    this.controls = const [],
    this.labels = true,
    this.light = false,
  }) : super(
         repaint: Listenable.merge([resourceIconStyle, resourceIconsRevision]),
       );

  final Board board;
  final BoardTopology topology;

  /// The pinned raid HUD card in map coordinates. Badges that would be
  /// drawn behind it move to the nearest water spot that clears the card
  /// without landing on the board.
  final Rect? raidHud;

  /// Buildings on the board. A badge never sits on top of one.
  final Map<int, Site> sites;

  /// Buttons laid over the map, in map coordinates. A badge never sits
  /// behind one.
  final List<Rect> controls;

  /// Whether this layer paints the badges, drawn over the pieces, or the
  /// trading-edge marks, drawn under them so roads and buildings stay on
  /// top.
  final bool labels;

  /// Whether the map sits in the light theme, where pale water needs a
  /// darker mark to read.
  final bool light;

  /// Each dock's trading edge, the piers marking it and its badge, placed
  /// one after another so a badge that had to move never lands on one placed
  /// before it.
  List<({Offset start, Offset end, Rect badge, bool resource, bool piers})>
  _layouts(BoardGeometry g, Size size) {
    final onBoard = _boardContains(g, board);
    final scale = _badgeScale(g);
    final edges = [
      for (final dock in topology.docks)
        (
          a: g.vertex(topology.vertices[dock.edge.a]),
          b: g.vertex(topology.vertices[dock.edge.b]),
          tile: g.tile(board.tiles[dock.edge.tiles.single].position),
        ),
    ];
    // Each pier starts just offshore of the trading edge, in from its
    // junctions, so the piers frame that side without touching the hex.
    final piers = [
      for (final (:a, :b, :tile) in edges)
        () {
          final edge = b - a;
          final along = edge / edge.distance;
          var normal = Offset(-along.dy, along.dx);
          final shore = (a + b) / 2;
          final toward = tile - shore;
          if (toward.dx * normal.dx + toward.dy * normal.dy > 0) {
            normal = -normal;
          }
          final offshore = normal * 3;
          final inset = along * (edge.distance * .22);
          return (start: a + inset + offshore, end: b - inset + offshore);
        }(),
    ];
    final marks = [
      for (final (:start, :end) in piers)
        Rect.fromPoints(start, end).inflate(4),
    ];
    final buildings = [
      for (final MapEntry(key: vertex, value: site) in sites.entries)
        _siteSpriteBounds(
          g,
          g.vertex(topology.vertices[vertex]),
          site,
        ).deflate(3),
    ];
    ({Rect badge, Offset shore, Offset connection, bool seated}) natural(
      int index,
    ) => coastalDockBadge(
      size: size,
      a: edges[index].a,
      b: edges[index].b,
      tileCenter: edges[index].tile,
      hasResource: topology.docks[index].resource != null,
      gap: 11 * scale,
      scale: scale,
    );
    final seated = [for (var i = 0; i < edges.length; i++) natural(i).seated];
    // Ports with open water are placed first. A port pushed aside by the
    // raid card or a button then picks its spot knowing where the others
    // are, so its link never runs behind another port's badge.
    final blocked = [
      for (var i = 0; i < edges.length; i++)
        [?raidHud, ...controls].any(natural(i).badge.overlaps),
    ];
    final order = [
      for (var i = 0; i < edges.length; i++)
        if (!blocked[i]) i,
      for (var i = 0; i < edges.length; i++)
        if (blocked[i]) i,
    ];
    final badges = List<Rect?>.filled(edges.length, null);
    for (final index in order) {
      final (:a, :b, :tile) = edges[index];
      final others = [
        for (final badge in badges)
          if (badge != null) badge.inflate(2),
      ];
      badges[index] = coastalDockBadge(
        size: size,
        a: a,
        b: b,
        tileCenter: tile,
        hasResource: topology.docks[index].resource != null,
        raidHud: raidHud,
        // A badge never covers its own piers, or the port could not
        // show which side it belongs to. A badge seated on its side where
        // the water runs out has no piers to keep clear.
        obstacles: [...controls, ...others, if (!seated[index]) marks[index]],
        avoid: [
          for (final (other, mark) in marks.indexed)
            if (other != index) mark,
        ],
        overlap: buildings,
        gap: 11 * scale,
        scale: scale,
        onBoard: onBoard,
      ).badge;
    }
    return [
      for (final (index, dock) in topology.docks.indexed)
        (
          start: piers[index].start,
          end: piers[index].end,
          badge: badges[index]!,
          resource: dock.resource != null,
          piers: !seated[index],
        ),
    ];
  }

  /// Badges keep their phone size on small boards and grow with larger ones,
  /// so they stay readable next to desktop-sized buildings.
  static double _badgeScale(BoardGeometry g) => (g.radius / 40).clamp(1.0, 1.7);

  @override
  void paint(Canvas canvas, Size size) {
    final g = BoardGeometry(size);
    final scale = _badgeScale(g);
    TextPainter layoutRatio(String ratio) => TextPainter(
      text: TextSpan(
        text: ratio,
        style: TextStyle(
          fontFamily: 'NotoSans',
          fontSize: 11 * scale,
          fontWeight: FontWeight.w700,
          color: const Color(0xffffe5b2),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final generalRatio = layoutRatio('3:1');
    final specificRatio = layoutRatio('2:1');
    const gold = Color(0xffe5c183);
    final badgeFill = Paint()..color = const Color(0xff182a31);
    final badgeOutline = Paint()
      ..color = gold.withValues(alpha: .75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = scale;
    final ink = light
        ? const Color(0xff8a6a32).withValues(alpha: .85)
        : const Color(0xffc0ac85).withValues(alpha: .8);
    final stem = Paint()
      ..color = ink
      ..strokeWidth = 1.2 * scale
      ..strokeCap = StrokeCap.round;
    final docks = _layouts(g, size);
    if (!labels) {
      // Two fine piers, one from near each end of the port's hex side,
      // run through the water to the badge. Nothing is drawn on the hex.
      for (final (:start, :end, :badge, :piers, resource: _) in docks) {
        if (!piers) continue;
        for (final pier in [start, end]) {
          final joint = Offset(
            pier.dx.clamp(badge.left + 3 * scale, badge.right - 3 * scale),
            pier.dy.clamp(badge.top + 3 * scale, badge.bottom - 3 * scale),
          );
          canvas.drawLine(pier, joint, stem);
        }
      }
      generalRatio.dispose();
      specificRatio.dispose();
      return;
    }
    for (final (index, dock) in topology.docks.indexed) {
      final (:badge, :resource, start: _, end: _, piers: _) = docks[index];
      final frame = RRect.fromRectAndRadius(badge, Radius.circular(5 * scale));
      canvas.drawRRect(frame, badgeFill);
      canvas.drawRRect(frame, badgeOutline);
      if (dock.resource case final good?) {
        paintResourceIcon(
          canvas,
          Offset(badge.left + 10 * scale, badge.center.dy),
          14 * scale,
          good,
        );
      }
      final label = resource ? specificRatio : generalRatio;
      final textCenter = badge.center + Offset(resource ? 8 * scale : 0, 0);
      label.paint(
        canvas,
        textCenter - Offset(label.width / 2, label.height / 2),
      );
    }
    generalRatio.dispose();
    specificRatio.dispose();
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder => (size) {
    if (!labels) return const [];
    final docks = _layouts(BoardGeometry(size), size);
    return [
      for (final (index, dock) in topology.docks.indexed)
        CustomPainterSemantics(
          rect: docks[index].badge,
          properties: SemanticsProperties(
            label: '${dock.label} port',
            textDirection: TextDirection.ltr,
          ),
        ),
    ];
  };

  @override
  bool shouldRebuildSemantics(_DockPainter old) =>
      !identical(old.board, board) ||
      !identical(old.topology, topology) ||
      !identical(old.sites, sites) ||
      old.raidHud != raidHud ||
      old.labels != labels ||
      old.light != light ||
      !listEquals(old.controls, controls);

  @override
  bool shouldRepaint(_DockPainter old) => shouldRebuildSemantics(old);
}

/// Where each port badge sits with nothing in its way, slightly padded.
/// The raid card uses this to keep out of the ports' water.
List<Rect> _naturalDockBadges(Board board, BoardTopology topology, Size size) {
  final g = BoardGeometry(size);
  final scale = _DockPainter._badgeScale(g);
  return [
    for (final dock in topology.docks)
      coastalDockBadge(
        size: size,
        a: g.vertex(topology.vertices[dock.edge.a]),
        b: g.vertex(topology.vertices[dock.edge.b]),
        tileCenter: g.tile(board.tiles[dock.edge.tiles.single].position),
        hasResource: dock.resource != null,
        gap: 11 * scale,
        scale: scale,
      ).badge.inflate(4),
  ];
}

/// The port layout a dock label painter drew at [size], for tests that check
/// every badge is readable. Null for any other painter.
@visibleForTesting
({
  List<({Offset start, Offset end, Rect badge, bool resource, bool piers})>
  docks,
  List<Rect> buildings,
  List<Rect> controls,
})?
debugDockLayouts(CustomPainter? painter, Size size) {
  if (painter is! _DockPainter || !painter.labels) return null;
  final g = BoardGeometry(size);
  return (
    docks: painter._layouts(g, size),
    buildings: [
      for (final MapEntry(key: vertex, value: site) in painter.sites.entries)
        _siteSpriteBounds(
          g,
          g.vertex(painter.topology.vertices[vertex]),
          site,
        ).deflate(3),
    ],
    controls: painter.controls,
  );
}

/// A predicate reporting whether a badge rectangle sits on the board. The
/// dock's own coast tile is exempt: natural badges may clip it slightly at
/// tight viewports, and relocations may do no more.
bool Function(Rect badge, Offset ownTileCenter) _boardContains(
  BoardGeometry g,
  Board board,
) {
  final tileCenters = [for (final tile in board.tiles) g.tile(tile.position)];
  return (badge, ownTileCenter) {
    for (final tileCenter in tileCenters) {
      if (tileCenter == ownTileCenter) continue;
      if (rectOverlapsTerrainHex(g, badge, tileCenter)) return true;
    }
    return false;
  };
}
