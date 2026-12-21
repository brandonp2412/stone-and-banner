import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/engine/board.dart';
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

  test('accepted player trade cannot be undone or rewound by a later undo', () {
    final fresh = tableWithSupplies();
    final players = fresh.players.toList();
    players[fresh.active] = players[fresh.active].copyWith(
      stores: {...players[fresh.active].stores, Resource.brick: 12},
    );
    final targetSeat = (fresh.active + 1) % players.length;
    players[targetSeat] = players[targetSeat].copyWith(
      stores: {...players[targetSeat].stores, Resource.wheat: 2},
    );
    final before = fresh.copyWith(players: players);
    final history = TurnUndo();
    final road = PlaceRoad(
      before.topology.edges
          .firstWhere((edge) => MatchEngine.legalRoad(before, edge.id))
          .id,
    );
    final built = MatchEngine.apply(before, road);
    history.record(before, built, road);
    expect(history.canUndo(built), isTrue);
    final target = (built.active + 1) % built.players.length;
    final proposal = ProposeTrade(target, Resource.wood, 1, Resource.wheat, 1);
    final offered = MatchEngine.apply(built, proposal);
    history.record(built, offered, proposal);
    expect(history.take(offered), isNull);
    final accept = RespondTrade(
      target,
      true,
      offerId: offered.offers.single.id,
    );
    final accepted = MatchEngine.apply(offered, accept);
    history.record(offered, accepted, accept);
    expect(accepted.offers, isEmpty);
    expect(
      accepted.current.stores[Resource.wood],
      built.current.stores[Resource.wood]! - 1,
    );
    expect(history.canUndo(accepted), isFalse);
    expect(history.take(accepted), isNull);
    final next = const BankExchange(Resource.brick, Resource.wool);
    final after = MatchEngine.apply(accepted, next);
    history.record(accepted, after, next);
    expect(history.take(after), same(accepted));
    expect(history.take(accepted), isNull);
  });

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
