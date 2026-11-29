import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/ui/game_notice.dart';
import 'package:stone_and_banner/ui/p2p_room_page.dart';

void main() {
  setUpAll(() async {
    await (FontLoader(
      'NotoSans',
    )..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  for (final size in [const Size(393, 852), const Size(1280, 720)]) {
    testWidgets('clean lobby and floating notice at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            fontFamily: 'NotoSans',
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xffe7bf7b),
              brightness: Brightness.dark,
            ),
          ),
          home: const P2pRoomPage(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('p2p-host')));
      await tester.tap(find.byKey(const ValueKey('p2p-host')));
      await tester.pumpAndSettle();
      expect(find.textContaining('WebRTC tries'), findsNothing);
      final pane = tester.element(find.byKey(const ValueKey('p2p-main-pane')));
      final viewport = find.byElementPredicate((element) {
        if (element.widget is! Scrollable) return false;
        var belongsToPane = false;
        element.visitAncestorElements((ancestor) {
          if (ancestor == pane) {
            belongsToPane = true;
            return false;
          }
          return ancestor.widget is! Scrollable;
        });
        return belongsToPane;
      });
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('p2p-copy-diagnostics')),
        180,
        scrollable: viewport,
      );
      expect(find.text('Copy connection diagnostics'), findsOneWidget);
      final notice = GameNotice.snackBar(
        tester.element(find.byType(Scaffold).first),
        'Invitation copied',
      );
      expect(notice.behavior, SnackBarBehavior.floating);
      expect(notice.persist, false);
      expect(notice.duration, const Duration(seconds: 4));
      expect(
        (notice.shape as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(24),
      );
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
          .showSnackBar(notice);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Invitation copied'), findsOneWidget);
      if (autoUpdateGoldenFiles) {
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/lobby_notice_${size.width.toInt()}.png'),
        );
      }
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Invitation copied'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
