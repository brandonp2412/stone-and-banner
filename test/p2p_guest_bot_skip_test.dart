import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/network/p2p_room.dart';
import 'package:stone_and_banner/network/room_protocol.dart';

void main() {
  P2pRoom joinedGuest(MatchState state) {
    final room = P2pRoom(enableSignalling: false);
    room.receiveGuestMessageForTest({'op': 'welcome', 'seat': 2});
    room.receiveGuestMessageForTest({
      'op': 'lobby',
      'capacity': 3,
      'players': ['Tyla', 'Mira', 'Brandon'],
      'connected': [true, true, true],
      'started': true,
      'bots': [1],
    });
    return room;
  }

  Map<String, dynamic> snapshot(
    MatchState state,
    int version, {
    bool? skipping,
    bool? autoSkip,
  }) => {
    'op': 'state',
    'version': version,
    'generation': 0,
    'view': RoomProtocol.view(state, 2),
    'skippingBots': ?skipping,
    'autoSkipBots': ?autoSkip,
  };

  test('a guest presents bot turns the way the host skips them', () {
    final state = MatchEngine.newGame([
      'Tyla',
      'Mira',
      'Brandon',
    ], 4613).copyWith(active: 1, phase: MatchPhase.roll);
    final room = joinedGuest(state);
    addTearDown(room.dispose);

    room.receiveGuestMessageForTest(
      snapshot(state, 1, skipping: true, autoSkip: true),
    );
    expect(room.skippingBots, isTrue);
    expect(room.autoSkipBots, isTrue);
    expect(
      room.canFastForwardBots && !room.autoSkipBots,
      isFalse,
      reason: 'The host already skips every bot turn',
    );

    room.receiveGuestMessageForTest(
      snapshot(state.copyWith(active: 2), 2, skipping: false, autoSkip: true),
    );
    expect(room.skippingBots, isFalse);
    expect(room.autoSkipBots, isTrue);
  });

  test('a guest ignores its own auto-skip setting during a match', () {
    final state = MatchEngine.newGame([
      'Tyla',
      'Mira',
      'Brandon',
    ], 4613).copyWith(active: 1, phase: MatchPhase.roll);
    final room = joinedGuest(state);
    addTearDown(room.dispose);
    room.receiveGuestMessageForTest(snapshot(state, 1));
    room.setAutoSkipBots(true);
    expect(room.autoSkipBots, isFalse);
    expect(room.skippingBots, isFalse);
    expect(room.canFastForwardBots && !room.autoSkipBots, isTrue);
  });

  test('a host with auto-skip on reports the bot turn as skipped', () {
    final room = P2pRoom(
      botMoveDelay: const Duration(seconds: 10),
      enableSignalling: false,
    );
    addTearDown(room.dispose);
    room.host('Host', 3, 4613);
    room.setBotCount(2);
    room.start();
    room.replaceHostStateForTest((initial) {
      var s = initial;
      for (var i = 0; i < 6; i++) {
        s = MatchEngine.apply(
          s,
          PlaceVillage(MatchEngine.legalVertices(s).first),
        );
        s = MatchEngine.apply(s, PlaceRoad(MatchEngine.legalEdges(s).first));
      }
      return s.copyWith(active: 2, phase: MatchPhase.actions);
    });
    expect(room.skippingBots, isFalse);
    room.setAutoSkipBots(true);
    expect(room.skippingBots, isTrue);
  });
}
