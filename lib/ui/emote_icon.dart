import 'package:flutter/material.dart';

/// Reactions use the same pre-antialiased art in every Flutter renderer.
/// Other activity symbols retain their existing system-emoji fallback.
class GameEmoteIcon extends StatelessWidget {
  const GameEmoteIcon(this.emoji, {super.key, this.size = 24});

  final String emoji;
  final double size;

  static const _art = {
    '👋': ('wave', 'Waving hand'),
    '😄': ('laugh', 'Laughing face'),
    '😤': ('angry', 'Angry face'),
    '😏': ('smirk', 'Cheeky face'),
    '👏': ('clap', 'Clapping hands'),
    '🤝': ('handshake', 'Handshake'),
    '😎': ('cool', 'Sunglasses face'),
    '👉⌚': ('hurry-up', 'Hurry up – pointing at a watch'),
    '🙄': ('eye-roll', 'Rolling eyes'),
    '😂': ('tears', 'Laughing with tears'),
    '🤔': ('thinking', 'Thinking face'),
    '😈': ('devil', 'Cheeky devil emoji'),
  };
  static const _resolutions = [24, 48, 96, 192, 384];

  @override
  Widget build(BuildContext context) {
    final art = _art[emoji];
    if (art == null) {
      return Text(
        emoji,
        style: TextStyle(
          fontSize: size,
          fontFamilyFallback: const [
            'Noto Color Emoji',
            'Apple Color Emoji',
            'Segoe UI Emoji',
          ],
        ),
      );
    }
    // Allow headroom for the existing elastic bounce and select against
    // physical pixels, rather than scaling a fixed 256px runtime texture.
    final pixels = size * MediaQuery.devicePixelRatioOf(context) * 1.25;
    final resolution = _resolutions.firstWhere(
      (value) => value >= pixels,
      orElse: () => _resolutions.last,
    );
    final width = emoji == '👉⌚' ? size * 1.35 : size;
    return Semantics(
      label: art.$2,
      excludeSemantics: true,
      child: Image.asset(
        'assets/icons/emotes/${art.$1}-$resolution.png',
        width: width,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
      ),
    );
  }
}
