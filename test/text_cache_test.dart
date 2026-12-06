import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/ui/text_cache.dart';

void main() {
  test('every symbol missing from NotoSans is prewarmed', () {
    // Characters outside ASCII that the bundled NotoSans faces do contain.
    const inNotoSans = {'·', '…', '’', '–', '−', '×'};
    const variationSelector = 0xfe0f;
    final missing = <String>{};
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      for (final rune in file.readAsStringSync().runes) {
        final glyph = String.fromCharCode(rune);
        if (rune < 0x7f || rune == variationSelector) continue;
        if (inNotoSans.contains(glyph)) continue;
        if (!fallbackGlyphs.contains(glyph)) missing.add(glyph);
      }
    }
    expect(missing, isEmpty);
  });

  test('laid-out text is reused and evicted oldest first', () {
    final cache = LaidOutTextCache(capacity: 2);
    var created = 0;
    TextPainter make(String text) {
      created++;
      return TextPainter(
        text: TextSpan(text: text),
        textDirection: TextDirection.ltr,
      );
    }

    final a = cache.get('a', () => make('a'));
    expect(cache.get('a', () => make('a')), same(a));
    cache.get('b', () => make('b'));
    cache.get('a', () => make('a'));
    cache.get('c', () => make('c'));
    expect(created, 3);
    expect(cache.get('a', () => make('a')), same(a));
    cache.get('b', () => make('b'));
    expect(created, 4);
  });
}
