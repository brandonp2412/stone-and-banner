import 'dart:convert';
import 'dart:js_interop';

@JS('stoneP2p.initialLink')
external JSString? _initialLink();
@JS('stoneP2p.dismissInitialLink')
external void _dismissInitialLink();

@JS('stoneP2p.guestSession')
external JSString _guestSession(JSString? key);
@JS('stoneP2p.rememberGuestSession')
external void _rememberGuestSession(
  JSString key,
  JSString name,
  JSString token,
);
@JS('stoneP2p.clearGuestSession')
external void _clearGuestSession(JSString? key);
@JS('stoneP2p.recoverableGuest')
external JSString _recoverableGuest();
@JS('stoneP2p.setRoomBackHandler')
external void _setRoomBackHandler(JSFunction? callback);
@JS('stoneP2p.isHistoryNavigation')
external JSBoolean _isHistoryNavigation();
@JS('stoneP2p.trackActiveMatch')
external void _trackActiveMatch(JSBoolean active);

@JS('stoneP2p.create')
external void _create(JSString id, JSBoolean isHost, JSFunction callback);
@JS('stoneP2p.offer')
external JSPromise<JSString> _offer(JSString id);
@JS('stoneP2p.answer')
external JSPromise<JSString> _answer(JSString id, JSString remote);
@JS('stoneP2p.accept')
external JSPromise<JSAny?> _accept(JSString id, JSString remote);
@JS('stoneP2p.diagnostics')
external JSPromise<JSString> _diagnostics(JSString id);
@JS('stoneP2p.send')
external void _send(JSString id, JSString message);
@JS('stoneP2p.close')
external void _close(JSString id);
@JS('stoneP2p.onAnswer')
external void _onAnswer(JSFunction callback);
@JS('stoneP2p.offAnswer')
external void _offAnswer(JSFunction callback);
@JS('stoneP2p.forwardAnswer')
external JSPromise<JSBoolean> _forwardAnswer(JSString message);
@JS('stoneP2p.acknowledgeAnswer')
external void _acknowledgeAnswer(JSString id, JSBoolean accepted);
@JS('stoneP2p.setHosting')
external void _setHosting(JSBoolean hosting);

class P2pTransport {
  static String? initialLink() {
    // Flutter's standalone web test harness doesn't load our index.html.
    try {
      return _initialLink()?.toDart;
    } on Object {
      return null;
    }
  }

  static void dismissInitialLink() {
    try {
      _dismissInitialLink();
    } on Object {
      /* Standalone web test harness without index.html. */
    }
  }

  static Map<String, String>? guestSession([String? key]) {
    try {
      final raw = jsonDecode(_guestSession(key?.toJS).toDart);
      return raw == null ? null : Map<String, String>.from(raw as Map);
    } on Object {
      return null;
    }
  }

  static void rememberGuestSession(String key, String name, String token) {
    try {
      _rememberGuestSession(key.toJS, name.toJS, token.toJS);
    } on Object {
      /* Storage unavailable. */
    }
  }

  static Map<String, String>? recoverableGuest() {
    try {
      final raw = jsonDecode(_recoverableGuest().toDart);
      return raw == null ? null : Map<String, String>.from(raw as Map);
    } on Object {
      return null;
    }
  }

  static void setRoomBackHandler(void Function()? handler) {
    try {
      _setRoomBackHandler(handler?.toJS);
    } on Object {
      /* Standalone tests have no browser bridge. */
    }
  }

  static bool get isHistoryNavigation {
    try {
      return _isHistoryNavigation().toDart;
    } on Object {
      return false;
    }
  }

  static void trackActiveMatch(bool active) {
    try {
      _trackActiveMatch(active.toJS);
    } on Object {
      /* Standalone Flutter tests do not load p2p.js. */
    }
  }

  static void clearGuestSession([String? key]) {
    try {
      _clearGuestSession(key?.toJS);
    } on Object {
      /* Storage unavailable. */
    }
  }

  P2pTransport(this.onEvent);
  final void Function(String peer, String event, String data) onEvent;
  final Map<String, JSFunction> _listeners = {};
  JSFunction? _answerListener;

  void _register(String id, bool isHost) {
    final listener = ((JSString event, JSString payload) {
      onEvent(id, event.toDart, payload.toDart);
    }).toJS;
    _listeners[id] = listener;
    _create(id.toJS, isHost.toJS, listener);
  }

  Future<String> offer(String id) async {
    _register(id, true);
    return (await _offer(id.toJS).toDart).toDart;
  }

  Future<String> answer(String id, String offer) async {
    _register(id, false);
    return (await _answer(id.toJS, offer.toJS).toDart).toDart;
  }

  Future<void> accept(String id, String answer) async {
    await _accept(id.toJS, answer.toJS).toDart;
  }

  Future<String> diagnostics(String id) async =>
      (await _diagnostics(id.toJS).toDart).toDart;

  void send(String id, String message) => _send(id.toJS, message.toJS);
  void close(String id) {
    _close(id.toJS);
    _listeners.remove(id);
  }

  void listenAnswers(void Function(String link, String id) callback) {
    if (_answerListener != null) _offAnswer(_answerListener!);
    _answerListener = ((JSString raw, JSString id) => callback(
      raw.toDart,
      id.toDart,
    )).toJS;
    _onAnswer(_answerListener!);
  }

  void dispose() {
    if (_answerListener != null) _offAnswer(_answerListener!);
    for (final id in _listeners.keys.toList()) {
      close(id);
    }
  }

  static Future<bool> forwardAnswer(String message) async =>
      (await _forwardAnswer(message.toJS).toDart).toDart;
  static void acknowledgeAnswer(String id, bool accepted) =>
      _acknowledgeAnswer(id.toJS, accepted.toJS);
  static void setHosting(bool hosting) => _setHosting(hosting.toJS);
}
