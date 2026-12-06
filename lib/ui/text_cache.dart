import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';

/// Laid-out paragraphs reused across animation frames.
///
/// Laying out text is the costly part of painting it, and on Linux every
/// layout of a glyph missing from the bundled font also queries fontconfig.
/// Painters animate many frames with the same labels, so keep the layouts.
class LaidOutTextCache {
  LaidOutTextCache({this.capacity = 128});

  final int capacity;
  final _entries = <Object, TextPainter>{};

  TextPainter get(Object key, TextPainter Function() create) {
    final hit = _entries.remove(key);
    if (hit != null) return _entries[key] = hit;
    if (_entries.length >= capacity) {
      _entries.remove(_entries.keys.first)!.dispose();
    }
    return _entries[key] = create()..layout();
  }
}

/// Symbols drawn as text that the bundled NotoSans font does not contain.
/// Keep in sync with the strings in lib/; a test checks this list.
const fallbackGlyphs =
    '→⌚⌛⚔✦✨🃏🌾🍂🎉🎭🎺🏆🏰🐑👉👋👏👑💔📦📨🔥😂😄😈😎😏😤🙄🛡🤔🤝🤡🦹🪙';

/// Families named for colour emoji, ahead of the system fallback.
const emojiFontFallback = [
  'Noto Color Emoji',
  'Apple Color Emoji',
  'Segoe UI Emoji',
];

/// Loads the fallback typefaces for [fallbackGlyphs] after startup.
///
/// The first layout of a colour emoji opens the system emoji font, and each
/// new combination of font families and weight resolves its fonts again.
/// Either takes several milliseconds; during gameplay that drops a frame.
/// Warm every family list and weight the app draws these symbols with,
/// one glyph per task so that each task is short and runs between frames.
void prewarmFallbackGlyphs() {
  const weights = [
    FontWeight.w400,
    FontWeight.w500,
    FontWeight.w600,
    FontWeight.w700,
    FontWeight.w800,
    FontWeight.w900,
  ];
  final styles = [
    // Painters use the default family; widgets inherit NotoSans.
    for (final family in const [null, 'NotoSans'])
      for (final fallback in const [null, emojiFontFallback])
        for (final weight in weights)
          TextStyle(
            fontFamily: family,
            fontFamilyFallback: fallback,
            fontWeight: weight,
          ),
  ];
  for (final style in styles) {
    for (final glyph in fallbackGlyphs.runes) {
      SchedulerBinding.instance.scheduleTask(() {
        TextPainter(
            text: TextSpan(text: String.fromCharCode(glyph), style: style),
            textDirection: TextDirection.ltr,
          )
          ..layout()
          ..dispose();
      }, Priority.animation);
    }
  }
  SchedulerBinding.instance.scheduleTask(
    prerasterBurstGlyphs,
    Priority.animation,
  );
}

/// Board burst glyphs and their sizes in `board_event_effects.dart`.
const _burstGlyphs = [
  ('✨', 37.0, Color(0xff75ecc4)),
  ('🦹', 37.0, Color(0xffffa783)),
  ('⚔️', 37.0, Color(0xffc5adff)),
  ('✦', 37.0, Color(0xfff3cf88)),
  ('🔥', 54.0, Color(0xffff7656)),
];

/// Rasterizes the board burst glyphs offscreen, one at a time.
///
/// The renderer caches glyph bitmaps per size. Drawing a colour emoji at a
/// new size takes several milliseconds of raster time, enough to drop the
/// first frame of the effect. Offscreen images share that cache.
Future<void> prerasterBurstGlyphs() async {
  final view = ui.PlatformDispatcher.instance.implicitView;
  if (view == null) return;
  final ratio = view.devicePixelRatio;
  for (final (glyph, size, color) in _burstGlyphs) {
    final text = TextPainter(
      text: TextSpan(
        text: glyph,
        style: TextStyle(fontSize: size, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(ratio);
    text.paint(canvas, Offset.zero);
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      (text.width * ratio).ceil().clamp(1, 512),
      (text.height * ratio).ceil().clamp(1, 512),
    );
    image.dispose();
    picture.dispose();
    text.dispose();
  }
}
