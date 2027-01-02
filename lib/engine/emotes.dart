/// Ephemeral reactions accepted by the game and network.
const gameEmotes = {
  '👋',
  '😂',
  '😤',
  '😏',
  '👏',
  '🤝',
  '😎',
  '👉⌚',
  '🙄',
  '🤔',
};

/// One reaction as the room announced it, in announcement order.
typedef EmoteEvent = ({int seat, String emoji, int serial});
