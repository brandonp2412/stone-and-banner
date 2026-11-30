import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/advanced.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'landscape_tabletop_test.dart'
    show tableWithSupplies, selectMobileCategory;

Future<void> capture(WidgetTester tester, String name) async {
  final path = Platform.environment['STONE_SEVEN_EVIDENCE'];
  if (path == null) return;
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('seven-capture')),
    );
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$path/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  testWidgets('mobile inventory stays mounted across all four tabs', (
    tester,
  ) async {
    await (FontLoader(
      'NotoSans',
    )..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(loadTabletopArt);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('seven-capture'),
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'NotoSans', brightness: Brightness.dark),
          home: MatchView(
            state: tableWithSupplies(withCards: true),
            onEvent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tile = find.byKey(const ValueKey('resource-tile-wood'));
    final original = tester.element(tile);
    await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
    await tester.pumpAndSettle();
    for (final tab in ['Build', 'Trade', 'Cards', 'Realm']) {
      await selectMobileCategory(tester, tab);
      expect(tester.element(tile), same(original));
      expect(tile.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await capture(tester, 'tabs-${tab.toLowerCase()}');
    }
  });

  for (final structure in Structure.values) {
    testWidgets('nearby road tap resolves to owned ${structure.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final base = tableWithSupplies();
      final edge =
          base.topology.edges[base.roads.keys.firstWhere(
            (id) => base.roads[id] == base.active,
          )];
      final vertex = base.sites.containsKey(edge.a) ? edge.a : edge.b;
      final other = vertex == edge.a ? edge.b : edge.a;
      final players = base.players.toList();
      players[base.active] = base.current.copyWith(
        stores: {for (final r in Resource.values) r: 12},
      );
      final state = base.copyWith(
        players: players,
        sites: {vertex: Site(base.active, structure)},
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MatchView(state: state, onEvent: (_) {}),
        ),
      );
      await tester.pumpAndSettle();
      final map = find.byKey(const ValueKey('realm-map'));
      final geometry = BoardGeometry(tester.getSize(map));
      final a = geometry.vertex(state.topology.vertices[vertex]);
      final b = geometry.vertex(state.topology.vertices[other]);
      final delta = b - a;
      final point = a + delta / delta.distance * 19;
      await tester.tapAt(tester.getTopLeft(map) + point);
      await tester.pumpAndSettle();
      expect(
        find.text(switch (structure) {
          Structure.village => 'Upgrade village?',
          Structure.town => 'Town',
          Structure.capital => 'Reinforce capital?',
        }),
        findsOneWidget,
      );
      expect(find.text('Extend your road?'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
