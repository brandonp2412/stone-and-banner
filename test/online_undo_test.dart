import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/network/room_host.dart';

/// Advances [room] until its active player has just placed a road on their
/// own turn, returning that seat.
int _placeOwnRoad(HostedRoom room) {
  var ids = 0;
  for (var guard = 0; guard < 400; guard++) {
    final s = room.state!;
    if (s.phase != MatchPhase.actions || s.tactical != null) {
      expect(room.advanceIdle(room.version), isTrue);
      continue;
    }
    for (var edge = 0; edge < s.topology.edges.length; edge++) {
      if (!MatchEngine.legalRoad(s, edge)) continue;
      final before = room.version;
      final reply = room.move(
        s.active,
        'road-${ids++}',
        before,
        PlaceRoad(edge).toJson(),
      );
      if (reply['ok'] == true && room.version == before + 1) return s.active;
    }
    room.move(s.active, 'end-${ids++}', room.version, const EndTurn().toJson());
  }
  fail('No affordable road within the search window.');
}

HostedRoom _startedRoom() {
  final room = HostedRoom('UNDO', 3, 4242);
  for (final name in ['Host', 'Guest', 'Mira']) {
    room.join(name);
  }
  room.start(0);
  return room;
}

void main() {
  test('only the acting seat may undo its own last deterministic action', () {
    final room = _startedRoom();
    final seat = _placeOwnRoad(room);
    final other = (seat + 1) % 3;
    final roads = room.state!.roads.length;
    final version = room.version;

    expect(room.canUndoFor(seat), isTrue);
    expect(room.canUndoFor(other), isFalse);
    expect(room.undo(other, 'u-other', version)['ok'], isFalse);
    expect(room.undo(seat, 'u-stale', version - 1)['error'], contains('Stale'));
    expect(room.version, version);

    final reply = room.undo(seat, 'u-ok', version);
    expect(reply['ok'], isTrue);
    expect(room.version, version - 1);
    expect(room.state!.roads.length, roads - 1);
    // One step only: the checkpoint is consumed.
    expect(room.canUndoFor(seat), isFalse);
    expect(room.undo(seat, 'u-again', room.version)['ok'], isFalse);
  });

  test('ending the turn voids the undo checkpoint', () {
    final room = _startedRoom();
    final seat = _placeOwnRoad(room);
    expect(room.canUndoFor(seat), isTrue);
    expect(
      room.move(seat, 'end', room.version, const EndTurn().toJson())['ok'],
      isTrue,
    );
    expect(room.canUndoFor(seat), isFalse);
    expect(room.canUndoFor((seat + 1) % 3), isFalse);
  });
}
