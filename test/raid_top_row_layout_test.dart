import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/match.dart';

import 'package:stone_and_banner/ui/match_screen.dart';

import 'portrait_visual_audit_test.dart' show portraitSetup;

void main() {
  const hud = ValueKey('raid-defense-hud');
  for (final count in [3, 4, 5, 6]) {
    testWidgets('raid layout fits $count content-sized players', (
      tester,
    ) async {
      await portraitSetup(tester);
      await tester.runAsync(loadTabletopArt);
      final state = MatchEngine.newGame(
        List.generate(count, (i) => 'Long Realm Name Player ${i + 1}'),
        804,
      );
      List<double>? desktopWidths;
      for (final width in [
        1920.0,
        1440.0,
        1280.0,
        1000.0,
        900.0,
        844.0,
        393.0,
      ]) {
        final size = Size(width, width == 393 ? 852 : 900);
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: Brightness.dark,
              fontFamily: 'NotoSans',
            ),
            home: Scaffold(
              body: MatchView(state: state, onEvent: (_) {}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final raid = tester.getRect(find.byKey(hud));
        expect(find.byKey(hud), findsOneWidget);
        final players = [
          for (var i = 0; i < count; i++)
            tester.getRect(find.byKey(ValueKey('player-tile-$i'))),
        ];
        final first = players.first;
        if (width >= 900) {
          final widths = players.map((r) => r.width).toList();
          desktopWidths ??= widths;
          expect(widths, desktopWidths, reason: 'Card widths change at $width');
          final inRow = raid.top < first.bottom;
          final expected =
              widths.fold<double>(0, (a, b) => a + b) + 248 <= width;
          expect(inRow, expected, reason: '$count players at $width');
          if (inRow) {
            expect(raid.left, closeTo(11, 1));
            expect(raid.right, lessThan(first.left));
            expect(players.last.right, lessThanOrEqualTo(width - 42));
            for (final player in players) {
              expect(player.center.dy, closeTo(raid.center.dy, 1));
            }
          } else {
            expect(raid.top, greaterThanOrEqualTo(first.bottom));
          }
        } else {
          expect(raid.top, greaterThanOrEqualTo(first.bottom));
          if (width == 393) {
            expect(
              find.byKey(const ValueKey('mobile-raid-defense-hud')),
              findsOneWidget,
            );
          }
        }
        expect(
          tester.takeException(),
          isNull,
          reason: '$count players at $width',
        );
      }
    });
  }
}
