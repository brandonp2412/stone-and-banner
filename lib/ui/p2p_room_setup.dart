part of 'p2p_room_page.dart';

extension _P2pRoomSetup on _P2pRoomPageState {
  Widget _pane(List<Widget> children) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: isCompactLandscape(context) ? 730 : 590,
      ),
      child: ListView(
        padding: EdgeInsets.all(isCompactLandscape(context) ? 8 : 20),
        children: [
          if (MediaQuery.sizeOf(context).width < 900)
            Align(
              alignment: Alignment.centerLeft,
              child: isCompactLandscape(context)
                  ? SizedBox(
                      height: 36,
                      child: IconButton(
                        key: const ValueKey('multiplayer-back'),
                        tooltip: 'Back',
                        onPressed: _requestLeave,
                        icon: const Icon(Icons.arrow_back),
                        padding: EdgeInsets.zero,
                      ),
                    )
                  : TextButton.icon(
                      onPressed: _requestLeave,
                      icon: const Icon(Icons.arrow_back, size: 18),
                      label: const Text('Back'),
                    ),
            ),
          ...children,
        ],
      ),
    ),
  );

  /// Host and join are independent flows, so lay them out side-by-side on
  /// a phone in landscape rather than pushing Host below the first screen.
  Widget _compactSetup() => SafeArea(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        children: [
          CompactPageHeader(title: 'Multiplayer', onBack: _requestLeave),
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
                      TextField(
                        controller: inviteField,
                        maxLines: 1,
                        decoration: InputDecoration(
                          isDense: true,
                          suffixIcon: IconButton(
                            onPressed: _pasteInvite,
                            icon: const Icon(Icons.paste),
                            tooltip: 'Paste invitation',
                          ),
                          labelText: 'Invitation link',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _useInviteLink,
                        icon: const Icon(Icons.link),
                        label: const Text('Join invitation'),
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
                      TextField(
                        controller: name,
                        maxLength: 32,
                        decoration: const InputDecoration(
                          isDense: true,
                          counterText: '',
                          labelText: 'Your player name',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final count in [3, 4, 5, 6])
                            ChoiceChip(
                              label: Text('$count players'),
                              selected: seats == count,
                              onSelected: (_) => _selectHostSeats(count),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: _host,
                        icon: const Icon(Icons.groups),
                        label: const Text('Host game'),
                      ),
                      if (_savedHost != null)
                        OutlinedButton(
                          onPressed: _resumeHostedMatch,
                          child: const Text('Resume hosted match'),
                        ),
                      if (!kIsWeb)
                        TextButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const LanRoomPage(),
                            ),
                          ),
                          icon: const Icon(Icons.settings_ethernet),
                          label: const Text('Advanced LAN mode'),
                        ),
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

  Widget _setup() => incoming?['type'] == 'answer'
      ? _answerPage()
      : isCompactLandscape(context) && incoming == null
      ? _compactSetup()
      : _pane([
          Text(
            'Direct P2P multiplayer',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            incoming?['type'] == 'room'
                ? _hasSavedSeat
                      ? 'Reconnect to your saved seat.'
                      : 'Enter your name and join.'
                : 'Host a game or paste an invitation.',
          ),
          const SizedBox(height: 8),
          if (incoming == null) ...[
            TextField(
              controller: inviteField,
              minLines: 1,
              maxLines: 2,
              decoration: InputDecoration(
                suffixIcon: IconButton(
                  onPressed: _pasteInvite,
                  icon: const Icon(Icons.paste),
                  tooltip: 'Paste invitation',
                ),
                labelText: 'Invitation link from friend',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _useInviteLink,
              icon: const Icon(Icons.link),
              label: const Text('Join from invitation'),
            ),
            const SizedBox(height: 16),
          ],
          TextField(
            controller: name,
            maxLength: 32,
            decoration: const InputDecoration(
              counterText: '',
              labelText: 'Your player name',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          if (incoming?['type'] == 'offer' || incoming?['type'] == 'room') ...[
            if (incoming?['type'] == 'offer')
              const Text(
                'Invitation received. Join to generate a response link.',
              ),
            if (room.joiningOneLink && room.joinStatus != null) ...[
              const SizedBox(height: 8),
              Text(room.joinStatus!),
            ],
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: room.preparing || room.joiningOneLink ? null : _join,
              icon: const Icon(Icons.link),
              label: Text(
                room.joiningOneLink
                    ? (_hasSavedSeat
                          ? 'Reconnecting…'
                          : 'Joining automatically…')
                    : room.preparing
                    ? 'Collecting candidates…'
                    : incoming?['type'] == 'room'
                    ? (_hasSavedSeat ? 'Reconnect' : 'Join game')
                    : 'Join and create response',
              ),
            ),
          ] else ...[
            Text('Players', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) => SegmentedButton<int>(
                segments: [
                  for (final count in [3, 4, 5, 6])
                    ButtonSegment(
                      value: count,
                      label: Text(
                        constraints.maxWidth >= 480
                            ? '$count players'
                            : '$count',
                        semanticsLabel: '$count players',
                      ),
                    ),
                ],
                selected: {seats},
                showSelectedIcon: false,
                onSelectionChanged: (selection) =>
                    _selectHostSeats(selection.single),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _host,
              icon: const Icon(Icons.groups),
              label: const Text('Host game'),
            ),
            if (_savedHost != null && incoming == null)
              OutlinedButton(
                onPressed: _resumeHostedMatch,
                child: const Text('Resume hosted match'),
              ),
            if (!kIsWeb) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const LanRoomPage()),
                ),
                icon: const Icon(Icons.settings_ethernet),
                label: const Text(
                  'Advanced: native-app LAN rooms (Android/Linux only)',
                ),
              ),
            ],
          ],
        ]);

  /// A response should never look like a new host lobby.
  Widget _answerPage() => _pane([
    Text(
      'Connection response',
      style: Theme.of(context).textTheme.headlineSmall,
    ),
    const SizedBox(height: 8),
    if (forwardingResponse)
      const ListTile(
        leading: CircularProgressIndicator(),
        title: Text('Sending response to your original host tab…'),
        subtitle: Text(
          'Switch to the original host tab now. Both tabs must '
          'be in the same browser; otherwise copy the link below and '
          'paste it into the host lobby.',
        ),
      )
    else if (responseDelivered == true)
      const ListTile(
        leading: Icon(Icons.check_circle_outline),
        title: Text('Response applied to your host lobby'),
        subtitle: Text(
          'Return to the original host tab to see your friend join. '
          'You do not need to host again.',
        ),
      )
    else
      const ListTile(
        leading: Icon(Icons.info_outline),
        title: Text('Original host tab not found'),
        subtitle: Text(
          'This response page cannot become your host room. '
          'Switch to your existing host tab and paste the link into '
          '“Response link from friend”. If the host tab was replaced, '
          'recreate the lobby and send a new invitation. '
          'Links must open in the same browser, not an in-app browser.',
        ),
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
  Widget _manualPairing() => Column(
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
              ? 'Gathering candidates…'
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
      const Text(
        'Your friend must send a response link back because WebRTC needs '
        'connection details from both devices. Keep this host session open. '
        'On web, open their response link in another tab in the SAME browser '
        '(it applies automatically), or paste the response below on any platform.',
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
                try {
                  await room.acceptAnswer(answerField.text);
                  answerField.clear();
                } on Object catch (e) {
                  parseError = '$e';
                } finally {
                  if (mounted) _updateView(() => applying = false);
                }
              },
        child: Text(applying ? 'Connecting…' : 'Apply response link'),
      ),
    ],
  );
}
