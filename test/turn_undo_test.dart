import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/engine/turn_undo.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;
import 'portrait_visual_audit_test.dart' show portraitSetup;

void main() {
  test(
    'restores exact previous state and rejects stale or irreversible moves',
    () {
      final before = tableWithSupplies();
      final road = before.topology.edges.firstWhere(
        (e) => MatchEngine.legalRoad(before, e.id),
      );
      final event = PlaceRoad(road.id);
      final after = MatchEngine.apply(before, event);
      final undo = TurnUndo()..record(before, after, event);
      expect(undo.canUndo(after), isTrue);
      expect(undo.canUndo(after.copyWith()), isFalse);
      expect(undo.take(after), same(before));
      expect(undo.take(after), isNull);
      undo.record(before, after, const EndTurn());
      expect(undo.canUndo(after), isFalse);
      undo.record(before, after, event);
      final ended = MatchEngine.apply(after, const EndTurn());
      expect(undo.canUndo(ended), isFalse);
    },
  );

  for (final (name, size) in [
    ('desktop', const Size(1440, 900)),
    ('portrait', const Size(393, 852)),
    ('landscape', const Size(780, 360)),
  ]) {
    testWidgets('Undo animates on $name and restores board', (tester) async {
      await portraitSetup(tester);
      tester.view.physicalSize = size;
      await tester.runAsync(loadTabletopArt);
      final before = tableWithSupplies();
      var state = before;
      final history = TurnUndo();
      final road = before.topology.edges.firstWhere(
        (e) => MatchEngine.legalRoad(before, e.id),
      );
      final event = PlaceRoad(road.id);
      Widget app() => MaterialApp(
        theme: ThemeData(brightness: Brightness.dark, fontFamily: 'NotoSans'),
        home: Scaffold(
          body: MatchView(
            state: state,
            onEvent: (_) {},
            onUndo: history.canUndo(state)
                ? () => state = history.take(state)!
                : null,
          ),
        ),
      );
      final undo = find.byKey(const ValueKey('undo-move'));
      final done = find.byKey(const ValueKey('turn-actions'));
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(undo, findsNothing);
      final board = find.byKey(const ValueKey('board-entrance'));
      final boardRect = tester.getRect(board);
      final doneRect = tester.getRect(done);
      void expectDesktopLayoutStable() {
        if (name != 'desktop') return;
        expect(tester.getRect(board), boardRect);
        expect(tester.getRect(done), doneRect);
      }

      state = MatchEngine.apply(state, event);
      history.record(before, state, event);
      await tester.pumpWidget(app());
      await tester.pump(const Duration(milliseconds: 100));
      expect(undo, findsOneWidget);
      expectDesktopLayoutStable();
      await tester.pumpAndSettle();
      expectDesktopLayoutStable();
      final undoRect = tester.getRect(undo);
      if (name == 'desktop') {
        expect(undoRect.right, lessThan(doneRect.left));
        expect(undoRect.center.dy, doneRect.center.dy);
      } else {
        expect(undoRect.bottom, lessThan(tester.getRect(done).top));
      }
      expect(tester.takeException(), isNull);
      await tester.tap(undo);
      expect(state, same(before));
      await tester.pumpWidget(app());
      await tester.pump(const Duration(milliseconds: 100));
      expectDesktopLayoutStable();
      await tester.pumpAndSettle();
      expectDesktopLayoutStable();
      expect(undo, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
