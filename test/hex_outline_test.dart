import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'landscape_tabletop_test.dart' show display, tableWithSupplies;

void main() {
  testWidgets('settled dice rolls do not outline terrain hexes', (
    tester,
  ) async {
    final fonts = FontLoader('NotoSans')
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    await fonts.load();
    await tester.runAsync(loadTabletopArt);
    final state = tableWithSupplies();
    const size = Size(1536, 709);

    Future<Uint8List> boardPixels(int? dice) async {
      await display(
        tester,
        size,
        state.copyWith(dice: dice, clearDice: dice == null),
      );
      final map = find.byKey(const ValueKey('realm-map'));
      final board = find
          .descendant(
            of: map,
            matching: find.byWidgetPredicate(
              (widget) => widget is CustomPaint && widget.painter != null,
            ),
          )
          .first;
      final painter = tester.widget<CustomPaint>(board).painter!;
      final boardSize = tester.getSize(board);
      final recorder = ui.PictureRecorder();
      painter.paint(Canvas(recorder), boardSize);
      final picture = recorder.endRecording();
      return (await tester.runAsync(() async {
        final image = await picture.toImage(
          boardSize.width.ceil(),
          boardSize.height.ceil(),
        );
        try {
          if (Platform.environment['HEX_OUTLINE_PROOF'] case final String dir) {
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            await File('$dir/board-${dice ?? 'none'}.png')
                .writeAsBytes(png!.buffer.asUint8List());
          }
          final pixels = await image.toByteData();
          return pixels!.buffer.asUint8List();
        } finally {
          image.dispose();
          picture.dispose();
        }
      }))!;
    }

    final baseline = await boardPixels(null);
    for (final dice in [4, 9]) {
      final rolled = await boardPixels(dice);
      final geometry = BoardGeometry(
        tester.getSize(find.byKey(const ValueKey('realm-map'))),
      );
      final width = geometry.size.width.ceil();
      var checked = 0;
      for (final tile in state.board.tiles) {
        if (tile.productionNumber != dice) continue;
        final center = geometry.tile(tile.position);
        Offset corner(int n) {
          final angle = (n * 60 - 30) * math.pi / 180;
          return center +
              Offset(
                geometry.radius * math.cos(angle) * geometry.horizontalFactor,
                geometry.radius * math.sin(angle) * geometry.verticalFactor,
              );
        }

        for (var edge = 0; edge < 6; edge++) {
          for (final fraction in [.25, .75]) {
            final point = Offset.lerp(
              corner(edge),
              corner(edge + 1),
              fraction,
            )!;
            for (var dy = -2; dy <= 2; dy++) {
              for (var dx = -2; dx <= 2; dx++) {
                final index =
                    ((point.dy.round() + dy) * width + point.dx.round() + dx) *
                    4;
                for (var channel = 0; channel < 4; channel++) {
                  expect(
                    rolled[index + channel],
                    baseline[index + channel],
                    reason: 'Roll $dice must not alter terrain edges',
                  );
                  checked++;
                }
              }
            }
          }
        }
      }
      expect(checked, greaterThan(0));
    }
  });
}
