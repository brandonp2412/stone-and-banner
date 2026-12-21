import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/ui/match_screen.dart';
import 'package:stone_and_banner/engine/board.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

void main() {
  testWidgets('bank trade preselects the brick missing for a village', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = tableWithSupplies();
    final players = state.players.toList();
    players[state.active] = state.current.copyWith(
      stores: {
        for (final good in Resource.values) good: 0,
        Resource.wood: 5,
        Resource.wheat: 1,
        Resource.wool: 1,
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MatchView(
            state: state.copyWith(players: players),
            onEvent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('resource-tile-wood')));
    await tester.pumpAndSettle();
    expect(find.text('Bank exchange'), findsOneWidget);
    expect(find.text('AIM FOR'), findsNothing);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('resource-preview-wood')))
          .data,
      '1',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('resource-preview-brick')))
          .data,
      '1',
    );
    expect(
      find.widgetWithText(FilledButton, 'Exchange').evaluate().single.widget,
      isA<FilledButton>().having(
        (button) => button.onPressed,
        'enabled',
        isNotNull,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('trade-kind-player')));
    await tester.pumpAndSettle();
    expect(find.text('Standing offer'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
