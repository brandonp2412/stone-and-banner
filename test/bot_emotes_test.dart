import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/bot_emotes.dart';
import 'package:stone_and_banner/engine/emotes.dart';
import 'package:stone_and_banner/engine/match.dart';

void main() {
  test('personalities are seeded, repeatable and diverse', () {
    final types = <BotTemperament>{};
    for (var seed = 0; seed < 100; seed++) {
      final type = BotEmotes.personality(seed, 1);
      expect(BotEmotes.personality(seed, 1), type);
      types.add(type);
    }
    expect(types, containsAll(BotTemperament.values));
  });
  test('replies have variable timing, varied emotes and silence', () {
    final delays = <Duration>{};
    final emojis = <String>{};
    var silence = 0;
    for (var serial = 0; serial < 200; serial++) {
      final reply = BotEmotes.reply(42, {1}, 0, '👋', serial);
      expect(reply, BotEmotes.reply(42, {1}, 0, '👋', serial));
      if (reply == null) {
        silence++;
      } else {
        expect(reply.seat, 1);
        expect(gameEmotes, contains(reply.emoji));
        delays.add(reply.delay);
        emojis.add(reply.emoji);
      }
    }
    expect(silence, inExclusiveRange(0, 200));
    expect(delays.length, greaterThan(10));
    expect(emojis.length, greaterThan(1));
    expect(BotEmotes.reply(42, {1}, 1, '👋', 0), isNull);
  });
  test('spontaneous bot banter is uncommon', () {
    final base = MatchEngine.newGame([
      'Human',
      'Bot',
      'Other',
    ], 42).copyWith(active: 1);
    var count = 0;
    for (var i = 1; i <= 400; i++) {
      final before = base.copyWith(events: List.filled(i, const EndTurn()));
      final after = before.copyWith(
        events: [...before.events, const EndTurn()],
      );
      if (BotEmotes.action(before, after, {1}) != null) count++;
    }
    expect(count, inExclusiveRange(0, 40));
  });
}
