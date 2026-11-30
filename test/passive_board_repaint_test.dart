import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

void main() {
  testWidgets('passive board retains its paint across inventory-only changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var state = tableWithSupplies();
    var observing = true;
    late StateSetter refresh;
    await tester.runAsync(loadTabletopArt);
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, update) {
            refresh = update;
            return MatchView(
              state: state,
              visibleSeat: state.active,
              observing: observing,
              onEvent: (_) {},
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    CustomPainter painter() => tester
        .widget<CustomPaint>(
          find.byKey(const ValueKey('board-interactive-paint')),
        )
        .painter!;
    final initial = painter();
    final players = state.players.toList();
    final stores = Map<Resource, int>.of(state.current.stores);
    stores[Resource.wood] = (stores[Resource.wood] ?? 0) + 1;
    players[state.active] = state.current.copyWith(stores: stores);
    refresh(() => state = state.copyWith(players: players));
    await tester.pump();
    final inventoryOnly = painter();
    expect(inventoryOnly.shouldRepaint(initial), isFalse);

    refresh(() {
      final roads = Map<int, int>.of(state.roads)
        ..remove(state.roads.keys.first);
      state = state.copyWith(roads: roads);
    });
    await tester.pump();
    final roadRemoved = painter();
    expect(roadRemoved.shouldRepaint(inventoryOnly), isTrue);

    refresh(
      () => state = state.copyWith(
        banditTile: (state.banditTile + 1) % state.board.tiles.length,
      ),
    );
    await tester.pump();
    final banditMoved = painter();
    expect(banditMoved.shouldRepaint(roadRemoved), isTrue);

    refresh(() => observing = false);
    await tester.pump();
    final interactive = painter();
    expect(interactive.shouldRepaint(banditMoved), isTrue);
    refresh(
      () => state = state.copyWith(bank: {...state.bank, Resource.wood: 0}),
    );
    await tester.pump();
    expect(painter().shouldRepaint(interactive), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
