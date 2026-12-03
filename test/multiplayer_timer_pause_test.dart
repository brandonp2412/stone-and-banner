import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

void main() {
  setUpAll(() async {
    await (FontLoader('NotoSans')
          ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf')))
        .load();
  });
  testWidgets('online turn timer freezes and resumes after reconnection', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = MatchEngine.newGame(['Host', 'Guest', 'Bot'], 42);
    final boundary = GlobalKey();
    Future<void> render(bool paused, int seconds) async {
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            theme: ThemeData(
              brightness: Brightness.dark,
              fontFamily: 'NotoSans',
            ),
            debugShowCheckedModeBanner: false,
            home: MatchView(
              state: state,
              online: true,
              viewingSeat: 0,
              onlineTurnSeconds: seconds,
              multiplayerPaused: paused,
              observing: paused,
              onEvent: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
    }

    final timer = find.byKey(const ValueKey('player-turn-timer-0'));
    String? value() => tester.widget<Text>(timer).data;
    await render(false, 73);
    await tester.pump(const Duration(seconds: 1));
    expect(value(), '1:12');
    await render(true, 72);
    await tester.pump(const Duration(seconds: 5));
    expect(value(), '1:12');
    final screenshot = Platform.environment['STONE_TIMER_SCREENSHOT'];
    if (screenshot != null) {
      await tester.runAsync(() async {
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await render.toImage(pixelRatio: 1);
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(screenshot).writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
    }
    await render(false, 72);
    await tester.pump(const Duration(seconds: 1));
    expect(value(), '1:11');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
