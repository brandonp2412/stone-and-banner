import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/ui/match_screen.dart' show loadTabletopArt;
import 'package:stone_and_banner/ui/resource_icon.dart' show loadResourceIcons;

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // Register the app fonts once per test file, before any test runs and
  // before a test binding exists. Loading fonts inside a test body sends an
  // asynchronous font-change message that can land after the widget tree is
  // gone ("animation still running") or, under fake async, never finish, so
  // the result depended on the order tests ran in.
  await loadTestFonts();
  // The board art and resource icons are loaded once and cached. If a widget
  // starts that load inside a test's fake-async zone and the test ends first,
  // the cached load never finishes, and any later test that awaits it hangs.
  // Load them for real before the first test of each widget test file.
  setUpAll(() async {
    if (!_hasServicesBinding()) return;
    await Future.wait([loadTabletopArt(), loadResourceIcons()]);
  });
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'gameplay_hints_enabled': false,
    }),
  );
  await testMain();
}

Future<void>? _fonts;

/// Loads NotoSans (regular and bold) and Material Icons once per test
/// process. Later calls return the first load, so it is safe anywhere.
Future<void> loadTestFonts() => _fonts ??= _loadFonts();

Future<void> _loadFonts() async {
  final assets =
      Platform.environment['UNIT_TEST_ASSETS'] ?? 'build/unit_test_assets';
  Future<void> load(String family, String path) async {
    final bytes = await File('$assets/$path').readAsBytes();
    // With no binding yet, this sends no font-change message.
    await ui.loadFontFromList(bytes, fontFamily: family);
  }

  await Future.wait([
    load('NotoSans', 'assets/fonts/NotoSans-Regular.ttf'),
    load('NotoSans', 'assets/fonts/NotoSans-Bold.ttf'),
    load('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
  ]);
}

bool _hasServicesBinding() {
  try {
    ServicesBinding.instance;
    return true;
  } on Object {
    return false;
  }
}
