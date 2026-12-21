import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

double contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

void main() {
  for (final brightness in Brightness.values) {
    for (final observing in [false, true]) {
      testWidgets('Done is readable: ${brightness.name}, $observing', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({
          'gameplay_hints_enabled': false,
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Scaffold(
              body: MatchView(
                state: tableWithSupplies().copyWith(phase: MatchPhase.actions),
                observing: observing,
                onEvent: (_) {},
              ),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        final button = find.byKey(const ValueKey('turn-actions'));
        expect(
          tester.widget<FilledButton>(button).onPressed,
          observing ? isNull : isNotNull,
        );
        final label = tester.renderObject(
          find.descendant(of: button, matching: find.text('Done')),
        );
        final surface = tester.widget<Material>(
          find.descendant(of: button, matching: find.byType(Material)),
        );
        expect(
          contrast(
            (label as dynamic).text.style.color as Color,
            surface.color!,
          ),
          greaterThanOrEqualTo(4.5),
        );
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
