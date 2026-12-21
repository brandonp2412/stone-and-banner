import 'dart:async';

import 'package:material_ui/material_ui.dart';

class LobbyJoinFeedback {
  Map<int, String>? _connected;
  final _message = ValueNotifier<String?>(null);
  Timer? _dismiss;

  void dispose() {
    _dismiss?.cancel();
    _message.dispose();
  }

  List<String> update({
    required List<String> players,
    required List<bool> connected,
    required int? ownSeat,
    required Iterable<int> botSeats,
    required bool inLobby,
  }) {
    if (!inLobby || ownSeat == null) {
      _connected = null;
      _dismiss?.cancel();
      _message.value = null;
      return [];
    }
    // Welcome may arrive before the first complete lobby snapshot.
    if (ownSeat >= players.length || ownSeat >= connected.length) return [];
    final current = {
      for (var i = 0; i < players.length && i < connected.length; i++)
        if (i != ownSeat && !botSeats.contains(i) && connected[i])
          i: players[i],
    };
    final previous = _connected;
    _connected = current;
    if (previous == null && ownSeat != 0) return [];
    return [
      for (final entry in current.entries)
        if (previous?[entry.key] != entry.value) entry.value,
    ];
  }

  void announce(List<String> names) {
    if (names.isEmpty) return;
    _dismiss?.cancel();
    _message.value = '${names.join(' & ')} joined the lobby';
    _dismiss = Timer(const Duration(seconds: 4), () => _message.value = null);
  }

  Widget overlay(Widget lobby) => Stack(
    fit: StackFit.expand,
    children: [
      lobby,
      Positioned(
        top: 8,
        left: 12,
        right: 12,
        child: IgnorePointer(
          child: SafeArea(
            bottom: false,
            child: Center(
              child: ValueListenableBuilder<String?>(
                valueListenable: _message,
                builder: (context, message, _) => AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: message == null
                      ? const SizedBox.shrink()
                      : Semantics(
                          liveRegion: true,
                          identifier: 'lobby-join-toast',
                          child: Material(
                            key: ValueKey(message),
                            elevation: 6,
                            color: Theme.of(context)
                                .colorScheme
                                .secondaryContainer,
                            borderRadius: BorderRadius.circular(24),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 9,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.person_add_alt_1_rounded,
                                    size: 20,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSecondaryContainer,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      message,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSecondaryContainer,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
