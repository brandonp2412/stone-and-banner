part of 'p2p_room_page.dart';

extension _P2pRoomSetup on _P2pRoomPageState {
  Widget _pane(String title, List<Widget> children) {
    final showHeader = MediaQuery.sizeOf(context).width < 900;
    return SafeArea(
      child: Column(
        children: [
          if (showHeader)
            CompactPageHeader(
              title: title,
              onBack: _requestLeave,
              backId: 'p2p-back',
            ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isCompactLandscape(context) ? 730 : 590,
                ),
                child: ListView(
                  key: const ValueKey('p2p-main-pane'),
                  padding: EdgeInsets.all(isCompactLandscape(context) ? 8 : 20),
                  children: [
                    if (!showHeader)
                      Text(
                        title,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ...children,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Host and join are independent flows, so lay them out side-by-side on
  /// a phone in landscape rather than pushing Host below the first screen.
  Widget _compactSetup() => SafeArea(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        children: [
          CompactPageHeader(
            title: 'Multiplayer',
            onBack: _requestLeave,
            backId: 'p2p-back',
          ),
          const Divider(height: 8),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(4, 8, 12, 4),
                    children: [
                      Text(
                        'Join a friend',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Semantics(
                        identifier: 'p2p-invite-field',
                        child: TextField(
                          key: ValueKey('p2p-invite-field'),
                          controller: inviteField,
                          maxLines: 1,
                          decoration: InputDecoration(
                            isDense: true,
                            suffixIcon: IconButton(
                              key: ValueKey('p2p-paste-invite'),
                              onPressed: _pasteInvite,
                              icon: const Icon(Icons.paste),
                              tooltip: 'Paste invitation',
                            ),
                            labelText: 'Invitation link',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Semantics(
                        identifier: 'p2p-use-invite',
                        child: OutlinedButton.icon(
                          key: ValueKey('p2p-use-invite'),
                          onPressed: _useInviteLink,
                          icon: const Icon(Icons.link),
                          label: const Text('Join invitation'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Paste a room link to connect.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
                    children: [
                      Text(
                        'Host a game',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Semantics(
                        identifier: 'p2p-name',
                        child: TextField(
                          key: ValueKey('p2p-name'),
                          controller: name,
                          maxLength: 32,
                          decoration: const InputDecoration(
                            isDense: true,
                            counterText: '',
                            labelText: 'Your player name',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _choiceGrid([
                        for (final count in [3, 4, 5, 6])
                          Semantics(
                            identifier: 'p2p-seats-$count',
                            child: ChoiceChip(
                              key: ValueKey('p2p-seats-$count'),
                              showCheckmark: false,
                              label: SizedBox(
                                width: double.infinity,
                                child: Text(
                                  '$count players',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                              selected: seats == count,
                              onSelected: (_) => _selectHostSeats(count),
                            ),
                          ),
                      ]),
                      const SizedBox(height: 8),
                      _hostButton(),
                      ..._hostExtras(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  bool get _hasSavedSeat {
    final key = incoming?['key'];
    return key is String && P2pTransport.guestSession(key) != null;
  }

  Widget _setup() => switch (true) {
    _ when incoming?['type'] == 'answer' => _answerPage(),
    _ when incoming != null => _invitationPage(),
    _ when isCompactLandscape(context) => _compactSetup(),
    _ => _hostOrJoin(),
  };

  /// Equal-width choice chips laid out on a grid, matching offline setup.
  Widget _choiceGrid(List<Widget> children, {int columns = 2}) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final count = math.min(
        columns,
        (box.maxWidth / (95 * scale)).floor().clamp(1, columns),
      );
      final width = (box.maxWidth - (count - 1) * 8) / count;
      return Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );

  Widget _nameField() => Semantics(
    identifier: 'p2p-name',
    child: TextField(
      key: ValueKey('p2p-name'),
      controller: name,
      maxLength: 32,
      textCapitalization: TextCapitalization.words,
      decoration: const InputDecoration(
        counterText: '',
        labelText: 'Your player name',
        border: OutlineInputBorder(),
      ),
    ),
  );

  List<Widget> _hostChildren() => [
    const MenuSection('Host a game', icon: Icons.flag_outlined),
    const SizedBox(height: 4),
    _nameField(),
    const MenuSection('Total players', icon: Icons.event_seat_outlined),
    _choiceGrid([
      for (final count in [3, 4, 5, 6])
        Semantics(
          identifier: 'p2p-seats-$count',
          child: ChoiceChip(
            key: ValueKey('p2p-seats-$count'),
            label: SizedBox(
              width: double.infinity,
              child: Text('$count players', textAlign: TextAlign.center),
            ),
            selected: seats == count,
            onSelected: (_) => _selectHostSeats(count),
          ),
        ),
    ]),
    const SizedBox(height: 8),
    Text(
      'Empty seats can be filled with bots in the lobby.',
      style: TextStyle(
        color: gameColor(context, const Color(0xffabbfc2)),
        fontSize: 12,
      ),
    ),
  ];

  Widget _hostButton() => Semantics(
    identifier: 'p2p-host',
    child: FilledButton.icon(
      key: ValueKey('p2p-host'),
      style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
      onPressed: _host,
      icon: const Icon(Icons.groups),
      label: const Text('Host game'),
    ),
  );

  List<Widget> _hostExtras() => [
    if (_savedHost != null)
      TextButton.icon(
        key: const ValueKey('p2p-resume-host'),
        onPressed: _resumeHostedMatch,
        icon: const Icon(Icons.history),
        label: const Text('Resume hosted match'),
      ),
    if (!kIsWeb)
      TextButton.icon(
        key: const ValueKey('p2p-lan-mode'),
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const LanRoomPage())),
        icon: const Icon(Icons.settings_ethernet),
        label: const Text('LAN mode'),
      ),
  ];

  List<Widget> _joinChildren() => [
    const MenuSection('Join a friend', icon: Icons.link),
    const SizedBox(height: 4),
    Semantics(
      identifier: 'p2p-invite-field',
      child: TextField(
        key: ValueKey('p2p-invite-field'),
        controller: inviteField,
        minLines: 1,
        maxLines: 2,
        decoration: InputDecoration(
          suffixIcon: IconButton(
            key: ValueKey('p2p-paste-invite'),
            onPressed: _pasteInvite,
            icon: const Icon(Icons.paste),
            tooltip: 'Paste invitation',
          ),
          labelText: 'Invitation link from friend',
          border: OutlineInputBorder(),
        ),
      ),
    ),
    const SizedBox(height: 10),
    Semantics(
      identifier: 'p2p-use-invite',
      child: OutlinedButton.icon(
        key: ValueKey('p2p-use-invite'),
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
        onPressed: _useInviteLink,
        icon: const Icon(Icons.login),
        label: const Text('Join from invitation'),
      ),
    ),
  ];

  /// Host and join as one setup screen, built like offline match setup:
  /// options scroll, and the primary action stays pinned at the bottom.
  Widget _hostOrJoin() => LayoutBuilder(
    builder: (context, bounds) {
      final showHeader = MediaQuery.sizeOf(context).width < 900;
      final joinTop = showHeader ? 12.0 : 40.0;
      final title = [
        if (!showHeader)
          Text(
            'Host or join',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
      ];
      final footer = Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: SizedBox(width: double.infinity, child: _hostButton()),
      );
      final content = bounds.maxWidth >= 600
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Column(
                    children: [
                      Expanded(
                        child: ListView(
                          key: const ValueKey('p2p-main-pane'),
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                          children: [
                            ...title,
                            ..._hostChildren(),
                            const SizedBox(height: 8),
                            ..._hostExtras(),
                          ],
                        ),
                      ),
                      footer,
                    ],
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(20, joinTop, 20, 8),
                    children: _joinChildren(),
                  ),
                ),
              ],
            )
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    key: const ValueKey('p2p-main-pane'),
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                    children: [
                      ...title,
                      ..._hostChildren(),
                      const SizedBox(height: 28),
                      ..._joinChildren(),
                      const SizedBox(height: 16),
                      ..._hostExtras(),
                    ],
                  ),
                ),
                footer,
              ],
            );
      return SafeArea(
        child: Column(
          children: [
            if (showHeader)
              CompactPageHeader(
                title: 'Host or join',
                onBack: _requestLeave,
                backId: 'p2p-back',
              ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: content,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  /// A guest arriving from a link only needs a name and a join button.
  Widget _invitationPage() => _pane(
    _hasSavedSeat ? 'Saved seat' : 'Invitation',
    [
      MenuSection(
        _hasSavedSeat ? 'Saved seat' : 'Your invitation',
        icon: Icons.link,
      ),
      const SizedBox(height: 4),
      _nameField(),
      const SizedBox(height: 8),
      if (incoming?['type'] == 'offer' || incoming?['type'] == 'room') ...[
        if (incoming?['type'] == 'offer')
          const Text('Invitation received. Join to generate a response link.'),
        const SizedBox(height: 8),
        Semantics(
          identifier: 'p2p-join',
          child: FilledButton.icon(
            key: ValueKey('p2p-join'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: room.preparing || room.joiningOneLink ? null : _join,
            icon: const Icon(Icons.link),
            label: Text(switch (true) {
              _ when room.joiningOneLink =>
                (_hasSavedSeat ? 'Reconnecting…' : 'Joining automatically…'),
              _ when room.preparing => 'Connecting…',
              _ when incoming?['type'] == 'room' =>
                (_hasSavedSeat ? 'Reconnect' : 'Join game'),
              _ => 'Join and create response',
            }),
          ),
        ),
        // Below the button, so changing status never moves it.
        if (room.joiningOneLink && room.joinStatus != null) ...[
          const SizedBox(height: 8),
          Text(room.joinStatus!),
        ],
        // A failed automatic or manual join must never be silent: the name
        // field stays editable so the player can retry with a fix.
        if (parseError case final String error) ...[
          const SizedBox(height: 8),
          Text(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
      ],
    ],
  );

  /// A response should never look like a new host lobby.
  Widget _answerPage() => _pane('Connection response', [
    const SizedBox(height: 8),
    if (forwardingResponse)
      const ListTile(
        leading: CircularProgressIndicator(),
        title: Text('Sending response to your original host tab…'),
        subtitle: Text('Return to the host tab, or copy the response link.'),
      )
    else if (responseDelivered == true)
      const ListTile(
        leading: Icon(Icons.check_circle_outline),
        title: Text('Response applied to your host lobby'),
        subtitle: Text('Return to the host tab.'),
      )
    else
      const ListTile(
        leading: Icon(Icons.info_outline),
        title: Text('Original host tab not found'),
        subtitle: Text('Paste the response link into the existing host lobby.'),
      ),
    const SizedBox(height: 8),
    OutlinedButton.icon(
      onPressed: forwardingResponse || receivedResponseLink == null
          ? null
          : () => _deliverResponse(receivedResponseLink!),
      icon: const Icon(Icons.send_outlined),
      label: const Text('Try sending to open host tab again'),
    ),
    const SizedBox(height: 8),
    _copy('response link', receivedResponseLink ?? ''),
  ]);

  /// The old offer/response workflow remains available when signalling is
  /// offline. Hide it during normal one-link hosting.
  Widget _manualPairing({StateSetter? updateDialog}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FilledButton.tonalIcon(
        onPressed: room.preparing || (room.started && !room.paused)
            ? null
            : () async {
                try {
                  await room.invite();
                } on Object catch (e) {
                  _updateView(() => parseError = '$e');
                }
              },
        icon: const Icon(Icons.person_add),
        label: Text(
          room.preparing
              ? 'Preparing invitation…'
              : 'Generate invite for next player',
        ),
      ),
      if (room.invitationLink case final String link) ...[
        const SizedBox(height: 8),
        _copy('invite link', link),
      ],
      TextButton.icon(
        onPressed: room.preparing || (room.started && !room.paused)
            ? null
            : room.clearUnusedInvites,
        icon: const Icon(Icons.refresh),
        label: const Text('Replace expired or unused invitations'),
      ),
      const SizedBox(height: 8),
      const Text('Paste your friend’s response to the most recent invitation.'),
      if (parseError case final String error)
        Text(
          error,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      const SizedBox(height: 8),
      TextField(
        controller: answerField,
        minLines: 1,
        maxLines: 2,
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
          labelText: 'Response link from friend',
        ),
      ),
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: applying
            ? null
            : () async {
                _updateView(() {
                  applying = true;
                  parseError = null;
                });
                updateDialog?.call(() {});
                try {
                  await room.acceptAnswer(answerField.text);
                  answerField.clear();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      GameNotice.snackBar(
                        context,
                        'Response accepted. Connecting…',
                      ),
                    );
                  }
                } on Object catch (e) {
                  parseError = '$e';
                } finally {
                  if (mounted) {
                    _updateView(() => applying = false);
                    updateDialog?.call(() {});
                  }
                }
              },
        child: Text(applying ? 'Connecting…' : 'Apply response link'),
      ),
    ],
  );
}
