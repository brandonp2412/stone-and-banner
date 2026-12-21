import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/strategy_hand.dart';

void main() {
  testWidgets('empty strategy hand stays short and opens Realm', (
    tester,
  ) async {
    final state = MatchEngine.newGame([
      'Ada',
      'Ben',
      'Cora',
    ], 804).copyWith(phase: MatchPhase.actions);
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StrategyHand(state: state, onOpenRealm: () => opened = true),
          ),
        ),
      ),
    );
    expect(find.text('No cards yet'), findsOneWidget);
    expect(find.textContaining('Develop Town tracks'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('card-open-realm')));
    expect(opened, isTrue);
    expect(tester.takeException(), isNull);
  });
}
