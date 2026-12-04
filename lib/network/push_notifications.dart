import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Optional transport, never used by the WebRTC negotiation path.
class PushNotifications {
  PushNotifications({
    String endpoint = const String.fromEnvironment('STONE_PUSH_URL'),
  }) : _endpoint = Uri.tryParse(endpoint);

  final Uri? _endpoint;
  static const _project = String.fromEnvironment('STONE_FCM_PROJECT');
  static const _appId = String.fromEnvironment('STONE_FCM_ANDROID_APP_ID');
  static const _apiKey = String.fromEnvironment('STONE_FCM_API_KEY');
  static const _sender = String.fromEnvironment('STONE_FCM_SENDER_ID');
  static const _setting = 'multiplayer_push_enabled';
  StreamSubscription<String>? _refresh;
  StreamSubscription<RemoteMessage>? _opened;
  Future<void>? _init;
  bool _closed = false;
  DateTime? _pauseUntil;
  bool get available =>
      _endpoint?.scheme == 'https' &&
      _endpoint!.host.isNotEmpty &&
      _endpoint.host != 'stone-banner-signal.brandonp2412.workers.dev';
  bool get canReceive =>
      available &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      [_project, _appId, _apiKey, _sender].every((v) => v.isNotEmpty);
  bool enabled = false;
  void Function(String event, String roomKey)? onOpen;
  String? _secret;
  List<String> _friends = [];
  String? _lastRegistration;
  String? _fid;
  Future<void> _tail = Future.value();

  Future<bool> post(
    String path,
    String secret,
    Map<String, Object?> data,
  ) async {
    if (!available ||
        _closed ||
        (_pauseUntil?.isAfter(DateTime.now()) ?? false)) {
      return false;
    }
    try {
      final response = await http
          .post(
            _endpoint!.resolve('/$path'),
            headers: {
              'Authorization': 'Bearer $secret',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(data),
          )
          .timeout(const Duration(seconds: 3));
      if (response.statusCode == 429 || response.statusCode == 503) {
        _pauseUntil = DateTime.now().add(const Duration(minutes: 15));
      }
      if (response.statusCode != 200) return false;
      final result = jsonDecode(response.body);
      return result is Map &&
          (result['sent'] == true ||
              result['accepted'] == true ||
              result['registered'] == true ||
              result['registered'] == false);
    } on Object {
      return false;
    }
  }

  Future<void> restore(String secret, List<String> friends) async {
    _secret = secret;
    _friends = friends;
    if (!canReceive || _closed) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_setting) == true) {
      await setEnabled(true, requestPermission: false);
    }
  }

  Future<void> _initialize() async {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: _apiKey,
          appId: _appId,
          messagingSenderId: _sender,
          projectId: _project,
        ),
      );
    }
    _opened ??= FirebaseMessaging.onMessageOpenedApp.listen(_open);
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null) _open(initial);
  }

  void _open(RemoteMessage message) {
    final event = message.data['event'], room = message.data['roomKey'];
    if (event is String &&
        ['invite', 'joined', 'started'].contains(event) &&
        room is String &&
        RegExp(r'^[a-f0-9]{32}$').hasMatch(room)) {
      onOpen?.call(event, room);
    }
  }

  Future<bool> setEnabled(bool value, {bool requestPermission = true}) async {
    if (!canReceive || _closed || _secret == null) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!value) {
        enabled = false;
        await prefs.setBool(_setting, false);
        await _refresh?.cancel();
        _refresh = null;
        _lastRegistration = null;
        _fid = null;
        // Delete the FCM token as well, so server downtime cannot leave
        // an active notification subscription after opt-out.
        await post('unregister', _secret!, {});
        if (Firebase.apps.isNotEmpty) {
          await FirebaseMessaging.instance.setAutoInitEnabled(false);
          await FirebaseMessaging.instance.unregister();
        }
        return true;
      }
      await (_init ??= _initialize());
      final messaging = FirebaseMessaging.instance;
      final settings = requestPermission
          ? await messaging.requestPermission()
          : await messaging.getNotificationSettings();
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        return false;
      }
      enabled = true;
      _refresh ??= messaging.onRegistered.listen((fid) {
        _fid = fid;
        unawaited(_register(fid));
      });
      await messaging.setAutoInitEnabled(true);
      await messaging.register();
      await prefs.setBool(_setting, true);
      return true;
    } on Object {
      _init = null;
      return false;
    }
  }

  Future<void> updateFriends(List<String> friends) async {
    _friends = friends;
    if (!enabled || _closed) return;
    final fid = _fid;
    if (fid != null) await _register(fid);
  }

  Future<void> _register(String token) async {
    if (!enabled || _closed || _secret == null) return;
    final friends = [..._friends]..sort();
    final key = jsonEncode([token, friends]);
    if (_lastRegistration == key) return;
    if (await post('register', _secret!, {
      'token': token,
      'friends': friends,
    })) {
      _lastRegistration = key;
    }
  }

  // Serialise occasional lobby transitions, without awaiting them in gameplay.
  void lobby(String path, String secret, String roomKey, {String? host}) {
    if (!available || _closed) return;
    _tail = _tail.then((_) async {
      await post(path, secret, {'roomKey': roomKey, 'host': host});
    });
  }

  void dispose() {
    _closed = true;
    unawaited(_refresh?.cancel());
    unawaited(_opened?.cancel());
  }
}
