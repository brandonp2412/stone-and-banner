import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'p2p_signalling.dart';
import 'push_notifications.dart';

bool validFriendId(Object? value) =>
    value is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(value);

enum FriendPresence { unknown, online, offline }

class FriendContact {
  const FriendContact(this.id, this.name);
  final String id, name;
}

class FriendInvite {
  const FriendInvite(this.from, this.name, this.roomKey, this.expires);
  final String from, name, roomKey;
  final DateTime expires;
  bool get expired => DateTime.now().isAfter(expires);
}

class FriendsController extends ChangeNotifier {
  FriendsController({
    this.networkEnabled = P2pSignalling.enabled,
    String? endpoint,
    this.heartbeatInterval = const Duration(seconds: 25),
    this.connectionTimeout = const Duration(seconds: 8),
    this.reconnectDelay = const Duration(seconds: 3),
  }) : endpoint =
           endpoint ??
           P2pSignalling.endpoint.replaceFirst('/signal/', '/friends/');

  final push = PushNotifications();
  final bool networkEnabled;
  final String endpoint;
  final Duration heartbeatInterval, connectionTimeout, reconnectDelay;
  // Keep these persisted keys across releases. The secret determines the
  // public ID stored by other players, so rotating it breaks their invitations.
  static const _identityKey = 'friends_identity_v2';
  static const _contactsKey = 'friends_contacts_v2';
  static const _recentKey = 'friends_recent_v1';
  static const _recentLimit = 50;
  final List<FriendContact> _recent = [];
  static const _legacyKey = 'multiplayer_friends_v1';
  final Map<String, FriendContact> _contacts = {};
  final Set<String> _legacy = {};
  final List<FriendInvite> _inbox = [];
  String? _secret, id;
  Future<void>? _initializing;
  WebSocketChannel? _socket;
  StreamSubscription<dynamic>? _subscription;
  Timer? _retry, _heartbeat, _presenceTimer, _authTimeout;
  DateTime? _lastReply;
  final Map<String, FriendPresence> _presence = {};
  int _presenceViews = 0, _presenceGeneration = 0;

  FriendPresence presenceOf(String id) =>
      _presence[id] ?? FriendPresence.unknown;

  void startPresence() {
    if (_closed || !networkEnabled || ++_presenceViews != 1) return;
    _presenceTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => unawaited(_refreshPresence()),
    );
    unawaited(_refreshPresence());
  }

  void stopPresence() {
    if (_presenceViews == 0 || --_presenceViews != 0) return;
    _presenceTimer?.cancel();
    _presenceGeneration++;
    _presence.clear();
  }

  Future<void> _refreshPresence() async {
    if (_closed ||
        !_foreground ||
        !online ||
        _presenceViews == 0 ||
        _secret == null ||
        _contacts.isEmpty) {
      return;
    }
    final generation = ++_presenceGeneration;
    final ids = _contacts.keys.toList();
    final result = <String, FriendPresence>{};
    final uri = Uri.parse(
      '$endpoint$id/presence'
          .replaceFirst('wss:', 'https:')
          .replaceFirst('ws:', 'http:'),
    );
    for (var offset = 0; offset < ids.length; offset += 25) {
      if (_closed || generation != _presenceGeneration) return;
      final batch = ids.skip(offset).take(25).toList();
      try {
        final response = await http
            .post(
              uri,
              headers: {
                'Authorization': 'Bearer $_secret',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({'ids': batch}),
            )
            .timeout(const Duration(seconds: 8));
        if (response.statusCode != 200) continue;
        final values = jsonDecode(response.body)['presence'];
        if (values is! Map) continue;
        for (final friend in batch) {
          final value = values[friend];
          if (value is bool) {
            result[friend] = value
                ? FriendPresence.online
                : FriendPresence.offline;
          }
        }
      } on Object {
        // A failed lookup is unknown, not evidence of being offline.
      }
    }
    if (_closed || generation != _presenceGeneration) return;
    _presence
      ..clear()
      ..addAll(result);
    notifyListeners();
  }

  bool _closed = false, _foreground = true, _connecting = false;
  bool online = false;
  bool roomActive = false;
  void Function(FriendInvite)? onInvite;
  void Function(FriendInvite)? onJoin;
  List<FriendContact> get contacts =>
      _contacts.values.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  List<FriendContact> get recentPlayers => List.unmodifiable(_recent);
  List<String> get legacy => _legacy.toList()..sort();
  List<FriendInvite> get inbox => _inbox.where((i) => !i.expired).toList();

  Future<void> initialize() => _initializing ??= _load();
  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    var secret = prefs.getString(_identityKey);
    if (!validFriendId(secret)) {
      final rng = Random.secure();
      secret = List.generate(
        32,
        (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      await prefs.setString(_identityKey, secret);
    }
    if (_closed) return;
    _secret = secret!;
    id = sha256.convert(utf8.encode(secret)).toString();
    for (final raw in prefs.getStringList(_contactsKey) ?? <String>[]) {
      try {
        final data = jsonDecode(raw);
        if (validFriendId(data['id']) && data['name'] is String) {
          _contacts[data['id'] as String] = FriendContact(
            data['id'] as String,
            data['name'] as String,
          );
        }
      } on Object {
        /* Ignore corrupt individual records. */
      }
    }
    for (final raw in prefs.getStringList(_recentKey) ?? <String>[]) {
      try {
        final data = jsonDecode(raw);
        if (validFriendId(data['id']) &&
            data['id'] != id &&
            data['name'] is String &&
            !_recent.any((player) => player.id == data['id'])) {
          _recent.add(
            FriendContact(data['id'] as String, data['name'] as String),
          );
          if (_recent.length == _recentLimit) break;
        }
      } on Object {
        // Ignore corrupt individual records.
      }
    }
    _legacy.addAll(prefs.getStringList(_legacyKey) ?? []);
    notifyListeners();
    if (networkEnabled) unawaited(_connect());
    if (networkEnabled) {
      unawaited(push.restore(secret, _contacts.keys.toList()));
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_contactsKey, [
      for (final contact in _contacts.values)
        jsonEncode({'id': contact.id, 'name': contact.name}),
    ]);
    await prefs.setStringList(_legacyKey, _legacy.toList());
    unawaited(push.updateFriends(_contacts.keys.toList()));
  }

  /// Record actual match participants, newest matches first.
  Future<void> recordRecentPlayers(Iterable<FriendContact> players) async {
    await initialize();
    if (_closed) return;
    final unique = <String, FriendContact>{
      for (final player in players)
        if (validFriendId(player.id) && player.id != id) player.id: player,
    };
    if (unique.isEmpty) return;
    _recent.removeWhere((player) => unique.containsKey(player.id));
    _recent.insertAll(0, unique.values);
    if (_recent.length > _recentLimit) {
      _recent.removeRange(_recentLimit, _recent.length);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_recentKey, [
      for (final player in _recent)
        jsonEncode({'id': player.id, 'name': player.name}),
    ]);
    if (!_closed) notifyListeners();
  }

  Future<void> add(FriendContact contact) async {
    await initialize();
    if (_closed || !validFriendId(contact.id) || contact.id == id) return;
    _contacts[contact.id] = contact;
    _legacy.removeWhere(
      (name) => name.toLowerCase() == contact.name.toLowerCase(),
    );
    await _save();
    if (!_closed) {
      notifyListeners();
      unawaited(_refreshPresence());
    }
  }

  Future<void> remove(String id) async {
    _contacts.remove(id);
    _presence.remove(id);
    _presenceGeneration++;
    await _save();
    if (!_closed) {
      notifyListeners();
      unawaited(_refreshPresence());
    }
  }

  Future<void> removeLegacy(String name) async {
    _legacy.remove(name);
    await _save();
    if (!_closed) notifyListeners();
  }

  void setForeground(bool value) {
    _foreground = value;
    if (value) {
      if (networkEnabled) {
        if (online) {
          _socket?.sink.add('{"op":"ping"}');
          unawaited(_refreshPresence());
        } else {
          unawaited(_connect());
        }
      }
    } else {
      _disconnect();
    }
  }

  void _disconnect() {
    _retry?.cancel();
    _heartbeat?.cancel();
    _authTimeout?.cancel();
    _lastReply = null;
    _presenceGeneration++;
    _presence.clear();
    final socket = _socket;
    _socket = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
    unawaited(socket?.sink.close());
    if (online && !_closed) {
      online = false;
      notifyListeners();
    }
  }

  void _lost(WebSocketChannel channel) {
    if (_socket != channel) return;
    _disconnect();
    if (!_closed && _foreground) {
      _retry = Timer(reconnectDelay, () => unawaited(_connect()));
    }
  }

  Future<void> _connect() async {
    if (_closed ||
        !_foreground ||
        !networkEnabled ||
        _secret == null ||
        _socket != null ||
        _connecting) {
      return;
    }
    _connecting = true;
    WebSocketChannel? channel;
    try {
      channel = WebSocketChannel.connect(Uri.parse('$endpoint$id'));
      _socket = channel;
      _subscription = channel.stream.listen(
        (event) {
          if (_closed || _socket != channel || event is! String) return;
          try {
            final message = jsonDecode(event);
            if (message['op'] == 'ready') {
              _authTimeout?.cancel();
              _lastReply = DateTime.now();
              online = true;
              notifyListeners();
              unawaited(_refreshPresence());
            } else if (message['op'] == 'pong') {
              _lastReply = DateTime.now();
            } else if (message['op'] == 'invite' &&
                validFriendId(message['from']) &&
                message['name'] is String &&
                message['roomKey'] is String &&
                RegExp(r'^[a-f0-9]{32}$')
                    .hasMatch(message['roomKey'] as String) &&
                message['expires'] is int) {
              final invite = FriendInvite(
                message['from'] as String,
                _contacts[message['from']]?.name ?? message['name'] as String,
                message['roomKey'] as String,
                DateTime.fromMillisecondsSinceEpoch(message['expires'] as int),
              );
              if (invite.expired ||
                  _inbox.any(
                    (i) => i.from == invite.from && i.roomKey == invite.roomKey,
                  )) {
                return;
              }
              _inbox.removeWhere((i) => i.expired);
              if (_inbox.length >= 10) _inbox.removeAt(0);
              _inbox.add(invite);
              notifyListeners();
              onInvite?.call(invite);
            }
          } on Object {
            /* Invalid message. */
          }
        },
        onError: (Object _) => _lost(channel!),
        onDone: () => _lost(channel!),
      );
      await channel.ready.timeout(connectionTimeout);
      if (_socket != channel || _closed) return;
      _authTimeout = Timer(connectionTimeout, () {
        if (_socket == channel && !online) _lost(channel!);
      });
      channel.sink.add(jsonEncode({'op': 'auth', 'secret': _secret}));
      _heartbeat = Timer.periodic(heartbeatInterval, (_) {
        if (_socket != channel) return;
        final reply = _lastReply;
        if (reply != null &&
            DateTime.now().difference(reply) >= heartbeatInterval * 2) {
          _lost(channel!);
          return;
        }
        channel!.sink.add('{"op":"ping"}');
      });
    } on Object {
      if (channel != null) {
        _lost(channel);
      } else if (!_closed && _foreground) {
        _retry = Timer(reconnectDelay, () => unawaited(_connect()));
      }
    } finally {
      _connecting = false;
      // A quick pause/resume can occur while the old socket is connecting.
      if (!_closed &&
          _foreground &&
          _socket == null &&
          !(_retry?.isActive ?? false)) {
        _retry = Timer(reconnectDelay, () => unawaited(_connect()));
      }
    }
  }

  Future<bool> invite(
    FriendContact contact,
    String name,
    String roomKey,
  ) async {
    await initialize();
    if (_closed || _secret == null || !networkEnabled) {
      throw StateError('Friend invitations are unavailable.');
    }
    if (!_contacts.containsKey(contact.id)) {
      throw StateError('Add this player as a friend first.');
    }
    final uri = Uri.parse(
      '$endpoint${contact.id}/invite'
          .replaceFirst('wss:', 'https:')
          .replaceFirst('ws:', 'http:'),
    );
    final response = await http
        .post(
          uri,
          headers: {
            'Authorization': 'Bearer $_secret',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'name': name, 'roomKey': roomKey}),
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode == 202) {
      // Queued for their next sign-in on any platform. Also nudge Android.
      unawaited(
        push.post('invite', _secret!, {
          'target': contact.id,
          'roomKey': roomKey,
        }),
      );
      return true;
    }
    if (response.statusCode == 409) {
      return push.post('invite', _secret!, {
        'target': contact.id,
        'roomKey': roomKey,
      });
    }
    if (response.statusCode == 429) {
      throw StateError('Too many invitations. Try again shortly.');
    }
    if (response.statusCode != 200) {
      throw StateError('Invitation service unavailable.');
    }
    return jsonDecode(response.body)['delivered'] == true;
  }

  void pushLobby(String path, String roomKey, {String? host}) {
    final secret = _secret;
    if (secret != null && networkEnabled) {
      push.lobby(path, secret, roomKey, host: host);
    }
  }

  void dismiss(FriendInvite invite) {
    _inbox.remove(invite);
    if (!_closed) notifyListeners();
  }

  void join(FriendInvite invite) {
    if (invite.expired || roomActive) return;
    dismiss(invite);
    onJoin?.call(invite);
  }

  @override
  void dispose() {
    _closed = true;
    push.dispose();
    _presenceTimer?.cancel();
    _disconnect();
    super.dispose();
  }
}
