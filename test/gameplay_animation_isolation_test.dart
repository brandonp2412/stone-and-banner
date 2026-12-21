import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/bot_turn_transition.dart';
import 'package:stone_and_banner/ui/resource_harvest.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

class _PaintProbe extends CustomPainter {
  _PaintProbe(this.onPaint);
  final VoidCallback onPaint;
  @override
  void paint(Canvas canvas, Size size) => onPaint();
  @override
  bool shouldRepaint(_PaintProbe oldDelegate) => false;
}

void main() {
  testWidgets('resource bounce does not repaint an unrelated sibling', (
    tester,
  ) async {
    var count = 0;
    var paints = 0;
    late StateSetter refresh;
    final probe = CustomPaint(
      size: const Size(80, 80),
      painter: _PaintProbe(() => paints++),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            refresh = setState;
            return Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  probe,
                  ResourceRewardPulse(
                    count: count,
                    seat: 0,
                    color: Colors.green,
                    child: const SizedBox(width: 50, height: 50),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    refresh(() => count++);
    await tester.pump();
    final initial = paints;
    await tester.pump(const Duration(milliseconds: 180));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(paints, initial);
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('harvest labels remain the same widgets during the fade', (
    tester,
  ) async {
    var state = tableWithSupplies();
    final anchors = {for (final good in Resource.values) good: LayerLink()};
    late StateSetter refresh;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            refresh = setState;
            return Stack(
              children: [
                Center(
                  child: CompositedTransformTarget(
                    link: anchors[Resource.wood]!,
                    child: const SizedBox(width: 50, height: 50),
                  ),
                ),
                Positioned.fill(
                  child: ResourceHarvest(
                    state: state,
                    seat: state.active,
                    anchors: anchors,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    final players = state.players.toList();
    final stores = Map<Resource, int>.of(state.current.stores);
    stores[Resource.wood] = (stores[Resource.wood] ?? 0) + 2;
    players[state.active] = state.current.copyWith(stores: stores);
    refresh(() {
      state = state.copyWith(rollCount: state.rollCount + 1, players: players);
    });
    await tester.pump();
    final label = find.byKey(const ValueKey('resource-gain-wood'));
    final original = tester.widget(label);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.widget(label), same(original));
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.widget(label), same(original));
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pump(const Duration(milliseconds: 1600));
    expect(tester.widget(label), same(original));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 241));
    expect(label, findsNothing);
  });

  testWidgets('bot handoff animates without rebuilding its material card', (
    tester,
  ) async {
    final human = tableWithSupplies();
    final bot = MatchEngine.apply(human, const EndTurn());
    var returned = bot;
    final seats = <int>{};
    while (returned.active != human.active) {
      seats.add(returned.active);
      returned = MatchEngine.apply(
        returned.copyWith(phase: MatchPhase.actions),
        const EndTurn(),
      );
    }
    var state = human;
    late StateSetter refresh;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            refresh = setState;
            return BotTurnTransition(
              state: state,
              viewerSeat: human.active,
              computerSeats: seats,
              enabled: true,
              skipping: state.active != human.active,
              interrupted: false,
            );
          },
        ),
      ),
    );
    refresh(() => state = bot);
    await tester.pump();
    refresh(() => state = returned);
    await tester.pump();
    final card = find.byKey(const ValueKey('bot-turn-transition'));
    final original = tester.widget(card);
    final entranceWidth = tester.getRect(card).width;
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.getRect(card).width, greaterThan(entranceWidth));
    expect(tester.widget(card), same(original));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
  });
}
