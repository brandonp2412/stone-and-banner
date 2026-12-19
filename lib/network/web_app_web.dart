import 'dart:js_interop';

@JS('stoneFriendsPush.installed')
external JSBoolean _installed();
@JS('stoneFriendsPush.persist')
external JSPromise<JSBoolean> _persist();
@JS('stoneFriendsPush.supported')
external JSBoolean _supported();
@JS('stoneFriendsPush.permission')
external JSString _permission();
@JS('stoneFriendsPush.subscribe')
external JSPromise<JSString> _subscribe(JSString key);
@JS('stoneFriendsPush.current')
external JSPromise<JSString> _current();
@JS('stoneFriendsPush.unsubscribe')
external JSPromise<JSString> _unsubscribe();
@JS('stoneFriendsPush.onInvite')
external void _onInvite(JSFunction? callback);

/// Web storage persistence and Web Push notifications for friends.
/// Every call tolerates a page without friends_push.js, such as tests.
abstract final class WebApp {
  static bool get installed {
    try {
      return _installed().toDart;
    } on Object {
      return false;
    }
  }

  /// Asks the browser to exempt this site's storage (and so the friend
  /// identity) from eviction. Installed apps usually already are.
  static Future<bool> persistStorage() async {
    try {
      return (await _persist().toDart).toDart;
    } on Object {
      return false;
    }
  }

  static bool get pushSupported {
    try {
      return _supported().toDart;
    } on Object {
      return false;
    }
  }

  static String get pushPermission {
    try {
      return _permission().toDart;
    } on Object {
      return 'unsupported';
    }
  }

  static String? _text(JSString value) =>
      value.toDart.isEmpty ? null : value.toDart;

  /// Asks for notification permission; must run directly from a tap.
  static Future<String?> subscribe(String applicationKey) async {
    try {
      return _text(await _subscribe(applicationKey.toJS).toDart);
    } on Object {
      return null;
    }
  }

  static Future<String?> currentSubscription() async {
    try {
      return _text(await _current().toDart);
    } on Object {
      return null;
    }
  }

  static Future<String?> unsubscribe() async {
    try {
      return _text(await _unsubscribe().toDart);
    } on Object {
      return null;
    }
  }

  static void onNotificationInvite(void Function(String roomKey)? callback) {
    try {
      _onInvite(
        callback == null ? null : ((JSString key) => callback(key.toDart)).toJS,
      );
    } on Object {
      // Standalone test harness without index.html.
    }
  }
}
