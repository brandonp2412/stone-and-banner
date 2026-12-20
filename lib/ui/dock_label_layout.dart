import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// A port badge is attached to its own shore by a short, perpendicular stem.
/// The map never shrinks to accommodate labels. At the viewport boundary
/// the badge can hug the shore rather than being clipped.
({Rect badge, Offset shore, Offset connection}) coastalDockBadge({
  required Size size,
  required Offset a,
  required Offset b,
  required Offset tileCenter,
  required bool hasResource,
  Rect? raidHud,
  bool Function(Rect badge, Offset ownTileCenter)? onBoard,
}) {
  final shore = (a + b) / 2;
  final edge = b - a;
  var normal = Offset(-edge.dy, edge.dx) / edge.distance;
  final towardTile = tileCenter - shore;
  if (normal.dx * towardTile.dx + normal.dy * towardTile.dy > 0) {
    normal = -normal;
  }
  final width = hasResource ? 42.0 : 27.0;
  const height = 20.0;
  final support = normal.dx.abs() * width / 2 + normal.dy.abs() * height / 2;
  final preferred = shore + normal * (support + 6);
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
  // The raid HUD is pinned to the top-left of the map. A badge that would
  // be drawn behind it moves to the nearest spot that clears the card, fits
  // on the canvas, and stays in the water around the board, never onto a
  // hex. With no such spot nearby it keeps its natural position instead of
  // being pushed onto the board.
  if (raidHud != null &&
      Rect.fromCenter(
        center: center,
        width: width,
        height: height,
      ).overlaps(raidHud)) {
    final along = edge / edge.distance;
    final directions = <Offset>[
      along,
      -along,
      (along + normal) / (along + normal).distance,
      (-along + normal) / (-along + normal).distance,
      normal,
    ];
    bool clear(Offset candidate) {
      final rect = Rect.fromCenter(
        center: candidate,
        width: width,
        height: height,
      );
      if (rect.overlaps(raidHud)) return false;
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

    final base = support + 6;
    Offset? best;
    var bestDistance = double.infinity;
    for (var reach = base; reach <= base + 120; reach += 14) {
      for (final direction in directions) {
        final candidate = shore + direction * reach;
        if (!clear(candidate)) continue;
        final moved = (candidate - center).distance;
        if (moved < bestDistance) {
          bestDistance = moved;
          best = candidate;
        }
      }
    }
    if (best != null) center = best;
  }
  final badge = Rect.fromCenter(center: center, width: width, height: height);
  final connection = Offset(
    shore.dx.clamp(badge.left, badge.right),
    shore.dy.clamp(badge.top, badge.bottom),
  );
  return (badge: badge, shore: shore, connection: connection);
}
