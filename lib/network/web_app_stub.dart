/// Native builds: there is no installed web app or Web Push.
abstract final class WebApp {
  static bool get installed => false;
  static bool get pushSupported => false;
  static Future<bool> persistStorage() async => true;
  static String get pushPermission => 'unsupported';
  static Future<String?> subscribe(String applicationKey) async => null;
  static Future<String?> currentSubscription() async => null;
  static Future<String?> unsubscribe() async => null;
  static void onNotificationInvite(void Function(String roomKey)? callback) {}
  static bool get inAppBrowser => false;
  static String? get profileParam => null;
  static void setProfileParam(String? token) {}
  static void setFriendsEndpoint(String value) {}
  static void profileChanged() {}
}
