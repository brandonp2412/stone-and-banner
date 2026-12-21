import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/advanced.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/network/room_protocol.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

void main() {
  testWidgets('network inventory updates preserve passive board paint', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final base = tableWithSupplies();
    final vertex = base.sites.keys.first;
    final canonical = base.copyWith(
      guards: {vertex: const GuardPiece(0, GuardRank.sentinel, false, -1)},
    );
    var state = RoomProtocol.readView(RoomProtocol.view(canonical, 0));
    late StateSetter refresh;
    await tester.runAsync(loadTabletopArt);
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, update) {
            refresh = update;
            return MatchView(
              state: state,
              visibleSeat: 0,
              observing: true,
              online: true,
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
    final before = state;
    refresh(
      () => state = RoomProtocol.readView(
        RoomProtocol.view(
          canonical.copyWith(bank: {...canonical.bank, Resource.wood: 2}),
          0,
        ),
        previous: state,
      ),
    );
    await tester.pump();
    final inventory = painter();
    expect(state.sites[vertex], same(before.sites[vertex]));
    expect(state.guards[vertex], same(before.guards[vertex]));
    expect(inventory.shouldRepaint(initial), isFalse);
    refresh(
      () => state = RoomProtocol.readView(
        RoomProtocol.view(
          canonical.copyWith(
            guards: {vertex: const GuardPiece(0, GuardRank.warden, true, 3)},
          ),
          0,
        ),
        previous: state,
      ),
    );
    await tester.pump();
    final guardChanged = painter();
    expect(state.guards[vertex], isNot(same(before.guards[vertex])));
    expect(guardChanged.shouldRepaint(inventory), isTrue);
    final next = RoomProtocol.readView(
      RoomProtocol.view(
        canonical.copyWith(
          sites: {...canonical.sites, vertex: const Site(0, Structure.capital)},
        ),
        0,
      ),
      previous: state,
    );
    expect(next.sites[vertex], isNot(same(state.sites[vertex])));
    expect(next.sites[vertex]!.structure, Structure.capital);
    await tester.pumpWidget(const SizedBox.shrink());
  });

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
    CustomPainter painter([String id = 'board-interactive-paint']) =>
        tester.widget<CustomPaint>(find.byKey(ValueKey(id))).painter!;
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

    final banditBefore = painter('board-bandit-paint');
    refresh(
      () => state = state.copyWith(
        banditTile: (state.banditTile + 1) % state.board.tiles.length,
      ),
    );
    await tester.pump();
    final banditMoved = painter();
    expect(banditMoved.shouldRepaint(roadRemoved), isFalse);
    expect(painter('board-bandit-paint').shouldRepaint(banditBefore), isTrue);

    refresh(() => observing = false);
    await tester.pump();
    final interactive = painter();
    expect(interactive.shouldRepaint(banditMoved), isTrue);
    refresh(
      () => state = state.copyWith(bank: {...state.bank, Resource.wood: 0}),
    );
    await tester.pump();
    final bankChanged = painter();
    expect(bankChanged.shouldRepaint(interactive), isFalse);

    expect(MatchEngine.legalUpgrades(state), isNotEmpty);
    refresh(() {
      final players = state.players.toList();
      players[state.active] = state.current.copyWith(stores: {});
      state = state.copyWith(players: players);
    });
    await tester.pump();
    expect(MatchEngine.legalUpgrades(state), isEmpty);
    expect(painter().shouldRepaint(bankChanged), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
