import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/ui/p2p_room_page.dart';

void main() {
  testWidgets('host player count is restored when multiplayer reopens', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: P2pRoomPage()));
    await tester.pumpAndSettle();
    final playerCount = find.byType(SegmentedButton<int>);
    expect(tester.widget<SegmentedButton<int>>(playerCount).selected, {3});

    await tester.tap(find.text('5 players'));
    await tester.pumpAndSettle();
    expect(tester.widget<SegmentedButton<int>>(playerCount).selected, {5});

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const MaterialApp(home: P2pRoomPage()));
    await tester.pumpAndSettle();
    expect(tester.widget<SegmentedButton<int>>(playerCount).selected, {5});
  });

  testWidgets('back navigation cannot silently terminate an active host room', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const P2pRoomPage()),
              ),
              child: const Text('Open multiplayer'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open multiplayer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Host game'));
    await tester.pumpAndSettle();
    expect(find.textContaining('P2P room'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Leave multiplayer?'), findsOneWidget);
    expect(find.textContaining('P2P room'), findsOneWidget);
    await tester.tap(find.text('Stay in room'));
    await tester.pumpAndSettle();
    expect(find.text('Leave multiplayer?'), findsNothing);
    expect(find.textContaining('P2P room'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave room'));
    await tester.pumpAndSettle();
    expect(find.text('Open multiplayer'), findsOneWidget);
  });
}
