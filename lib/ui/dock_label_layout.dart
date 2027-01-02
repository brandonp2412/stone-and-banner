import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// A port badge is attached to its own shore by a short, perpendicular stem.
/// The map never shrinks to accommodate labels. At the viewport boundary
/// the badge can hug the shore rather than being clipped.
///
/// [gap] is the clear water kept between the shore and the badge, so a mark
/// drawn along the trading edge stays visible. [scale] grows the badge with
/// the board, so it stays legible on large screens.
///
/// [obstacles] must never be covered: the raid HUD, the map's own buttons
/// and badges already placed. [avoid] should not be covered where there is
/// a better spot: buildings on the coast and the marks along trading edges.
/// The link from a badge back to its own side should not pass behind any
/// of [keepClear], such as other ports' badges, or the two would read as
/// one. [overlap] may be covered a little, such as buildings on the coast: a
/// badge that stays squarely off its own side reads better than one that
/// wanders off to clear a roof. A badge that touches any of these moves to
/// the nearest spot in the water around its own port that covers the least
/// of them.
({Rect badge, Offset shore, Offset connection, bool seated}) coastalDockBadge({
  required Size size,
  required Offset a,
  required Offset b,
  required Offset tileCenter,
  required bool hasResource,
  Rect? raidHud,
  Iterable<Rect> obstacles = const [],
  Iterable<Rect> avoid = const [],
  Iterable<Rect> overlap = const [],
  Iterable<Rect> keepClear = const [],
  double gap = 6,
  double scale = 1,
  bool Function(Rect badge, Offset ownTileCenter)? onBoard,
}) {
  final hard = [?raidHud, ...obstacles];
  final soft = avoid.toList();
  final light = overlap.toList();
  final clearOf = keepClear.toList();
  double covered(Rect rect, List<Rect> others) {
    var area = 0.0;
    for (final other in others) {
      final overlap = rect.intersect(other);
      if (overlap.width > 0 && overlap.height > 0) {
        area += overlap.width * overlap.height;
      }
    }
    return area;
  }

  final shore = (a + b) / 2;
  final edge = b - a;
  var normal = Offset(-edge.dy, edge.dx) / edge.distance;
  final towardTile = tileCenter - shore;
  if (normal.dx * towardTile.dx + normal.dy * towardTile.dy > 0) {
    normal = -normal;
  }
  final width = (hasResource ? 42.0 : 27.0) * scale;
  final height = 20.0 * scale;
  Rect at(Offset center) =>
      Rect.fromCenter(center: center, width: width, height: height);
  double crossings(Offset from, Offset to) {
    var hits = 0;
    for (var k = 1; k < 12; k++) {
      final q = Offset.lerp(from, to, k / 12)!;
      if (clearOf.any((r) => r.contains(q))) hits++;
    }
    return hits * 400.0;
  }

  double cost(Rect rect) =>
      covered(rect, hard) * 100 +
      covered(rect, soft) +
      covered(rect, light) * .03 +
      crossings((a + b) / 2, rect.center);
  final support = normal.dx.abs() * width / 2 + normal.dy.abs() * height / 2;
  final preferred = shore + normal * (support + gap);
  // Preserve the original board projection. Move only a badge that would
  // leave the canvas, keeping the adjustment as small as possible.
  var center = Offset(
    preferred.dx.clamp(
      width / 2 + 2,
      math.max(width / 2 + 2, size.width - width / 2 - 2),
    ),
    preferred.dy.clamp(
      height / 2 + 2,
      math.max(height / 2 + 2, size.height - height / 2 - 2),
    ),
  );
  // The raid HUD, the map buttons, coastal buildings and the trading-edge
  // marks are drawn over or under the badge. A badge that would cover one
  // moves to the nearest spot that covers the least of them, fits on the
  // canvas, and stays in the water around the board, never onto a hex.
  // With no better spot nearby it keeps its natural position instead of
  // being pushed onto the board.
  final naturalCost = cost(at(center));
  if (naturalCost > 0) {
    final along = edge / edge.distance;
    Offset unit(Offset v) => v / v.distance;
    final directions = <Offset>[
      along,
      -along,
      unit(along + normal),
      unit(-along + normal),
      unit(along * 2 + normal),
      unit(-along * 2 + normal),
      unit(along + normal * 2),
      unit(-along + normal * 2),
      normal,
    ];
    bool fits(Rect rect, Offset candidate) {
      if (rect.left < 2 ||
          rect.top < 2 ||
          rect.right > size.width - 2 ||
          rect.bottom > size.height - 2) {
        return false;
      }
      // Stay on the water side of this dock's own coastal edge.
      final cross =
          edge.dx * (candidate.dy - a.dy) - edge.dy * (candidate.dx - a.dx);
      final tileCross =
          edge.dx * (tileCenter.dy - a.dy) - edge.dy * (tileCenter.dx - a.dx);
      if (cross * tileCross > 0) return false;
      // Never place a badge on top of the board itself, beyond the small
      // clip onto its own coast tile that natural badges also allow.
      if (onBoard != null && onBoard(rect, tileCenter)) return false;
      return true;
    }

    final base = support + gap;
    var best = center;
    var bestCost = naturalCost;
    var bestDistance = 0.0;
    for (var reach = base; reach <= base + 120; reach += 7) {
      for (final direction in directions) {
        final candidate = shore + direction * reach;
        final rect = at(candidate);
        if (!fits(rect, candidate)) continue;
        // Each pixel moved counts against a spot, so a badge only travels
        // as far as it must and its link to the coast stays short.
        final moved = (candidate - center).distance;
        final candidateCost = cost(rect) + moved * 2;
        if (candidateCost < bestCost ||
            (candidateCost == bestCost && moved < bestDistance)) {
          best = candidate;
          bestCost = candidateCost;
          bestDistance = moved;
        }
      }
    }
    center = best;
  }
  final badge = at(center);
  // Where the canvas edge leaves too little water between the coast and
  // the badge for its piers, the badge sits right on its own side instead.
  final out =
      (badge.center - shore).dx * normal.dx +
      (badge.center - shore).dy * normal.dy;
  final seated = out < support + gap - 1;
  final connection = Offset(
    shore.dx.clamp(badge.left, badge.right),
    shore.dy.clamp(badge.top, badge.bottom),
  );
  return (badge: badge, shore: shore, connection: connection, seated: seated);
}
