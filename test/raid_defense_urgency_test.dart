import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;
import 'portrait_visual_audit_test.dart' show portraitSetup;

void main() {
  for (final brightness in Brightness.values) {
    for (final size in [
      const Size(1440, 900),
      const Size(844, 390),
      const Size(393, 852),
    ]) {
      testWidgets('raid urgency increases at $brightness $size', (
        tester,
      ) async {
        await portraitSetup(tester);
        await tester.runAsync(loadTabletopArt);
        tester.view.physicalSize = size;
        final state = tableWithSupplies();
        final colors = <Color>{};
        final backgrounds = <Color>{};
        for (final pressure in [0, 1, 2, 3, 4, 5, 6, 0]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(brightness: brightness, fontFamily: 'NotoSans'),
              home: MatchView(
                state: state.copyWith(reaverPressure: pressure),
                onEvent: (_) {},
              ),
            ),
          );
          await tester.pumpAndSettle();
          final hud = find.byKey(const ValueKey('raid-defense-hud'));
          final card = tester.widget<Container>(
            find.descendant(of: hud, matching: find.byType(Container)).first,
          );
          final decoration = card.decoration! as BoxDecoration;
          colors.add((decoration.border! as Border).top.color);
          backgrounds.add(decoration.color!);
          expect(find.text('Raid $pressure / 6 rounds'), findsOneWidget);
          expect(
            find.descendant(
              of: hud,
              matching: find.byIcon(Icons.warning_amber_rounded),
            ),
            pressure >= 5 ? findsOneWidget : findsNothing,
          );
          expect(tester.getSize(hud).height, lessThan(100));
          expect(tester.takeException(), isNull);
        }
        expect(colors, hasLength(7));
        expect(backgrounds, hasLength(7));
      });
    }
  }
}
