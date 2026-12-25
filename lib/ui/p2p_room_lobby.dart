part of 'p2p_room_page.dart';

extension _P2pRoomLobby on _P2pRoomPageState {
  Widget _startButton() => Semantics(
    identifier: 'p2p-start',
    child: FilledButton.icon(
      key: ValueKey('p2p-start'),
      style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
      onPressed: room.canStart
          ? () {
              try {
                room.start();
              } on Object catch (error) {
                _updateView(() => parseError = '$error');
              }
            }
          : null,
      icon: const Icon(Icons.play_arrow),
      label: Text(switch (true) {
        _ when room.botCount == 0 => 'Start multiplayer match',
        _ =>
          'Start with ${room.botCount} bot opponent${room.botCount == 1 ? '' : 's'}',
      }),
    ),
  );

  Widget _lobby() => Column(
    children: [
      Expanded(
        child: isCompactLandscape(context)
            ? _compactLobby()
            : _pane('P2P room ${room.roomId ?? ''}', [
                ..._lobbyControls(),
                ..._lobbyPlayers(),
                ..._lobbyAdvanced(),
              ]),
      ),
      if (room.isHost)
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: SizedBox(width: 560, child: _startButton()),
          ),
        ),
    ],
  );

  Widget _compactLobby() => SafeArea(
    bottom: false,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        children: [
          CompactPageHeader(
            title: 'P2P room ${room.roomId ?? ''}',
            onBack: _requestLeave,
            backId: 'p2p-back',
          ),
          const Divider(height: 8),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: ListView(
                    key: const ValueKey('p2p-main-pane'),
                    padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
                    children: [..._lobbyControls(), ..._lobbyAdvanced()],
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                    children: _lobbyPlayers(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  /// Holds its place while the invitation is prepared, so nothing below it
  /// moves when the link arrives.
  Widget _copyInviteButton() {
    final link = room.roomLink;
    if (link == null) {
      return FilledButton.icon(
        onPressed: null,
        icon: const Icon(Icons.copy),
        label: Text(
          room.signallingPreparing
              ? 'Preparing invitation…'
              : 'Invitation unavailable',
        ),
      );
    }
    return Semantics(
      identifier: 'p2p-copy-invite',
      child: FilledButton.icon(
        key: ValueKey('p2p-copy-invite'),
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: link));
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(GameNotice.snackBar(context, 'Invitation copied'));
          }
        },
        icon: const Icon(Icons.copy),
        label: const Text('Copy room invitation'),
      ),
    );
  }

  List<Widget> _lobbyControls() => [
    const MenuSection('Connection', icon: Icons.link),
    Semantics(
      identifier: room.connected ? 'p2p-connected' : 'p2p-connection-status',
      child: Text(switch (true) {
        _ when room.isHost => 'Hosting',
        _ => switch (true) {
          _ when room.connected => 'Connected to host · Seat ${room.seat! + 1}',
          _ => room.oneLinkGuest ? 'Connecting…' : 'Waiting for host…',
        },
      }),
    ),
    const SizedBox(height: 8),
    if (room.isHost) ...[
      Wrap(
        spacing: 8,
        children: [
          Semantics(
            identifier: 'p2p-fill-bots',
            child: TextButton.icon(
              key: ValueKey('p2p-fill-bots'),
              onPressed: room.botCount < room.availableBotSeats && !room.started
                  ? () => room.setBotCount(room.availableBotSeats)
                  : null,
              icon: const Icon(Icons.smart_toy_outlined),
              label: const Text('Fill with bots'),
            ),
          ),
          Semantics(
            identifier: 'p2p-remove-bots',
            child: TextButton(
              key: ValueKey('p2p-remove-bots'),
              onPressed: room.botCount > 0 && !room.started
                  ? () => room.setBotCount(0)
                  : null,
              child: const Text('Remove all bots'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      BotDifficultyPicker(
        difficulty: room.botDifficulty,
        onChanged: room.started ? null : room.setBotDifficulty,
      ),
      const SizedBox(height: 8),
      _copyInviteButton(),
    ] else if (room.answerLink case final String link) ...[
      _copy('response link', link),
      const SizedBox(height: 8),
      const Text('Send the response link to the host.'),
    ],
    const SizedBox(height: 8),
    if (!room.isHost) BotDifficultyPicker(difficulty: room.botDifficulty),
  ];

  List<Widget> _lobbyPlayers() => [
    Row(
      children: [
        Expanded(
          child: const MenuSection('Players', icon: Icons.groups_outlined),
        ),
        if (friendsAvailable && widget.friends != null)
          Semantics(
            identifier: 'p2p-friends',
            child: TextButton.icon(
              key: ValueKey('p2p-friends'),
              onPressed: widget.friends == null ? null : _openFriends,
              icon: const Icon(Icons.people_outline),
              label: Text(room.isHost ? 'Invite friends' : 'Friends'),
            ),
          ),
      ],
    ),
    for (var i = 0; i < room.capacity; i++)
      ListTile(
        key: ValueKey('lobby-player-$i'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        tileColor: i == room.seat
            ? Theme.of(context).colorScheme.secondaryContainer
            : null,
        dense: true,
        visualDensity: isCompactLandscape(context)
            ? VisualDensity.compact
            : VisualDensity.standard,
        leading: Icon(
          switch (true) {
            _ when room.botSeats.contains(i) => Icons.smart_toy_outlined,
            _ =>
              i < room.connectedPlayers.length && room.connectedPlayers[i]
                  ? Icons.check_circle_rounded
                  : Icons.person_outline,
          },
          color: switch (true) {
            _
                when !room.botSeats.contains(i) &&
                    i < room.connectedPlayers.length &&
                    room.connectedPlayers[i] =>
              (Theme.of(context).brightness == Brightness.dark
                  ? Colors.greenAccent.shade400
                  : Colors.green.shade700),
            _ => null,
          },
        ),
        title: Semantics(
          identifier: switch (true) {
            _ when room.botSeats.contains(i) => 'lobby-bot-$i',
            _ => i < room.players.length ? 'lobby-human-$i' : 'lobby-vacant-$i',
          },
          child: Text(
            switch (true) {
              _ when i < room.players.length =>
                room.botSeats.contains(i)
                    ? '${room.players[i]} · Bot'
                    : room.players[i],
              _ =>
                room.botSeats.contains(i)
                    ? 'Bot opponent (reserved)'
                    : 'Waiting for player…',
            },
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        // Every seat has a subtitle, so rows keep their height as players join.
        subtitle: switch (true) {
          _ when room.botSeats.contains(i) => const Text('Computer player'),
          _ when i >= room.players.length => const Text('Open seat'),
          _ => Semantics(
            identifier:
                i < room.connectedPlayers.length && room.connectedPlayers[i]
                ? 'lobby-connected-$i'
                : 'lobby-disconnected-$i',
            child: Text(switch (true) {
              _ when i == room.seat => 'You',
              _ =>
                i < room.connectedPlayers.length && room.connectedPlayers[i]
                    ? 'Connected'
                    : 'Disconnected',
            }),
          ),
        },
        trailing: switch (true) {
          _ when room.isHost && !room.started && i >= room.players.length =>
            IconButton(
              tooltip: room.botSeats.contains(i)
                  ? 'Remove bot opponent'
                  : 'Add bot opponent',
              icon: Icon(
                room.botSeats.contains(i)
                    ? Icons.remove_circle_outline
                    : Icons.add_circle_outline,
              ),
              onPressed: switch (true) {
                _ when room.botSeats.contains(i) => () => room.setBotCount(
                  room.botCount - 1,
                ),
                _ =>
                  room.botCount < room.availableBotSeats
                      ? () => room.setBotCount(room.botCount + 1)
                      : null,
              },
            ),
          _ => null,
        },
      ),
  ];

  /// Transient content goes last, so it can come and go without moving
  /// anything else.
  List<Widget> _lobbyAdvanced() => [
    const SizedBox(height: 8),
    _copyDiagnosticsButton(),
    if (room.isHost) ...[
      if (room.signallingError case final String error)
        Text(error, style: Theme.of(context).textTheme.bodySmall),
      if (room.roomLink == null &&
          (!room.enableSignalling || room.signallingError != null))
        ExpansionTile(
          title: const Text('Manual connection (advanced fallback)'),
          tilePadding: EdgeInsets.zero,
          children: [_manualPairing()],
        ),
    ] else if (!room.connected &&
        (room.oneLinkGuest || room.answerLink != null)) ...[
      const SizedBox(height: 16),
      TextField(
        controller: name,
        decoration: InputDecoration(
          labelText: room.oneLinkGuest
              ? 'Player name'
              : 'Player name (must be unique)',
          border: const OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: () => room.retryName(name.text),
        child: Text(
          room.oneLinkGuest
              ? 'Retry with this name'
              : 'Retry joining with this name',
        ),
      ),
    ],
  ];
}
