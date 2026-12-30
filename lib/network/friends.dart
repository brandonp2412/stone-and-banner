import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'p2p_signalling.dart';
import 'web_app.dart';

/// Friends work everywhere, browser tabs included. On the web the app asks
/// the browser to keep its storage persistent so the friend identity is not
/// evicted; invitation notifications still need Web Push support.
bool get friendsAvailable => true;

/// The saved multiplayer name, shared by lobbies and friend invitations.
const playerNameKey = 'multiplayer_player_name';
const playerNameMaxLength = 24;

bool validFriendId(Object? value) =>
    value is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(value);

enum FriendPresence { unknown, online, offline }

class FriendContact {
  const FriendContact(this.id, this.name);
  final String id, name;
}

enum InviteOutcome { delivered, queued }

/// Whose profile a handoff link carries, shown before taking it.
class ProfilePreview {
  const ProfilePreview(this.id, this.name, this.friends);
  final String id;
  final String? name;
  final int friends;
}

bool validProfileToken(String? value) =>
    value != null && RegExp(r'^[a-f0-9]{32}$').hasMatch(value);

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

  final bool networkEnabled;
  final String endpoint;
  final Duration heartbeatInterval, connectionTimeout, reconnectDelay;
  // Keep these persisted keys across releases. The secret determines the
  // public ID stored by other players, so rotating it breaks their invitations.
  static const _identityKey = 'friends_identity_v2';
  static const _contactsKey = 'friends_contacts_v2';
  static const _recentKey = 'friends_recent_v1';
  static const _recentLimit = 50;
  static const _outboxKey = 'friends_outbox_v1';
  final List<FriendContact> _recent = [];
  static const _legacyKey = 'multiplayer_friends_v1';
  final Map<String, FriendContact> _contacts = {};
  final Set<String> _legacy = {};
  final List<FriendInvite> _inbox = [];
  final Set<String> _answered = {};
  final Set<String> _answeredRooms = {};
  // Invites chosen before the lobby could accept players. They are sent as
  // soon as a hosted lobby is online, and survive restarts briefly.
  final Map<String, FriendContact> _outbox = {};
  DateTime? _outboxSince;
  bool _flushing = false;
  Timer? _flushRetry;
  String? _flushKey, _flushName;
  String? _displayName;
  bool _visible = true;
  bool notificationsEnabled = false;
  void Function(String message)? onNotice;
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
    final uri = _http('$id/presence');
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
  bool _roomActive = false;

  /// A lobby or match is open. Invitations that arrive meanwhile only get a
  /// brief notice, so the newest is offered again once the room closes.
  bool get roomActive => _roomActive;
  set roomActive(bool value) {
    if (_roomActive == value) return;
    _roomActive = value;
    if (value || _closed) return;
    Timer.run(() {
      if (_closed || _roomActive) return;
      // The player left the room to accept this invitation.
      final accepted = _joinAfterLeaving;
      _joinAfterLeaving = null;
      if (accepted != null && !accepted.expired) {
        join(accepted);
        return;
      }
      final waiting = inbox;
      if (waiting.isNotEmpty) onInvite?.call(waiting.last);
    });
  }

  /// Set by the open room page: asks to leave the room, and completes with
  /// whether the player left.
  Future<bool> Function()? leaveRoom;
  FriendInvite? _joinAfterLeaving;

  /// Joins [invite], first leaving the open room if there is one.
  Future<void> joinLeavingRoom(FriendInvite invite) async {
    if (invite.expired) return;
    if (!roomActive) return join(invite);
    final leave = leaveRoom;
    if (leave == null) return;
    _joinAfterLeaving = invite;
    if (!await leave()) _joinAfterLeaving = null;
  }

  void Function(FriendInvite)? onInvite;
  void Function(FriendInvite)? onJoin;
  List<FriendContact> get contacts =>
      _contacts.values.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  List<FriendContact> get recentPlayers => List.unmodifiable(_recent);
  List<String> get legacy => _legacy.toList()..sort();
  List<FriendInvite> get inbox => _inbox.where((i) => !i.expired).toList();
  List<FriendContact> get queuedInvites => _outbox.values.toList();
  bool isQueued(String id) => _outbox.containsKey(id);

  /// The persistent name friends see, or null before one is chosen.
  String? get displayName => _displayName;

  Future<void> setDisplayName(String value) async {
    final name = value.trim();
    if (name.isEmpty || name.length > playerNameMaxLength) {
      throw ArgumentError('Use 1 to $playerNameMaxLength characters.');
    }
    _displayName = name;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(playerNameKey, name);
    _profileChanged();
    if (!_closed) notifyListeners();
  }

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
    final savedName = prefs.getString(playerNameKey)?.trim();
    if (savedName != null &&
        savedName.isNotEmpty &&
        savedName.length <= playerNameMaxLength) {
      _displayName = savedName;
    }
    try {
      final outbox = jsonDecode(prefs.getString(_outboxKey) ?? 'null');
      final since = outbox is Map ? outbox['since'] : null;
      if (since is int &&
          DateTime.now().difference(
                DateTime.fromMillisecondsSinceEpoch(since),
              ) <
              const Duration(minutes: 30)) {
        _outboxSince = DateTime.fromMillisecondsSinceEpoch(since);
        for (final id in outbox['ids'] as List) {
          if (_contacts[id] case final contact?) _outbox[contact.id] = contact;
        }
      }
    } on Object {
      // A damaged outbox only loses unsent invitations.
    }
    notifyListeners();
    // Friends exist, so this identity is worth keeping: ask the browser not to
    // evict it. Browsers that prompt (Firefox) only do so once friends exist.
    if (kIsWeb && _contacts.isNotEmpty) unawaited(WebApp.persistStorage());
    if (kIsWeb) {
      WebApp.setFriendsEndpoint(_http('').toString());
      WebApp.profileChanged();
    }
    if (networkEnabled) {
      unawaited(_connect());
      if (kIsWeb) unawaited(_syncPushSubscription());
      if (kIsWeb && WebApp.inAppBrowser) _startCarryingProfile();
    }
  }

  // In an in-app browser, the address always holds a fresh handoff link, so
  // "Open in browser" or "Copy link" moves the profile to the real browser.
  Timer? _carryTimer, _carryDebounce;
  bool _carrying = false;

  void _startCarryingProfile() {
    _carrying = true;
    unawaited(_carryProfile());
    _carryTimer = Timer.periodic(
      const Duration(minutes: 10),
      (_) => unawaited(_carryProfile()),
    );
  }

  Future<void> _carryProfile() async {
    if (_closed || !_carrying) return;
    try {
      WebApp.setProfileParam(await _createHandoff());
    } on Object {
      // Retried on the next change or timer tick.
    }
  }

  void _profileChanged() {
    if (!kIsWeb) return;
    WebApp.profileChanged();
    if (!_carrying) return;
    _carryDebounce?.cancel();
    _carryDebounce = Timer(
      const Duration(seconds: 2),
      () => unawaited(_carryProfile()),
    );
  }

  Map<String, Object?> _profileJson() {
    String clip(String value) =>
        value.length > 32 ? value.substring(0, 32) : value;
    return {
      if (_displayName != null) 'name': clip(_displayName!),
      'contacts': [
        for (final c in _contacts.values.take(200))
          {'id': c.id, 'name': clip(c.name)},
      ],
      'recent': [
        for (final c in _recent.take(50)) {'id': c.id, 'name': clip(c.name)},
      ],
    };
  }

  Future<String> _createHandoff() async {
    await initialize();
    if (_closed || _secret == null || !networkEnabled) {
      throw StateError('Profile links need an internet connection.');
    }
    final response = await http
        .post(
          _http('$id/handoff'),
          headers: {
            'Authorization': 'Bearer $_secret',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'profile': _profileJson()}),
        )
        .timeout(const Duration(seconds: 8));
    final token = response.statusCode == 200
        ? jsonDecode(response.body)['token']
        : null;
    if (!validProfileToken(token as String?)) {
      throw StateError('Could not make a profile link. Try again.');
    }
    return token!;
  }

  /// A single-use link that moves this profile (identity, name, friends) to
  /// another browser or device. It expires after 30 minutes.
  Future<String> createProfileLink() async =>
      profileLink(await _createHandoff());

  static String profileLink(String token) {
    final site = kIsWeb && Uri.base.scheme.startsWith('http')
        ? '${Uri.base.origin}${Uri.base.path}'
        : 'https://sb.dickhq.nz/';
    return '$site?profile=$token';
  }

  /// Whose profile [token] carries, or null if it expired or was used.
  Future<ProfilePreview?> peekProfile(String token) async {
    if (!validProfileToken(token)) return null;
    final response = await http
        .get(_http('handoff/$token'))
        .timeout(const Duration(seconds: 8));
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw StateError('Profile service unavailable.');
    }
    final data = jsonDecode(response.body);
    if (!validFriendId(data['id'])) return null;
    return ProfilePreview(
      data['id'] as String,
      data['name'] is String ? data['name'] as String : null,
      data['friends'] is int ? data['friends'] as int : 0,
    );
  }

  /// Become the player [token] belongs to. Friends already added here are
  /// kept, so nobody is lost when two browsers had separate profiles.
  Future<void> adoptProfile(String token) async {
    await initialize();
    if (!validProfileToken(token)) throw StateError('Invalid profile link.');
    final response = await http
        .post(_http('handoff/$token'))
        .timeout(const Duration(seconds: 8));
    if (response.statusCode == 404) {
      throw StateError('That link expired or was already used.');
    }
    if (response.statusCode != 200) {
      throw StateError('Profile service unavailable.');
    }
    final data = jsonDecode(response.body);
    final secret = data['secret'];
    if (!validFriendId(secret) ||
        sha256.convert(utf8.encode(secret as String)).toString() !=
            data['id']) {
      throw StateError('That profile link is damaged.');
    }
    if (_closed) return;
    final newId = data['id'] as String;
    final profile = data['profile'] is Map ? data['profile'] as Map : const {};
    List<FriendContact> people(Object? raw) => [
      if (raw is List)
        for (final item in raw)
          if (item is Map &&
              validFriendId(item['id']) &&
              item['id'] != newId &&
              item['name'] is String)
            FriendContact(item['id'] as String, item['name'] as String),
    ];
    final oldId = id;
    _secret = secret;
    id = newId;
    for (final contact in people(profile['contacts'])) {
      _contacts[contact.id] = contact;
    }
    _contacts.remove(newId);
    final incoming = people(profile['recent']);
    _recent
      ..removeWhere((p) => p.id == newId || incoming.any((i) => i.id == p.id))
      ..insertAll(0, incoming);
    if (_recent.length > _recentLimit) {
      _recent.removeRange(_recentLimit, _recent.length);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_identityKey, secret);
    final name = profile['name'];
    if (name is String &&
        name.trim().isNotEmpty &&
        name.trim().length <= playerNameMaxLength) {
      _displayName = name.trim();
      await prefs.setString(playerNameKey, _displayName!);
    }
    await prefs.setStringList(_recentKey, [
      for (final player in _recent)
        jsonEncode({'id': player.id, 'name': player.name}),
    ]);
    await _save();
    _inbox.clear();
    _outbox.clear();
    await _saveOutbox();
    if (oldId != newId) {
      // Reconnect as the adopted identity; push subscriptions follow it.
      _disconnect();
      if (networkEnabled && _foreground) unawaited(_connect());
      if (kIsWeb && networkEnabled) unawaited(_syncPushSubscription());
    }
    _profileChanged();
    if (!_closed) notifyListeners();
  }

  Future<void> _saveOutbox() async {
    final prefs = await SharedPreferences.getInstance();
    if (_outbox.isEmpty) {
      await prefs.remove(_outboxKey);
      return;
    }
    await prefs.setString(
      _outboxKey,
      jsonEncode({
        'since': (_outboxSince ??= DateTime.now()).millisecondsSinceEpoch,
        'ids': _outbox.keys.toList(),
      }),
    );
  }

  /// Remember an invitation to send once a hosted lobby is online.
  Future<void> queueInvite(FriendContact contact) async {
    await initialize();
    if (_closed || !_contacts.containsKey(contact.id)) return;
    if (_outbox.isEmpty) _outboxSince = DateTime.now();
    _outbox[contact.id] = contact;
    notifyListeners();
    await _saveOutbox();
    if (_flushKey case final key?) {
      unawaited(flushInvites(key, _flushName ?? 'Player'));
    }
  }

  Future<void> cancelQueuedInvite(String id) async {
    if (_outbox.remove(id) == null) return;
    if (!_closed) notifyListeners();
    await _saveOutbox();
  }

  /// Send queued invitations for a hosted lobby that is now online. Failed
  /// sends stay queued and are retried while the lobby stays online.
  Future<void> flushInvites(String roomKey, String hostName) async {
    _flushKey = roomKey;
    _flushName = hostName;
    if (_flushing || _outbox.isEmpty || _closed) return;
    _flushing = true;
    _flushRetry?.cancel();
    var failed = false;
    try {
      for (final contact in _outbox.values.toList()) {
        if (_closed || _flushKey != roomKey) return;
        try {
          final outcome = await sendInvite(contact, hostName, roomKey);
          _outbox.remove(contact.id);
          onNotice?.call(switch (outcome) {
            InviteOutcome.delivered => 'Invitation sent to ${contact.name}',
            InviteOutcome.queued =>
              '${contact.name} will get your invitation when they open the app',
          });
        } on Object {
          failed = true;
        }
      }
      if (!_closed) notifyListeners();
      await _saveOutbox();
    } finally {
      _flushing = false;
    }
    if (failed && !_closed && _flushKey == roomKey) {
      _flushRetry = Timer(
        reconnectDelay * 2,
        () => unawaited(flushInvites(roomKey, hostName)),
      );
    }
  }

  /// The hosted lobby closed or started; stop sending to its room key.
  void stopFlushing() {
    _flushKey = null;
    _flushRetry?.cancel();
  }

  Uri _http(String path) => Uri.parse(
    '$endpoint$path'
        .replaceFirst('wss:', 'https:')
        .replaceFirst('ws:', 'http:'),
  );

  bool get notificationsSupported => kIsWeb && WebApp.pushSupported;
  String get notificationPermission => WebApp.pushPermission;

  Future<void> _registerPush(String subscription, {bool remove = false}) async {
    final response = await http
        .post(
          _http('$id/push'),
          headers: {
            'Authorization': 'Bearer $_secret',
            'Content-Type': 'application/json',
          },
          body: remove
              ? jsonEncode({'remove': true, 'endpoint': subscription})
              : jsonEncode({'subscription': jsonDecode(subscription)}),
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      throw StateError('Notification service unavailable.');
    }
  }

  Future<void> _syncPushSubscription() async {
    try {
      final current = await WebApp.currentSubscription();
      if (current == null || _closed) return;
      await _registerPush(current);
      notificationsEnabled = true;
      if (!_closed) notifyListeners();
    } on Object {
      // Retried on the next start.
    }
  }

  String? _vapidKey;

  /// Prefetch the push key so the permission prompt can open straight from
  /// a tap (iOS needs the request inside the gesture).
  Future<void> prepareNotifications() async {
    if (!notificationsSupported || _vapidKey != null) return;
    try {
      final response = await http
          .get(_http('vapid'))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        _vapidKey = jsonDecode(response.body)['key'] as String?;
        if (!_closed) notifyListeners();
      }
    } on Object {
      // The toggle explains that notifications are unavailable.
    }
  }

  bool get notificationsReady => _vapidKey != null && !enablingNotifications;

  /// Registering with the browser's push service can take half a minute.
  bool enablingNotifications = false;

  /// Turn invitation notifications on. Call directly from a tap.
  Future<void> enableNotifications() async {
    final key = _vapidKey;
    if (key == null) throw StateError('Notifications are not available yet.');
    enablingNotifications = true;
    notifyListeners();
    final String? subscription;
    try {
      subscription = await WebApp.subscribe(key);
    } finally {
      enablingNotifications = false;
      if (!_closed) notifyListeners();
    }
    if (subscription == null) {
      throw StateError(
        notificationPermission == 'denied'
            ? 'Notifications are blocked. Allow them in Settings for Stone & Banner.'
            : 'Notifications were not turned on.',
      );
    }
    await initialize();
    await _registerPush(subscription);
    notificationsEnabled = true;
    if (!_closed) notifyListeners();
  }

  Future<void> disableNotifications() async {
    final endpoint = await WebApp.unsubscribe();
    notificationsEnabled = false;
    if (!_closed) notifyListeners();
    if (endpoint != null) {
      try {
        await _registerPush(endpoint, remove: true);
      } on Object {
        // The push service drops the old subscription anyway.
      }
    }
  }

  /// This lobby is already being joined (e.g. from a notification), so
  /// drop and ignore in-app invitations for it.
  void answerRoom(String roomKey) {
    if (_answeredRooms.length > 50) _answeredRooms.clear();
    _answeredRooms.add(roomKey);
    final before = _inbox.length;
    _inbox.removeWhere((i) => i.roomKey == roomKey);
    if (_inbox.length != before && !_closed) notifyListeners();
  }

  /// Show an invitation from the friends socket, unless it is invalid,
  /// expired, already answered or already waiting.
  @visibleForTesting
  void receiveInvite(Object? message) {
    if (message is! Map ||
        !validFriendId(message['from']) ||
        message['name'] is! String ||
        message['roomKey'] is! String ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(message['roomKey'] as String) ||
        message['expires'] is! int) {
      return;
    }
    final invite = FriendInvite(
      message['from'] as String,
      _contacts[message['from']]?.name ?? message['name'] as String,
      message['roomKey'] as String,
      DateTime.fromMillisecondsSinceEpoch(message['expires'] as int),
    );
    if (invite.expired ||
        _answered.contains('${invite.from}:${invite.roomKey}') ||
        _answeredRooms.contains(invite.roomKey) ||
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

  /// The player left this lobby: a new invitation back into it should show,
  /// not be dropped as one already answered.
  void forgetRoom(String roomKey) {
    _answeredRooms.remove(roomKey);
    _answered.removeWhere((key) => key.endsWith(':$roomKey'));
  }

  /// Open the lobby from a tapped invitation notification.
  void openNotificationInvite(String roomKey) {
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(roomKey)) return;
    if (roomActive) return;
    final matches = _inbox.where((i) => i.roomKey == roomKey).toList();
    final invite = matches.isEmpty
        ? FriendInvite(
            '',
            'Friend',
            roomKey,
            DateTime.now().add(const Duration(minutes: 30)),
          )
        : matches.first;
    answerRoom(roomKey);
    join(invite);
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_contactsKey, [
      for (final contact in _contacts.values)
        jsonEncode({'id': contact.id, 'name': contact.name}),
    ]);
    await prefs.setStringList(_legacyKey, _legacy.toList());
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
    await _saveRecent();
    _profileChanged();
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
    _profileChanged();
    if (kIsWeb) unawaited(WebApp.persistStorage());
    if (!_closed) {
      notifyListeners();
      unawaited(_refreshPresence());
    }
  }

  Future<void> _saveRecent() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_recentKey, [
      for (final player in _recent)
        jsonEncode({'id': player.id, 'name': player.name}),
    ]);
  }

  Future<void> remove(String id) async {
    _contacts.remove(id);
    _presence.remove(id);
    _presenceGeneration++;
    // A removed friend must not linger in "Recently played with"; playing
    // together again re-adds them through recordRecentPlayers.
    if (_recent.any((player) => player.id == id)) {
      _recent.removeWhere((player) => player.id == id);
      await _saveRecent();
    }
    await _save();
    _profileChanged();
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

  void _sendVisibility() {
    if (!online) return;
    _socket?.sink.add(jsonEncode({'op': 'visibility', 'visible': _visible}));
  }

  /// [value] keeps the connection; [visible] says whether anyone is looking,
  /// so hidden apps get queued invitations and notifications instead.
  void setForeground(bool value, {bool? visible}) {
    final changed = visible != null && visible != _visible;
    if (visible != null) _visible = visible;
    if (changed) _sendVisibility();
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
              if (!_visible) _sendVisibility();
              notifyListeners();
              unawaited(_refreshPresence());
            } else if (message['op'] == 'pong') {
              _lastReply = DateTime.now();
            } else if (message['op'] == 'invite') {
              receiveInvite(message);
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

  /// Send an invitation now. Offline friends get it queued on the server
  /// for their next launch, with a notification where they enabled them.
  Future<InviteOutcome> sendInvite(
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
    final response = await http
        .post(
          _http('${contact.id}/invite'),
          headers: {
            'Authorization': 'Bearer $_secret',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'name': name, 'roomKey': roomKey}),
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode == 202) return InviteOutcome.queued;
    if (response.statusCode == 200 || response.statusCode == 409) {
      return response.statusCode == 200 &&
              jsonDecode(response.body)['delivered'] == true
          ? InviteOutcome.delivered
          : InviteOutcome.queued;
    }
    if (response.statusCode == 429) {
      throw StateError('Too many invitations. Try again shortly.');
    }
    throw StateError('Invitation service unavailable.');
  }

  Future<bool> invite(
    FriendContact contact,
    String name,
    String roomKey,
  ) async =>
      await sendInvite(contact, name, roomKey) == InviteOutcome.delivered;

  void dismiss(FriendInvite invite) {
    _inbox.remove(invite);
    _inbox.removeWhere((i) => i.roomKey == invite.roomKey);
    if (_answered.length > 50) _answered.clear();
    _answered.add('${invite.from}:${invite.roomKey}');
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
    _carryTimer?.cancel();
    _carryDebounce?.cancel();
    _presenceTimer?.cancel();
    _flushRetry?.cancel();
    _disconnect();
    super.dispose();
  }
}
