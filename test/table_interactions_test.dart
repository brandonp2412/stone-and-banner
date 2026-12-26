import 'package:flutter/services.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/emote_icon.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/ui/match_activity.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

void main() {
  testWidgets('own player card opens settings and emotes reach the table', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = tableWithSupplies();
    var settings = 0;
    var leaveRequests = 0;
    final reactions = <String>[];
    Widget app(MatchState current) => MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: PopScope(
        canPop: false,
        onPopInvokedWithResult: (_, _) => leaveRequests++,
        child: MatchView(
          state: current,
          online: true,
          onEvent: (_) {},
          onLeaveRoom: () => leaveRequests++,
          onEmote: reactions.add,
          onSettings: () async {
            settings++;
          },
        ),
      ),
    );
    await tester.pumpWidget(app(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('own-player-tile')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('match-menu-settings')));
    await tester.pumpAndSettle();
    expect(settings, 1);
    expect(find.byKey(const ValueKey('match-menu-settings')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('match-leave-room-menu')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('match-menu-settings')), findsNothing);

    tester.view.physicalSize = const Size(960, 900);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('match-react')));
    await tester.pumpAndSettle();
    final wave = find.byKey(const ValueKey('emote-👋'));
    await tester.tap(wave);
    await tester.pumpAndSettle();
    expect(reactions, ['👋']);
    expect(leaveRequests, 0);
    expect(find.byKey(const ValueKey('realm-map')), findsOneWidget);
    expect(find.byKey(const ValueKey('emote-👋')), findsNothing);
    tester.view.physicalSize = const Size(1920, 900);
    await tester.pumpAndSettle();
    // Wide desktops use the same single button and menu as mobile.
    final react = find.byKey(const ValueKey('match-react'));
    expect(react.hitTestable(), findsOneWidget);
    expect(wave, findsNothing);
    await tester.tap(react);
    await tester.pumpAndSettle();
    await tester.tap(wave);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('realm-map')), findsOneWidget);
    expect(reactions, ['👋', '👋']);
    await tester.pumpWidget(app(state.copyWith(phase: MatchPhase.finished)));
    await tester.pumpAndSettle();
    expect(react.hitTestable(), findsOneWidget);
    expect(wave, findsNothing);
    tester.view.physicalSize = const Size(960, 900);
    await tester.pumpAndSettle();
    await tester.tap(react);
    await tester.pumpAndSettle();
    await tester.tap(wave);
    await tester.pumpAndSettle();
    expect(reactions, ['👋', '👋', '👋']);
    expect(react.hitTestable(), findsOneWidget);
    expect(leaveRequests, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('tapping as a turn change closes the emote wheel never leaves', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 850);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var leaveRequests = 0;
    final state = tableWithSupplies();
    Widget app(MatchState current) => MaterialApp(
      home: PopScope(
        canPop: false,
        onPopInvokedWithResult: (_, _) => leaveRequests++,
        child: MatchView(
          state: current,
          online: true,
          viewingSeat: 0,
          onEvent: (_) {},
          onEmote: (_) {},
        ),
      ),
    );
    await tester.pumpWidget(app(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('match-react')));
    await tester.pumpAndSettle();
    final wave = find.byKey(const ValueKey('emote-👋'));
    expect(wave, findsOneWidget);

    // The turn change closes the wheel, but its barrier is still on screen
    // until the next frame.
    await tester.pumpWidget(
      app(state.copyWith(active: (state.active + 1) % state.players.length)),
    );
    await tester.tapAt(const Offset(5, 500));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(leaveRequests, 0);
    expect(wave, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Fortify has a concise tooltip on long press', (tester) async {
    SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 1000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: MatchView(state: tableWithSupplies(), onEvent: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    final fortify = find.byKey(const ValueKey('build-fortify'));
    await tester.ensureVisible(fortify);
    await tester.longPress(fortify);
    await tester.pump();
    expect(find.textContaining('Fortify ·'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('manual emotes show without adding match events', (tester) async {
    final state = tableWithSupplies();
    Widget app(int serial) => MaterialApp(
      home: MatchActivity(
        state: state,
        viewerSeat: 0,
        targetSeat: 0,
        emote: '👏',
        emoteSerial: serial,
      ),
    );
    await tester.pumpWidget(app(0));
    await tester.pumpWidget(app(1));
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      find.byWidgetPredicate(
        (widget) => widget is GameEmoteIcon && widget.emoji == '👏',
      ),
      findsOneWidget,
    );
    expect(find.text(state.players[0].id), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
