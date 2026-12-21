import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/ui/match_screen.dart';
import 'package:stone_and_banner/engine/emotes.dart';
import 'package:stone_and_banner/ui/resource_icon.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

void main() {
  for (final size in [const Size(780, 360), const Size(1440, 900)]) {
    testWidgets('reaction menu wraps its icons at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(loadResourceIcons);
      await tester.runAsync(loadTabletopArt);
      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('capture-reactions'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              brightness: Brightness.dark,
              fontFamily: 'NotoSans',
            ),
            home: MatchView(
              state: tableWithSupplies(),
              online: true,
              observing: true,
              waitingMessage: 'Waiting for Ada…',
              onEvent: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Waiting for Ada…'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('match-react')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('match-chat')), findsNothing);
      expect(find.byTooltip('Message players'), findsNothing);
      for (final emoji in gameEmotes) {
        final item = find.byKey(ValueKey('emote-$emoji'));
        expect(item, findsOneWidget);
        expect(tester.getSize(item).width, greaterThanOrEqualTo(48));
      }
      final emojis = gameEmotes.toList();
      for (var i = 0; i + 1 < emojis.length; i += 2) {
        final left = tester.getRect(find.byKey(ValueKey('emote-${emojis[i]}')));
        final right = tester.getRect(
          find.byKey(ValueKey('emote-${emojis[i + 1]}')),
        );
        expect(left.center.dy, right.center.dy);
        expect(left.right, lessThanOrEqualTo(right.left));
      }
      if (const bool.fromEnvironment('STONE_VISUAL_CAPTURE')) {
        await tester.runAsync(() async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('capture-reactions')),
          );
          final image = await boundary.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('/tmp/stone-reactions-${size.width.toInt()}.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      expect(tester.takeException(), isNull);
    });
  }
}
