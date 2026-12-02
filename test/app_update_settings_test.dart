import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:stone_and_banner/ui/app_update_settings.dart';

void main() {
  const channel = MethodChannel('stone_and_banner/updates');
  const button = ValueKey<String>('settings-update-now');
  const launcher = MethodChannel('plugins.flutter.io/url_launcher');
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Stone & Banner',
      packageName: 'nz.stone_and_banner',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(launcher, null);
  });

  for (final compact in [false, true]) {
    testWidgets(
      'version and source open the correct external URLs ($compact)',
      (tester) async {
        final opened = <String>[];
        messenger.setMockMethodCallHandler(
          channel,
          (_) async => {'supported': false},
        );
        messenger.setMockMethodCallHandler(launcher, (call) async {
          expect(call.method, 'launch');
          expect(call.arguments['useWebView'], isFalse);
          opened.add(call.arguments['url'] as String);
          return true;
        });
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: AppUpdateSettings(compact: compact)),
          ),
        );
        await tester.pumpAndSettle();
        final version = find.byKey(const ValueKey('settings-app-version'));
        final source = find.byKey(const ValueKey('settings-source-code'));
        expect(
          tester.getTopLeft(source).dy,
          greaterThan(tester.getTopLeft(version).dy),
        );
        await tester.tap(version);
        await tester.pumpAndSettle();
        await tester.tap(source);
        await tester.pumpAndSettle();
        expect(opened, [
          'https://github.com/brandonp2412/stone-and-banner/releases',
          'https://github.com/brandonp2412/stone-and-banner',
        ]);
      },
    );

    testWidgets('manual update works with automatic updates off ($compact)', (
      tester,
    ) async {
      final update = Completer<String>();
      var checks = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'status') {
          return {'supported': true, 'enabled': false, 'permitted': true};
        }
        if (call.method == 'updateNow') {
          checks++;
          return update.future;
        }
        throw StateError('Unexpected call: ${call.method}');
      });
      if (Platform.environment['SAB_UPDATE_PREVIEW'] == '1') {
        await (FontLoader('NotoSans')
              ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf')))
            .load();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
        tester.view.physicalSize = const Size(393, 450);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
      }
      const capture = ValueKey<String>('update-preview');
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'NotoSans'),
          home: Scaffold(
            appBar: AppBar(title: const Text('Settings')),
            body: RepaintBoundary(
              key: capture,
              child: Material(
                color: Colors.white,
                child: AppUpdateSettings(compact: compact),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final finder = find.byKey(button);
      expect(finder, findsOneWidget);
      if (!compact && Platform.environment['SAB_UPDATE_PREVIEW'] == '1') {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(capture),
        );
        await tester.runAsync(() async {
          final screenshot = await boundary.toImage(pixelRatio: 1);
          final bytes = await screenshot.toByteData(
            format: ui.ImageByteFormat.png,
          );
          File('/tmp/sab-update-settings.png')
              .writeAsBytesSync(bytes!.buffer.asUint8List());
          screenshot.dispose();
        });
      }
      await tester.tap(finder);
      await tester.pump();
      expect(checks, 1);
      expect(tester.widget<TextButton>(finder).onPressed, isNull);
      update.complete('current');
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(finder).onPressed, isNotNull);
      expect(find.text('You’re running the latest version.'), findsOneWidget);
    });
  }

  testWidgets('unsupported installations have no update button', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {'supported': false},
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AppUpdateSettings(compact: false)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(button), findsNothing);
  });
}
