import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/ui/lobby_join_feedback.dart';

void main() {
  test('announces only newly connected human peers', () {
    final feedback = LobbyJoinFeedback();
    addTearDown(feedback.dispose);
    List<String> update(
      List<String> players,
      List<bool> connected, {
      int? ownSeat = 0,
      Set<int> bots = const {},
      bool inLobby = true,
    }) => feedback.update(
      players: players,
      connected: connected,
      ownSeat: ownSeat,
      botSeats: bots,
      inLobby: inLobby,
    );
    expect(update(['Host'], [true]), isEmpty);
    expect(update(['Host', 'Ben'], [true, true]), ['Ben']);
    expect(update(['Host', 'Ben'], [true, true]), isEmpty);
    expect(
      update(['Host', 'Ben', 'Bot'], [true, true, true], bots: {2}),
      isEmpty,
    );
    expect(update(['Host', 'Ben'], [true, false]), isEmpty);
    expect(update(['Host', 'Ben'], [true, true]), ['Ben']);
    expect(
      update(['Host', 'Ben', 'Cat'], [true, true, true], inLobby: false),
      isEmpty,
    );
  });
  test('guest does not receive spurious notifications for existing seats', () {
    final feedback = LobbyJoinFeedback();
    addTearDown(feedback.dispose);
    List<String> update(List<String> players) => feedback.update(
      players: players,
      connected: List.filled(players.length, true),
      ownSeat: 1,
      botSeats: {},
      inLobby: true,
    );
    expect(update([]), isEmpty);
    expect(update(['Host', 'Guest']), isEmpty);
    expect(update(['Host', 'Guest', 'New']), ['New']);
  });
}
