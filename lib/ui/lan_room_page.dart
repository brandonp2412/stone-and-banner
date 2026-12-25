import 'menu_section.dart';

import 'dart:async';
import 'dart:convert';

import 'compact_layout.dart';
import 'bot_difficulty_picker.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../network/lan_client.dart';
import '../network/lan_host.dart';
import '../network/room_host.dart';
import '../engine/world_seed.dart';
import 'match_screen.dart';
import 'lobby_join_feedback.dart';

class LanRoomPage extends StatefulWidget {
  const LanRoomPage({super.key});

  @override
  State<LanRoomPage> createState() => _LanRoomPageState();
}

class _LanRoomPageState extends State<LanRoomPage> {
  late final LanRoomClient client;
  final _joinFeedback = LobbyJoinFeedback();
  final address = TextEditingController();
  final name = TextEditingController(text: 'Player');
  final roomCode = TextEditingController();
  String? savedRoom, savedToken;
  String? _savedHost;
  static const _hostCheckpointKey = 'lanHostedMatch';
  bool _edited = false;
  bool _restoring = false;
  Future<void> _settingsTail = Future<void>.value();
  bool host = !kIsWeb;
  int seats = 3;
  LanHostServer? _localHost;
  bool _starting = false, _searching = false;
  String? _inviteIp;
  List<String> _localAddresses = [];
  List<LanFoundRoom> _nearby = [];

  @override
  void initState() {
    super.initState();
    client = LanRoomClient(
      onSession: (url, room, token) async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('lanUrl', url);
        await prefs.setString('lanRoom', room);
        await prefs.setString('lanToken', token);
        if (mounted) {
          setState(() {
            savedRoom = room;
            savedToken = token;
          });
        }
      },
    )..addListener(_refresh);
    for (final field in [address, name, roomCode]) {
      field.addListener(_saveSettings);
    }
    _restore();
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      if (!_edited) {
        _restoring = true;
        address.text = prefs.getString('lanJoinAddress') ?? address.text;
        name.text = prefs.getString('lanPlayerName') ?? name.text;
        roomCode.text = prefs.getString('lanJoinCode') ?? roomCode.text;
        host = kIsWeb ? false : (prefs.getBool('lanHost') ?? host);
        final count = prefs.getInt('lanSeats');
        if (count != null && count >= 3 && count <= 6) seats = count;
        _restoring = false;
      }
      _savedHost = prefs.getString(_hostCheckpointKey);
      savedRoom = prefs.getString('lanRoom');
      savedToken = prefs.getString('lanToken');
    });
    if (!host) unawaited(_discover());
  }

  void _saveSettings() {
    if (_restoring) return;
    _edited = true;
    final url = address.text;
    final playerName = name.text;
    final code = roomCode.text;
    final hosting = host;
    final count = seats;
    _settingsTail = _settingsTail.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('lanJoinAddress', url);
        await prefs.setString('lanPlayerName', playerName);
        await prefs.setString('lanJoinCode', code);
        await prefs.setBool('lanHost', hosting);
        await prefs.setInt('lanSeats', count);
      } on Object {
        if (mounted) {
          setState(() => client.error = 'Could not save LAN settings.');
        }
      }
    });
  }

  Future<void> _forget() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('lanRoom');
    await prefs.remove('lanToken');
    if (mounted) {
      setState(() {
        savedRoom = null;
        savedToken = null;
      });
    }
  }

  void _refresh() {
    if (!mounted) return;
    final joined = _joinFeedback.update(
      players: client.players,
      connected: client.connectedPlayers,
      ownSeat: client.seat,
      botSeats: client.botSeats,
      inLobby: client.room != null && !client.started,
    );
    if (joined.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !client.started) _joinFeedback.announce(joined);
      });
    }
    setState(() {});
  }

  Future<void> _discover() async {
    if (_searching) return;
    setState(() => _searching = true);
    try {
      final rooms = await LanHostServer.discover();
      if (mounted) setState(() => _nearby = rooms);
    } on Object {
      // Broadcast discovery is optional: direct invitations still work.
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  /// Invite format: 192.168.1.10:12345/ABCD1234. No WebSocket syntax.
  (String, String) _joinDetails() {
    var raw = address.text.trim();
    final secure = raw.startsWith('wss://') || raw.startsWith('https://');
    if (raw.startsWith('ws://')) raw = raw.substring(5);
    if (raw.startsWith('wss://')) raw = raw.substring(6);
    if (raw.startsWith('http://')) raw = raw.substring(7);
    if (raw.startsWith('https://')) raw = raw.substring(8);
    final parts = raw.split('/');
    final hostAddress = parts.first.trim();
    if (hostAddress.isEmpty) {
      throw const FormatException(
        'Enter a host address or select a nearby room.',
      );
    }
    final uri = Uri.tryParse('ws://$hostAddress');
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      throw const FormatException('Invalid LAN host address.');
    }
    final port = switch (true) {
      _ when uri.hasPort => uri.port,
      _ => (secure ? 443 : 8765),
    };
    if (port < 1 || port > 65535) {
      throw const FormatException('Invalid LAN port.');
    }
    final inviteCode = parts.length >= 2 && parts[1] != 'room'
        ? parts[1].trim()
        : '';
    final code = (inviteCode.isNotEmpty ? inviteCode : roomCode.text)
        .trim()
        .toUpperCase();
    if (code.isEmpty) throw const FormatException('Enter the room code.');
    return ('${secure ? 'wss' : 'ws'}://${uri.host}:$port/room', code);
  }

  Future<void> _saveHostedMatch(
    SharedPreferences prefs,
    String checkpoint,
  ) async {
    try {
      if (!await prefs.setString(_hostCheckpointKey, checkpoint)) {
        throw StateError('Could not save the hosted match.');
      }
    } on Object {
      if (mounted) {
        setState(() => client.error = 'Could not save the hosted match.');
      }
    }
  }

  Future<void> _createOrJoin({bool recover = false}) async {
    if (_starting) return;
    setState(() {
      _starting = true;
      client.error = null;
    });
    try {
      if (host) {
        final prefs = await SharedPreferences.getInstance();
        final saved = recover
            ? Map<String, dynamic>.from(jsonDecode(_savedHost!) as Map)
            : null;
        final restored = saved == null
            ? null
            : HostedRoom.fromPrivateJson(saved);
        final server = await LanHostServer.start(
          port: (saved?['port'] as int?) ?? 0,
          restoredRoom: restored,
          onCheckpoint: (room) {
            final checkpoint = jsonEncode({
              ...room.toPrivateJson(),
              'port': _localHost!.port,
            });
            unawaited(_saveHostedMatch(prefs, checkpoint));
          },
        );
        if (!mounted) {
          await server.close();
          return;
        }
        _localHost = server;
        final ips = await LanHostServer.localAddresses();
        if (!mounted) return;
        setState(() {
          _localAddresses = ips;
          _inviteIp = ips.isEmpty ? null : ips.first;
        });
        final url = 'ws://127.0.0.1:${server.port}/room';
        if (restored != null) {
          client.resume(url, restored.id, restored.seats[0].token);
        } else {
          client.host(url, name.text, seats, randomWorldSeed());
        }
      } else {
        final (url, code) = _joinDetails();
        client.join(url, name.text, code);
      }
    } on Object catch (error) {
      await _localHost?.close();
      _localHost = null;
      if (mounted) {
        setState(
          () => client.error = error is FormatException
              ? error.message
              : 'Could not host this game: $error',
        );
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  String? get _invite {
    final ip = _inviteIp;
    if (ip == null || client.room == null || _localHost == null) return null;
    return '$ip:${_localHost!.port}/${client.room}';
  }

  @override
  void dispose() {
    _joinFeedback.dispose();
    client.removeListener(_refresh);
    client.dispose();
    _localHost?.close();
    address.dispose();
    name.dispose();
    roomCode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = client.game;
    final seat = client.seat;
    final activeSeat = state?.actingSeat;
    final canAct =
        client.connected &&
        !client.paused &&
        !client.pending &&
        state != null &&
        (seat == activeSeat || (seat != null && state.canDiscard(seat)));
    final canReplyToTrade =
        client.connected &&
        !client.paused &&
        !client.pending &&
        state != null &&
        seat != null &&
        state.offers.any(
          (offer) => offer.proposer == state.active && offer.canRespond(seat),
        );
    final wait = client.pending
        ? 'Waiting for the host to confirm your move…'
        : null;
    return Scaffold(
      appBar: state == null && MediaQuery.sizeOf(context).width >= 900
          ? AppBar(title: const Text('LAN multiplayer'))
          : null,
      body: Column(
        children: [
          if (state != null && client.paused)
            ListTile(
              tileColor: Theme.of(context).colorScheme.secondaryContainer,
              title: Text(
                multiplayerPauseMessage(
                  connected: client.connected,
                  players: client.players,
                  connectedPlayers: client.connectedPlayers,
                ),
              ),
              trailing: switch (true) {
                _ when !client.connected => TextButton(
                  onPressed: client.connecting ? null : client.reconnect,
                  child: const Text('Reconnect'),
                ),
                _ => null,
              },
            ),
          if (state != null && client.error != null) _errorBanner(),
          if (state == null && MediaQuery.sizeOf(context).width < 900)
            SafeArea(
              bottom: false,
              child: CompactPageHeader(
                title: client.room == null || seat == null
                    ? 'Play together on Wi-Fi'
                    : 'Room ${client.room}',
                backId: 'lan-back',
                onBack: () => Navigator.of(context).pop(),
              ),
            ),
          if (client.room == null || seat == null)
            Expanded(child: _setup())
          else if (state == null)
            Expanded(child: _joinFeedback.overlay(_lobby()))
          else
            Expanded(
              child: Stack(
                children: [
                  MatchView(
                    key: ValueKey(client.generation),
                    state: state,
                    onPlayAgain: seat == 0 && client.connected && !client.paused
                        ? client.playAgain
                        : null,
                    online: true,
                    onlineView: client.view,
                    viewingSeat: seat,
                    computerSeats: client.botSeats.toSet(),
                    onlineTurnSeconds: client.turnSecondsRemaining,
                    multiplayerPaused: client.paused,
                    observing: !canAct,
                    tradeReplyAllowed: canReplyToTrade,
                    waitingMessage: canAct ? null : wait,
                    onUndo: client.hostCanUndo ? client.undo : null,
                    onEvent: client.dispatch,
                    onLeaveRoom: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
          // Before the match, show errors under the page so they cannot push
          // the lobby down.
          if (state == null && client.error != null)
            SafeArea(top: false, child: _errorBanner()),
        ],
      ),
    );
  }

  Widget _errorBanner() => MaterialBanner(
    content: Text(client.error!),
    actions: [
      TextButton(
        onPressed: () => setState(() => client.error = null),
        child: const Text('Dismiss'),
      ),
    ],
  );

  Widget _setup() => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 550),
      child: ListView(
        padding: EdgeInsets.all(isCompactLandscape(context) ? 8 : 20),
        children: [
          if (MediaQuery.sizeOf(context).width >= 900)
            Text(
              'Play together on Wi-Fi',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          const SizedBox(height: 8),
          if (!isCompactLandscape(context))
            const Text(
              'Android and Linux only. For iOS or web, use Multiplayer.',
            ),
          if (kIsWeb) ...[
            const SizedBox(height: 8),
            const Text(
              'Host from Android or Linux. For browser games, use Multiplayer.',
            ),
          ],
          const MenuSection('Connection', icon: Icons.wifi),
          if (!kIsWeb)
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.wifi_tethering),
                  label: Text('Host game'),
                ),
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.wifi_find),
                  label: Text('Join game'),
                ),
              ],
              selected: {host},
              onSelectionChanged: (value) {
                setState(() => host = value.first);
                _saveSettings();
                if (!host) _discover();
              },
            ),
          const SizedBox(height: 14),
          TextField(
            controller: name,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Your player name',
            ),
          ),
          const SizedBox(height: 14),
          if (host) ...[
            const MenuSection('Total players', icon: Icons.groups_outlined),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final count in [3, 4, 5, 6])
                  ChoiceChip(
                    label: Text('$count players'),
                    selected: seats == count,
                    onSelected: (_) {
                      setState(() => seats = count);
                      _saveSettings();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),
            const Text('Keep the host app open.'),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Nearby LAN games',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  onPressed: _searching ? null : _discover,
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Find LAN games',
                ),
              ],
            ),
            // Reserve the progress bar and first result, so the fields below
            // stay put while the search runs.
            SizedBox(
              height: 4,
              child: _searching ? const LinearProgressIndicator() : null,
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 80),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final room in _nearby)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.wifi),
                        title: Text('Room ${room.code}'),
                        subtitle: Text(
                          '${room.players} of ${room.capacity} players · ${room.address}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          address.text = room.invite;
                          _createOrJoin();
                        },
                      ),
                    ),
                  if (_nearby.isEmpty && !_searching)
                    const Text(
                      'No games found automatically? Paste the invite from your host.',
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: address,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Host invite or IP address',
                hintText: '192.168.1.10:12345/ABCD1234',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: roomCode,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Room code (if not included in invite)',
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: client.connecting || _starting ? null : _createOrJoin,
            icon: Icon(host ? Icons.wifi_tethering : Icons.login),
            label: Text(switch (true) {
              _ when _starting || client.connecting => 'Connecting…',
              _ => host ? 'Host LAN game' : 'Join LAN game',
            }),
          ),
          if (host && _savedHost != null)
            OutlinedButton(
              onPressed: _starting || client.connecting
                  ? null
                  : () => _createOrJoin(recover: true),
              child: const Text('Resume hosted match'),
            ),
          if (!host && savedRoom != null && savedToken != null) ...[
            const SizedBox(height: 18),
            AdaptiveActionRow(
              children: [
                OutlinedButton.icon(
                  key: ValueKey('lan-reconnect-$savedRoom'),
                  onPressed: client.connecting
                      ? null
                      : () async {
                          try {
                            final prefs = await SharedPreferences.getInstance();
                            if (!mounted) return;
                            final url =
                                prefs.getString('lanUrl') ?? _joinDetails().$1;
                            client.resume(url, savedRoom!, savedToken!);
                          } on Object catch (e) {
                            setState(() => client.error = '$e');
                          }
                        },
                  icon: const Icon(Icons.restore),
                  label: Text('Reconnect to $savedRoom'),
                ),
                TextButton(
                  onPressed: _forget,
                  child: const Text('Forget saved room credentials'),
                ),
              ],
            ),
          ],
        ],
      ),
    ),
  );

  Widget _lobby() => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 550),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (MediaQuery.sizeOf(context).width >= 900)
            Text(
              'Room ${client.room}',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          const SizedBox(height: 6),
          Text(
            'Seat ${client.seat! + 1} of ${client.capacity} · '
            '${client.connected ? "Connected" : "Reconnecting…"}',
          ),
          const SizedBox(height: 12),
          if (_invite != null) ...[
            SelectableText(
              'Join using: $_invite',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (_localAddresses.length > 1)
              DropdownButton<String>(
                value: _inviteIp,
                isExpanded: true,
                items: [
                  for (final ip in _localAddresses)
                    DropdownMenuItem(
                      value: ip,
                      child: Text('Network address: $ip'),
                    ),
                ],
                onChanged: (ip) => setState(() => _inviteIp = ip),
              ),
          ],
          OutlinedButton.icon(
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: _invite ?? client.room!)),
            icon: const Icon(Icons.copy),
            label: Text(
              _invite == null ? 'Copy room code' : 'Copy join invite',
            ),
          ),
          if (_localHost != null && _invite == null)
            const Text(
              'Could not identify this device’s LAN IP. Find its Wi-Fi IP in system settings.',
            ),
          const SizedBox(height: 16),
          if (client.seat == 0 && !client.started) ...[
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed:
                      client.connected &&
                          client.botCount <
                              client.capacity - client.players.length
                      ? () => client.setBots(
                          client.capacity - client.players.length,
                        )
                      : null,
                  icon: const Icon(Icons.smart_toy_outlined),
                  label: const Text('Fill with bots'),
                ),
                TextButton(
                  onPressed: client.connected && client.botCount > 0
                      ? () => client.setBots(0)
                      : null,
                  child: const Text('Remove all bots'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          BotDifficultyPicker(
            difficulty: client.botDifficulty,
            onChanged: client.seat == 0 && client.connected && !client.started
                ? client.setBotDifficulty
                : null,
          ),
          for (var i = 0; i < client.capacity; i++)
            ListTile(
              key: ValueKey('lobby-player-$i'),
              leading: Icon(
                switch (true) {
                  _
                      when client.botSeats.contains(i) ||
                          (i >= client.players.length &&
                              i < client.players.length + client.botCount) =>
                    Icons.smart_toy_outlined,
                  _ =>
                    i < client.connectedPlayers.length &&
                            client.connectedPlayers[i]
                        ? Icons.check_circle_rounded
                        : Icons.person_outline,
                },
                color: switch (true) {
                  _
                      when !client.botSeats.contains(i) &&
                          i < client.connectedPlayers.length &&
                          client.connectedPlayers[i] =>
                    (Theme.of(context).brightness == Brightness.dark
                        ? Colors.greenAccent.shade400
                        : Colors.green.shade700),
                  _ => null,
                },
              ),
              title: Text(
                switch (true) {
                  _ when i < client.players.length => client.players[i],
                  _ =>
                    i < client.players.length + client.botCount
                        ? 'Computer ${i + 1}'
                        : 'Waiting for player…',
                },
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              // Every seat has a subtitle, so rows keep their height as
              // players join.
              subtitle: switch (true) {
                _
                    when client.botSeats.contains(i) ||
                        (i >= client.players.length &&
                            i < client.players.length + client.botCount) =>
                  const Text('Computer player'),
                _ when i >= client.players.length => const Text('Open seat'),
                _ => Text(switch (true) {
                  _ when i == client.seat => 'You',
                  _ =>
                    i < client.connectedPlayers.length &&
                            client.connectedPlayers[i]
                        ? 'Connected'
                        : 'Disconnected',
                }),
              },
              trailing: switch (true) {
                _ when i == client.seat => const Chip(label: Text('You')),
                _ => switch (true) {
                  _
                      when client.seat == 0 &&
                          !client.started &&
                          client.connected &&
                          i >= client.players.length =>
                    IconButton(
                      tooltip: i < client.players.length + client.botCount
                          ? 'Remove bot opponent'
                          : 'Add bot opponent',
                      icon: Icon(
                        i < client.players.length + client.botCount
                            ? Icons.remove_circle_outline
                            : Icons.add_circle_outline,
                      ),
                      onPressed: () => client.setBots(
                        client.botCount +
                            (i < client.players.length + client.botCount
                                ? -1
                                : 1),
                      ),
                    ),
                  _ => null,
                },
              },
            ),
          const SizedBox(height: 12),
          if (client.seat == 0)
            FilledButton(
              onPressed:
                  client.connected &&
                      client.players.length + client.botCount == client.capacity
                  ? client.start
                  : null,
              child: const Text('Start match'),
            )
          else
            const Text('The creator starts once all players join.'),
          const SizedBox(height: 12),
          const Text('Keep the host app open.'),
        ],
      ),
    ),
  );
}
