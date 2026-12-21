import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/network/p2p_room.dart';
import 'package:stone_and_banner/network/room_protocol.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;

void main() {
  test('guests of a lobby the host closed stop reconnecting', () {
    final room = P2pRoom(enableSignalling: false);
    addTearDown(room.dispose);
    room.roomId = 'test-room';
    room.receiveGuestMessageForTest({
      'op': 'welcome',
      'room': 'test-room',
      'seat': 1,
    });
    room.receiveGuestMessageForTest({'op': 'closed'});
    expect(room.hostClosed, isTrue);
    expect(room.message, 'The host closed this lobby.');
    expect(room.canReconnectGuest, isFalse);
  });

  test(
    'guest stays paused until the replacement channel delivers fresh state',
    () {
      final room = P2pRoom(enableSignalling: false);
      addTearDown(room.dispose);
      room.roomId = 'test-room';
      final old = tableWithSupplies().copyWith(active: 2);
      final current = old.copyWith(active: 1, turnSerial: old.turnSerial + 1);
      void welcome() => room.receiveGuestMessageForTest({
        'op': 'welcome',
        'room': 'test-room',
        'seat': 1,
      });
      void lobby(List<bool> connected) => room.receiveGuestMessageForTest({
        'op': 'lobby',
        'capacity': 4,
        'players': ['Ada', 'Ben', 'Cora', 'Dee'],
        'connected': connected,
        'started': true,
        'bots': [2, 3],
      });
      void snapshot(MatchState state, int version, int remaining) =>
          room.receiveGuestMessageForTest({
            'op': 'state',
            'version': version,
            'generation': 0,
            'turnRemainingMs': remaining,
            'view': RoomProtocol.view(state, 1),
          });
      welcome();
      lobby([true, true, true, true]);
      expect(room.paused, isTrue);
      snapshot(old, 12, 83000);
      expect(room.paused, isFalse);
      expect(room.canFastForwardBots, isTrue);
      lobby([true, false, true, true]);
      expect(room.paused, isTrue);
      welcome();
      lobby([true, true, true, true]);
      expect(room.paused, isTrue);
      expect(room.canFastForwardBots, isFalse);
      snapshot(current, 13, 63000);
      expect(room.paused, isFalse);
      expect(room.game!.actingSeat, 1);
      expect(room.canFastForwardBots, isFalse);
      expect(room.turnSecondsRemaining, 63);
      snapshot(old, 12, 150000);
      expect(room.game!.actingSeat, 1);
      expect(room.turnSecondsRemaining, 63);
    },
  );

  test('bot considering a human trade cannot expose fast-forward', () {
    final room = P2pRoom(
      enableSignalling: false,
      botMoveDelay: const Duration(seconds: 30),
    );
    addTearDown(room.dispose);
    room.host('Ada', 4, 804);
    room.setBotCount(3);
    room.start();
    final state = tableWithSupplies().copyWith(active: 0);
    room.replaceHostStateForTest(
      (_) => MatchEngine.apply(
        state,
        const ProposeTrade(1, Resource.wood, 1, Resource.wool, 1),
      ),
    );
    expect(room.botsActing, isTrue);
    expect(room.game!.actingSeat, 0);
    expect(room.canFastForwardBots, isFalse);
  });

  testWidgets(
    'an expired roll does not start another full clock for the same turn',
    (tester) async {
      final room = P2pRoom(
        enableSignalling: false,
        botMoveDelay: const Duration(seconds: 30),
      );
      room.host('Ada', 4, 804);
      room.setBotCount(3);
      room.start();
      try {
        room.replaceHostStateForTest((_) {
          var state = tableWithSupplies().copyWith(
            active: 0,
            phase: MatchPhase.roll,
          );
          while (true) {
            final (a, b) = MatchEngine.expectedDice(state);
            if (a + b != 7) return state;
            state = state.copyWith(rollCount: state.rollCount + 1);
          }
        });
        expect(room.turnSecondsRemaining, 150);
        final serial = room.game!.turnSerial;
        await tester.pump(const Duration(seconds: 150));
        expect(room.game!.turnSerial, serial);
        expect(room.game!.phase, MatchPhase.actions);
        expect(room.turnSecondsRemaining, lessThanOrEqualTo(1));
        await tester.pump(const Duration(seconds: 1));
        expect(room.game!.turnSerial, greaterThan(serial));
      } finally {
        room.dispose();
        await tester.pump(const Duration(seconds: 31));
      }
    },
  );

  for (final size in [
    const Size(393, 852),
    const Size(844, 390),
    const Size(1280, 800),
  ]) {
    testWidgets(
      'human keeps turn controls and authoritative timer after reconnect at $size',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'gameplay_hints_enabled': false,
        });
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final state = tableWithSupplies();
        var remaining = 63;
        var skipped = 0;
        final events = <MatchEvent>[];
        Future<void> render({required bool paused}) async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: MatchView(
                  state: state,
                  online: true,
                  viewingSeat: state.active,
                  computerSeats: const {1, 2, 3},
                  multiplayerPaused: paused,
                  observing: paused,
                  onlineTurnSeconds: remaining,
                  readOnlineTurnSeconds: () => remaining,
                  onFastForward: () => skipped++,
                  onEvent: events.add,
                ),
              ),
            ),
          );
          await tester.pump();
        }

        await render(paused: true);
        expect(find.byKey(const ValueKey('fast-forward-bots')), findsNothing);
        await render(paused: false);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('fast-forward-bots')), findsNothing);
        final timer = find.byKey(ValueKey('player-turn-timer-${state.active}'));
        expect(timer, findsOneWidget);
        expect(tester.widget<Text>(timer).data, contains('1:03'));
        remaining = 41;
        await tester.pump(const Duration(seconds: 1));
        expect(tester.widget<Text>(timer).data, contains('0:41'));
        final done = find.byKey(const ValueKey('turn-actions'));
        expect(tester.widget<FilledButton>(done).onPressed, isNotNull);
        expect(skipped, 0);
        if (size.width < 900) {
          await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('mobile-turn-timer')), findsNothing);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
