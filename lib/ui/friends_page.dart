import 'menu_section.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'game_notice.dart';
import 'compact_layout.dart';
import 'player_name_dialog.dart';

import '../network/friends.dart';
import '../network/p2p_room.dart';

class FriendsPage extends StatefulWidget {
  const FriendsPage({
    super.key,
    required this.controller,
    this.suggested = const [],
    this.unavailable = const [],
    this.roomKey,
    this.hostName = 'Player',
    this.alreadyJoined = const {},
    this.room,
    this.onStartLobby,
  });
  final FriendsController controller;
  final List<FriendContact> suggested;
  final List<String> unavailable;
  final String? roomKey;
  final String hostName;
  final Set<String> alreadyJoined;
  final P2pRoom? room;

  /// From the home screen: host a new lobby and invite this friend to it.
  final void Function(FriendContact friend)? onStartLobby;

  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<FriendsPage> {
  final _sending = <String>{};
  final _sent = <String>{};
  FriendsController get friends => widget.controller;
  P2pRoom? get room => widget.room;
  String? get roomKey => switch (true) {
    _ when room == null => widget.roomKey,
    _ => room!.isHost && !room!.started ? room!.onlineRoomKey : null,
  };
  bool get hosting => room?.isHost ?? widget.roomKey != null;
  Set<String> get joined => room == null
      ? widget.alreadyJoined
      : {
          for (final e in room!.friendIds.entries)
            if (e.key < room!.connectedPlayers.length &&
                room!.connectedPlayers[e.key])
              e.value,
        };
  bool get hasRoomSpace =>
      room == null || room!.botCount < room!.availableBotSeats;
  List<FriendContact> get suggested => room == null
      ? widget.suggested
      : [
          for (var i = 0; i < room!.players.length; i++)
            if (i != room!.seat &&
                !room!.botSeats.contains(i) &&
                room!.friendIds.containsKey(i))
              FriendContact(room!.friendIds[i]!, room!.players[i]),
        ];
  List<String> get unavailable => room == null
      ? widget.unavailable
      : [
          for (var i = 0; i < room!.players.length; i++)
            if (i != room!.seat &&
                !room!.botSeats.contains(i) &&
                !room!.friendIds.containsKey(i))
              room!.players[i],
        ];

  @override
  void initState() {
    super.initState();
    friends.initialize();
    friends.startPresence();
    friends.prepareNotifications();
  }

  @override
  void didUpdateWidget(covariant FriendsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != friends) {
      oldWidget.controller.stopPresence();
      friends.initialize();
      friends.startPresence();
    }
  }

  @override
  void dispose() {
    friends.stopPresence();
    super.dispose();
  }

  FriendPresence _status(FriendContact friend) => joined.contains(friend.id)
      ? FriendPresence.online
      : friends.presenceOf(friend.id);

  Widget _presenceIcon(FriendContact friend) {
    final status = _status(friend);
    final color = status == FriendPresence.online
        ? Colors.green
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        const Icon(Icons.person_outline),
        Positioned(
          right: -3,
          bottom: -2,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: status == FriendPresence.unknown
                  ? Theme.of(context).colorScheme.surface
                  : color,
              border: Border.all(
                color: status == FriendPresence.unknown
                    ? color
                    : Theme.of(context).colorScheme.surface,
                width: 1.5,
              ),
            ),
            child: const SizedBox(width: 10, height: 10),
          ),
        ),
      ],
    );
  }

  void _notice(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(GameNotice.snackBar(context, message));
    }
  }

  Future<void> _invite(FriendContact friend) async {
    if (!hosting) {
      widget.onStartLobby?.call(friend);
      return;
    }
    if (friends.isQueued(friend.id)) {
      await friends.cancelQueuedInvite(friend.id);
      return;
    }
    final key = roomKey;
    if (key == null) {
      // The lobby is still connecting (or this device is offline): send it
      // automatically as soon as the lobby is online.
      await friends.queueInvite(friend);
      _notice('${friend.name} will be invited when your lobby is online');
      return;
    }
    if (!_sending.add(friend.id)) return;
    setState(() {});
    try {
      final outcome = await friends.sendInvite(friend, widget.hostName, key);
      if (!mounted) return;
      _sent.add(friend.id);
      _notice(switch (outcome) {
        InviteOutcome.delivered => 'Invitation sent to ${friend.name}',
        InviteOutcome.queued =>
          '${friend.name} is away. They will get it when they open the app',
      });
    } on Object catch (error) {
      if (error is StateError &&
          error.message.contains('unavailable') &&
          roomKey != null) {
        // Network trouble: keep it and retry while the lobby is open.
        await friends.queueInvite(friend);
        _notice('Could not reach ${friend.name} yet. Retrying…');
      } else {
        _notice(error is StateError ? error.message : '$error');
      }
    } finally {
      if (mounted) setState(() => _sending.remove(friend.id));
    }
  }

  String _inviteLabel(FriendContact friend) => switch (true) {
    _ when friends.isQueued(friend.id) => 'Queued',
    _ when _sending.contains(friend.id) => 'Sending…',
    _ when _sent.contains(friend.id) => 'Resend',
    _ => 'Invite',
  };

  IconData _inviteIcon(FriendContact friend) => switch (true) {
    _ when friends.isQueued(friend.id) => Icons.schedule_send,
    _ when _sent.contains(friend.id) => Icons.check,
    _ => Icons.send,
  };

  Future<void> _toggleNotifications(bool enable) async {
    try {
      if (enable) {
        await friends.enableNotifications();
        _notice('Invitation notifications are on');
      } else {
        await friends.disableNotifications();
      }
    } on Object catch (error) {
      _notice(error is StateError ? error.message : '$error');
    }
  }

  bool _linking = false;

  Future<void> _copyProfileLink() async {
    setState(() => _linking = true);
    try {
      final link = await friends.createProfileLink();
      await Clipboard.setData(ClipboardData(text: link));
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => CompactAlertDialog(
          title: const Text('Profile link copied'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Open it in the other browser or on the other device within 30 minutes. It works once.',
              ),
              const SizedBox(height: 12),
              Semantics(
                identifier: 'friends-profile-link',
                child: SelectableText(
                  link,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } on Object catch (error) {
      _notice(
        error is StateError ? error.message : 'Could not make a profile link.',
      );
    } finally {
      if (mounted) setState(() => _linking = false);
    }
  }

  Widget _profile() {
    final name = friends.displayName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          identifier: 'friends-player-name',
          child: ListTile(
            key: const ValueKey('friends-player-name'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.badge_outlined),
            title: Text(name ?? 'Choose your name'),
            subtitle: const Text('Friends see this name on your invitations'),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => showPlayerNameDialog(context, friends),
          ),
        ),
        if (!hosting && friends.networkEnabled)
          Semantics(
            identifier: 'friends-move-profile',
            child: ListTile(
              key: const ValueKey('friends-move-profile'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.devices_outlined),
              title: const Text('Use this profile elsewhere'),
              subtitle: const Text(
                'Copy a link that brings your name and friends to another browser or device',
              ),
              trailing: _linking
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.link),
              onTap: _linking ? null : _copyProfileLink,
            ),
          ),
        if (friends.notificationsSupported)
          Semantics(
            identifier: 'friends-notifications',
            child: SwitchListTile(
              key: const ValueKey('friends-notifications'),
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.notifications_outlined),
              title: const Text('Invitation notifications'),
              subtitle: Text(switch (true) {
                _ when friends.enablingNotifications => 'Turning on…',
                _ when friends.notificationPermission == 'denied' =>
                  'Blocked in your device settings',
                _ => 'Get invitations while the app is closed',
              }),
              value:
                  friends.notificationsEnabled || friends.enablingNotifications,
              onChanged:
                  friends.notificationsReady || friends.notificationsEnabled
                  ? _toggleNotifications
                  : null,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: ModalRoute.of(context)?.impliesAppBarDismissal == true
          ? Semantics(
              identifier: 'friends-back',
              child: const BackButton(key: ValueKey('friends-back')),
            )
          : null,
      title: Text(hosting ? 'Invite friends' : 'Friends'),
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListenableBuilder(
          listenable: Listenable.merge([friends, room]),
          builder: (context, _) {
            final contacts = friends.contacts;
            final knownIds = contacts.map((f) => f.id).toSet();
            final suggestions = suggested
                .where((f) => !knownIds.contains(f.id))
                .toList();
            final suggestedIds = suggestions.map((f) => f.id).toSet();
            final recent = friends.recentPlayers
                .where(
                  (f) =>
                      !knownIds.contains(f.id) && !suggestedIds.contains(f.id),
                )
                .toList();
            return ListView(
              key: const ValueKey('friends-list'),
              padding: const EdgeInsets.all(16),
              children: [
                if (!hosting || kIsWeb) _profile(),
                if (!hosting && widget.onStartLobby != null)
                  const Text(
                    'Invite starts a new lobby and sends your invitation. '
                    'Friends who are away get it when they open the app.',
                  ),
                if (hosting)
                  const Text('Invite a friend directly to this lobby.'),
                if (hosting && roomKey == null)
                  const Text(
                    'Your lobby is connecting. Invitations you choose now '
                    'are sent as soon as it is online.',
                  ),
                if (hosting && !hasRoomSpace)
                  const Text('Free a seat before inviting another player.'),
                const SizedBox(height: 12),
                if (friends.inbox.isNotEmpty) ...[
                  const MenuSection('Invitations', icon: Icons.mail_outline),
                  for (final invite in friends.inbox)
                    ListTile(
                      title: Text('${invite.name} invited you'),
                      trailing: Wrap(
                        children: [
                          TextButton(
                            onPressed: () => friends.dismiss(invite),
                            child: const Text('Decline'),
                          ),
                          FilledButton(
                            onPressed: friends.roomActive
                                ? null
                                : () => friends.join(invite),
                            child: const Text('Join'),
                          ),
                        ],
                      ),
                    ),
                ],
                if (suggestions.isNotEmpty)
                  const MenuSection(
                    'In this room',
                    icon: Icons.groups_outlined,
                  ),
                for (final contact in suggestions)
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text(contact.name),
                    subtitle: const Text('In this room'),
                    trailing: Semantics(
                      identifier: 'friend-add-${contact.id}',
                      child: TextButton.icon(
                        key: ValueKey('friend-add-${contact.id}'),
                        onPressed: () => friends.add(contact),
                        icon: const Icon(Icons.person_add_alt_1),
                        label: const Text('Add friend'),
                      ),
                    ),
                  ),
                for (final name in unavailable)
                  ListTile(
                    title: Text(name),
                    subtitle: const Text(
                      'They need to update Stone & Banner to add as a friend',
                    ),
                  ),
                const MenuSection('Your friends', icon: Icons.people_outline),
                if (contacts.isEmpty &&
                    suggestions.isEmpty &&
                    friends.legacy.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text('No friends yet.'),
                  ),
                for (final friend in contacts)
                  ListTile(
                    leading: _presenceIcon(friend),
                    title: Text(
                      friend.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Semantics(
                      identifier: joined.contains(friend.id)
                          ? 'friend-joined-${friend.id}'
                          : 'friend-presence-${friend.id}-${_status(friend).name}',
                      child: Text(
                        joined.contains(friend.id)
                            ? 'In this lobby'
                            : switch (_status(friend)) {
                                FriendPresence.online => 'Online',
                                FriendPresence.offline => 'Offline',
                                FriendPresence.unknown => 'Unknown',
                              },
                      ),
                    ),
                    trailing: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if ((hosting || widget.onStartLobby != null) &&
                            !joined.contains(friend.id))
                          Semantics(
                            identifier: 'friend-invite-${friend.id}',
                            child: FilledButton.tonalIcon(
                              key: ValueKey('friend-invite-${friend.id}'),
                              onPressed:
                                  _sending.contains(friend.id) ||
                                      (hosting &&
                                          !hasRoomSpace &&
                                          !friends.isQueued(friend.id))
                                  ? null
                                  : () => _invite(friend),
                              icon: Icon(_inviteIcon(friend), size: 18),
                              label: Semantics(
                                identifier: _sent.contains(friend.id)
                                    ? 'friend-invite-sent-${friend.id}'
                                    : 'friend-invite-label-${friend.id}',
                                child: Text(_inviteLabel(friend)),
                              ),
                            ),
                          ),
                        PopupMenuButton<String>(
                          key: ValueKey('friend-options-${friend.id}'),
                          tooltip: 'Friend options',
                          onSelected: (_) => friends.remove(friend.id),
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              key: ValueKey('friend-remove'),
                              value: 'remove',
                              child: Text('Remove friend'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                for (final name in friends.legacy)
                  ListTile(
                    title: Text(name),
                    subtitle: const Text(
                      'Re-add from a lobby to link this friend',
                    ),
                    trailing: IconButton(
                      tooltip: 'Remove $name',
                      icon: const Icon(Icons.person_remove_outlined),
                      onPressed: () => friends.removeLegacy(name),
                    ),
                  ),
                if (!hosting || recent.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  const MenuSection(
                    'Recently played with',
                    icon: Icons.history,
                  ),
                  if (recent.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('No recent players.'),
                    ),
                  for (final player in recent)
                    ListTile(
                      leading: const Icon(Icons.history),
                      title: Text(player.name),
                      trailing: Semantics(
                        identifier: 'friend-add-${player.id}',
                        child: TextButton.icon(
                          key: ValueKey('friend-add-${player.id}'),
                          onPressed: () => friends.add(player),
                          icon: const Icon(Icons.person_add_alt_1),
                          label: const Text('Add friend'),
                        ),
                      ),
                    ),
                ],
              ],
            );
          },
        ),
      ),
    ),
  );
}
