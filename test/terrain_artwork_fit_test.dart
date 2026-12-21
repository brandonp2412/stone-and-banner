import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

void main() {
  test('terrain is cropped without stretching at every board aspect ratio', () {
    for (final size in [
      const Size(780, 360),
      const Size(360, 780),
      const Size(1920, 1080),
    ]) {
      final geometry = BoardGeometry(size);
      final target = Size(
        1.7320508075688772 * geometry.radius * geometry.horizontalFactor,
        2 * geometry.radius * geometry.verticalFactor,
      );
      for (final source in [
        const Rect.fromLTWH(0, 0, 512, 512),
        const Rect.fromLTWH(0, 0, 512, 384),
      ]) {
        final crop = BoardGeometry.terrainSourceRect(source, target);
        expect(crop.width / crop.height, closeTo(target.aspectRatio, 1e-9));
        expect(crop.center, source.center);
        expect(source.contains(crop.topLeft), isTrue);
        expect(source.contains(crop.bottomRight), isTrue);
      }
    }
  });
}
