part of 'p2p_room_page.dart';

extension _P2pRoomLobby on _P2pRoomPageState {
  Widget _startButton() => FilledButton.icon(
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
    label: Text(
      room.botCount == 0
          ? 'Start multiplayer match'
          : 'Start with ${room.botCount} bot opponent${room.botCount == 1 ? '' : 's'}',
    ),
  );

  Widget _lobby() => Column(
    children: [
      Expanded(
        child: isCompactLandscape(context)
            ? _compactLobby()
            : _pane([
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
          ),
          const Divider(height: 8),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
                    children: [
                      ..._lobbyControls(showTitle: false),
                      ..._lobbyAdvanced(),
                    ],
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

  List<Widget> _lobbyControls({bool showTitle = true}) => [
    if (showTitle)
      Text(
        'P2P room ${room.roomId ?? ''}',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
    const SizedBox(height: 8),
    Text(
      room.isHost
          ? 'You are hosting. Share one invitation with your friends.'
          : room.connected
          ? 'Connected to host · Seat ${room.seat! + 1}'
          : room.oneLinkGuest
          ? 'Connecting to the host automatically…'
          : 'Waiting for the host to apply your response link…',
    ),
    const SizedBox(height: 8),
    if (room.isHost) ...[
      Wrap(
        spacing: 8,
        children: [
          TextButton.icon(
            onPressed: room.botCount < room.availableBotSeats && !room.started
                ? () => room.setBotCount(room.availableBotSeats)
                : null,
            icon: const Icon(Icons.smart_toy_outlined),
            label: const Text('Fill with bots'),
          ),
          TextButton(
            onPressed: room.botCount > 0 && !room.started
                ? () => room.setBotCount(0)
                : null,
            child: const Text('Remove all bots'),
          ),
        ],
      ),
      if (room.botCount > 0) ...[
        const SizedBox(height: 8),
        BotDifficultyPicker(
          difficulty: room.botDifficulty,
          onChanged: room.started ? null : room.setBotDifficulty,
        ),
      ],
      const SizedBox(height: 8),
      if (room.signallingPreparing)
        const Text('Preparing your one-link invitation…'),
      if (room.roomLink case final String link) ...[
        FilledButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: link));
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Invitation copied')),
              );
            }
          },
          icon: const Icon(Icons.copy),
          label: const Text('Copy room invitation'),
        ),
      ],
    ] else if (room.oneLinkGuest && !room.connected) ...[
      const Text(
        'Not connected yet? If your player name is taken, '
        'choose another and retry without reopening the invite.',
      ),
      const SizedBox(height: 8),
      TextField(
        controller: name,
        decoration: const InputDecoration(
          labelText: 'Player name',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: () => room.retryName(name.text),
        child: const Text('Retry with this name'),
      ),
    ] else if (room.answerLink case final String link) ...[
      _copy('response link', link),
      const SizedBox(height: 8),
      const Text(
        'Send this link back to the host. Keep both apps or browser tabs open.',
      ),
      if (!room.connected) ...[
        const SizedBox(height: 8),
        TextField(
          controller: name,
          decoration: const InputDecoration(
            labelText: 'Player name (must be unique)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => room.retryName(name.text),
          child: const Text('Retry joining with this name'),
        ),
      ],
    ],
    const SizedBox(height: 8),
    if (!room.isHost && room.botCount > 0)
      BotDifficultyPicker(difficulty: room.botDifficulty),
  ];

  List<Widget> _lobbyPlayers() => [
    Row(
      children: [
        Expanded(
          child: Text(
            'Players',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        TextButton.icon(
          onPressed: widget.friends == null ? null : _openFriends,
          icon: const Icon(Icons.people_outline),
          label: Text(room.isHost ? 'Invite friends' : 'Friends'),
        ),
      ],
    ),
    for (var i = 0; i < room.capacity; i++)
      ListTile(
        dense: true,
        visualDensity: isCompactLandscape(context)
            ? VisualDensity.compact
            : VisualDensity.standard,
        leading: Icon(
          room.botSeats.contains(i)
              ? Icons.smart_toy_outlined
              : i < room.connectedPlayers.length && room.connectedPlayers[i]
              ? Icons.link
              : Icons.link_off,
        ),
        title: Text(
          i < room.players.length
              ? room.botSeats.contains(i)
                    ? '${room.players[i]} · Bot'
                    : room.players[i]
              : room.botSeats.contains(i)
              ? 'Bot opponent (reserved)'
              : 'Waiting for player…',
        ),
        subtitle: isCompactLandscape(context) ? null : Text('Seat ${i + 1}'),
        trailing: room.isHost && !room.started && i >= room.players.length
            ? IconButton(
                tooltip: room.botSeats.contains(i)
                    ? 'Remove bot opponent'
                    : 'Add bot opponent',
                icon: Icon(
                  room.botSeats.contains(i)
                      ? Icons.remove_circle_outline
                      : Icons.add_circle_outline,
                ),
                onPressed: room.botSeats.contains(i)
                    ? () => room.setBotCount(room.botCount - 1)
                    : room.botCount < room.availableBotSeats
                    ? () => room.setBotCount(room.botCount + 1)
                    : null,
              )
            : null,
      ),
  ];

  List<Widget> _lobbyAdvanced() => [
    const SizedBox(height: 8),
    if (room.isHost) ...[
      if (room.signallingError case final String error)
        Text(error, style: Theme.of(context).textTheme.bodySmall),
      if (!room.signallingPreparing && room.roomLink == null)
        _manualPairing()
      else
        ExpansionTile(
          title: const Text('Advanced: manual pairing fallback'),
          tilePadding: EdgeInsets.zero,
          children: [_manualPairing()],
        ),
    ],
    if (room.networkDiagnostic != null) ...[
      Text(
        room.networkDiagnostic!,
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 8),
    ],
    if (room.connectionPath != null) ...[
      Row(
        children: [
          const Icon(Icons.lock_outline, size: 16),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              room.connectionPath!,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
    ],
    _copyDiagnosticsButton(),
    const SizedBox(height: 8),
    const Text(
      'WebRTC tries a direct connection first. Restrictive NATs can use '
      'the encrypted free TURN relay; if its monthly quota is exhausted, '
      'only direct connections remain. Your IP may be visible to peers '
      'and STUN servers.',
    ),
  ];
}
