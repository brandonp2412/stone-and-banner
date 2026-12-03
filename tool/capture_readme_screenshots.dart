import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart' as http;
import 'package:shelf/shelf_io.dart' as shelf;
import 'package:shelf_static/shelf_static.dart';

import 'browser_harness.dart';
import 'screenshot_support.dart';

const profiles = {
  'phoneScreenshots': Profile(432, 768, 2.5, 'Phone portrait'),
  'sevenInchScreenshots': Profile(960, 540, 2, '7-inch tablet'),
  'tenInchScreenshots': Profile(1280, 720, 2, '10-inch tablet'),
  'phoneLandscape': Profile(768, 432, 2.5, 'Phone landscape'),
  'desktop': Profile(1440, 900, 1, 'Desktop', statusBar: false),
};
const themes = ['dark', 'light'];
const storeNames = [
  '01-board.png',
  '02-trade.png',
  '03-realm.png',
  '04-setup.png',
  '05-build.png',
  '06-cards.png',
  '07-multiplayer.png',
  '08-results.png',
];

Future<void> captureProfile(
  ChromeHarness chrome,
  String url,
  Directory root,
  String category,
  String theme,
  Map<String, String> replays,
  String? binary,
) async {
  final profile = profiles[category]!;
  final page = await chrome.page(
    width: profile.width,
    height: profile.appHeight,
    scale: profile.scale,
    binary: binary,
    theme: theme,
    initScript:
        "localStorage.setItem('flutter.gameplay_hints_enabled','false');localStorage.setItem('flutter.themeMode',JSON.stringify('$theme'));",
  );
  final directory = Directory(p.join(root.path, theme, category))
    ..createSync(recursive: true);
  Future<void> home() async {
    await page.go(url);
    await page.enableSemantics();
    await page.waitId('home-new-match');
  }

  Future<void> click(String id) async {
    await page.clickId(id);
    await page.move(0, 0);
  }

  Future<void> snap(String name) async {
    await page.move(0, profile.appHeight - 1);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final visible = await page.js(
      "return document.body.innerText+'\\n'+Array.from(document.querySelectorAll('[aria-label]')).map(n=>n.getAttribute('aria-label')).join('\\n')",
    );
    final forbidden = RegExp(
      r'\b(?:catan|settlements?|knights?|barbarians?|robber|aqueduct|metropolis)\b|longest road|victory points?|progress cards?',
      caseSensitive: false,
    ).firstMatch(visible.toString());
    if (forbidden != null) {
      throw StateError('Old terminology in $name: ${forbidden.group(0)}');
    }
    final bytes = finishScreenshot(
      await page.driver.captureScreenshotAsList(),
      profile,
    );
    await File(p.join(directory.path, name)).writeAsBytes(bytes);
    stdout.writeln('$category/$theme: $name');
  }

  Future<void> openHome(String id, String name) async {
    await home();
    await click(id);
    await snap(name);
  }

  Future<void> load(String scene) async {
    final session = jsonEncode({
      'version': 2,
      'replay': replays[scene],
      'computerSeats': [],
    });
    await page.js(
      "localStorage.setItem('flutter.stone_banner_local_session_v2',JSON.stringify(arguments[0]))",
      [session],
    );
    await home();
    await click('home-continue');
    try {
      await page.waitId('match-ready', timeout: 3500);
      await click('match-ready');
    } catch (_) {
      if (scene != 'finished') rethrow;
    }
    await Future<void>.delayed(const Duration(milliseconds: 650));
    for (var i = 0; i < 5; i++) {
      if (await page.countId('hint-action') == 0) break;
      await click('hint-action');
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  Future<void> actions() async {
    if (profile.width < 900) await click('mobile-open-actions');
  }

  Future<void> tab(String id) async {
    await click(id);
    await Future<void>.delayed(const Duration(milliseconds: 350));
  }

  try {
    await home();
    await snap('09-home.png');
    await click('home-new-match');
    await page.waitId('setup-hot-seat');
    await snap('04-setup.png');
    await click('setup-hot-seat');
    await click('setup-seats-6');
    await snap('10-hot-seat-six-players.png');
    await click('setup-bots');
    await snap('11-bot-setup.png');
    for (final (id, name) in [
      ('home-rules', '12-rules.png'),
      ('home-settings', '13-settings.png'),
      ('home-friends', '14-friends.png'),
      ('home-history', '15-match-history.png'),
      ('home-import', '16-import-replay.png'),
      ('home-multiplayer', '07-multiplayer.png'),
    ]) {
      await openHome(id, name);
    }
    await home();
    await load('setup');
    await snap('17-placement.png');
    await load('roll');
    await snap('18-roll.png');
    await load('board');
    await snap('01-board.png');
    await actions();
    await snap('05-build.png');
    await tab('match-tab-realm');
    await page.waitId('realm-developments', timeout: 10000);
    await snap('03-realm.png');
    await tab('match-tab-trade');
    await page.waitId('create-player-offer', timeout: 10000);
    await snap('19-trade-market.png');
    await click('create-player-offer');
    await page.waitId('trade-submit', timeout: 10000);
    await snap('02-trade.png');
    await click('trade-kind-bank');
    await snap('20-bank-trade.png');
    await load('cards');
    await actions();
    await tab('match-tab-cards');
    await page.waitId('strategy-hand', timeout: 10000);
    await snap('06-cards.png');
    await load('finished');
    await page.waitId('match-finale-play-again', timeout: 10000);
    await snap('08-results.png');
    await page.assertNoErrors();
    if (directory.listSync().whereType<File>().length != 20) {
      throw StateError('Incomplete gallery $category/$theme');
    }
  } catch (_) {
    await page.save('/tmp/stone-capture-$category-$theme-error.png');
    stderr.writeln(await page.body());
    rethrow;
  } finally {
    await page.close();
  }
}

void copyTree(Directory source, Directory dest) {
  dest.createSync(recursive: true);
  for (final entity in source.listSync()) {
    if (entity is File) {
      entity.copySync(p.join(dest.path, p.basename(entity.path)));
    }
    if (entity is Directory) {
      copyTree(entity, Directory(p.join(dest.path, p.basename(entity.path))));
    }
  }
}

void buildGallery(Directory captures, Directory destination) {
  destination.parent.createSync(recursive: true);
  final staged = destination.parent.createTempSync('.gallery-');
  try {
    copyTree(captures, staged);
    final sections = StringBuffer();
    for (final entry in profiles.entries) {
      final name = entry.key, profile = entry.value;
      sections.write('<section id="$name">');
      for (final theme in themes) {
        final dir = Directory(p.join(staged.path, theme, name));
        final files =
            dir
                .listSync()
                .whereType<File>()
                .where((f) => f.path.endsWith('.png'))
                .toList()
              ..sort((a, b) => a.path.compareTo(b.path));
        sections.write(
          '<div data-panel="$theme"${theme == 'dark' ? '' : ' hidden'}><h2>${profile.label} · ${files.length} screenshots</h2><div class="screens $name">',
        );
        for (final file in files) {
          final filename = p.basename(file.path),
              path = '$theme/$name/$filename';
          final words = filename
              .substring(3)
              .replaceFirst('.png', '')
              .replaceAll('-', ' ');
          final title = const HtmlEscape().convert(
            words[0].toUpperCase() + words.substring(1),
          );
          sections.write(
            '<a href="$path"><img loading="lazy" src="$path" width="${profile.pixelWidth}" height="${profile.pixelHeight}" alt="$title"><span>$title</span></a>',
          );
        }
        sections.write('</div></div>');
      }
      sections.write('</section>');
    }
    final buttons = themes
        .map(
          (t) =>
              '<button data-choice="$t" aria-pressed="${t == 'dark'}">${t == 'dark' ? 'Dark' : 'Light'}</button>',
        )
        .join(' ');
    final links = profiles.entries
        .map((e) => '<a href="#${e.key}">${e.value.label}</a>')
        .join(' ');
    final template = File('tool/screenshot_gallery.html').readAsStringSync();
    File(p.join(staged.path, 'index.html')).writeAsStringSync(
      template
          .replaceFirst('<!--BUTTONS-->', buttons)
          .replaceFirst('<!--LINKS-->', links)
          .replaceFirst('<!--SECTIONS-->', sections.toString()),
    );
    if (destination.existsSync()) destination.deleteSync(recursive: true);
    staged.renameSync(destination.path);
  } finally {
    if (staged.existsSync()) staged.deleteSync(recursive: true);
  }
}

void exportStore(Directory captures, Directory android, Directory desktop) {
  for (final category in [
    'phoneScreenshots',
    'sevenInchScreenshots',
    'tenInchScreenshots',
    'desktop',
  ]) {
    final target = category == 'desktop'
        ? desktop
        : Directory(p.join(android.path, category));
    target.createSync(recursive: true);
    final outputNames = <String>{};
    for (var i = 0; i < storeNames.length; i++) {
      final source = switch ((category, storeNames[i])) {
        ('phoneScreenshots', '04-setup.png') => '11-bot-setup.png',
        ('phoneScreenshots', final name) => name,
        (_, '05-build.png') => '09-home.png',
        (_, final name) => name,
      };
      final name =
          '${(i + 1).toString().padLeft(2, '0')}-${source.substring(3)}';
      File(p.join(captures.path, 'dark', category, source))
          .copySync(p.join(target.path, name));
      outputNames.add(name);
    }
    for (final file in target.listSync().whereType<File>()) {
      if ([
            '.png',
            '.jpg',
            '.jpeg',
          ].contains(p.extension(file.path).toLowerCase()) &&
          !outputNames.contains(p.basename(file.path))) {
        file.deleteSync();
      }
    }
    if (outputNames.length != 8) {
      throw StateError('Incomplete store export: $category');
    }
  }
}

Future<void> main(List<String> arguments) async {
  final args =
      (ArgParser()
            ..addOption(
              'url',
              defaultsTo: 'https://brandonp2412.github.io/stone-and-banner/',
            )
            ..addOption('web')
            ..addOption(
              'output',
              defaultsTo: 'fastlane/metadata/android/en-US/images',
            )
            ..addOption('desktop-output', defaultsTo: 'fastlane/screenshots')
            ..addOption('gallery', defaultsTo: 'build/screenshot-gallery')
            ..addOption('profile', allowed: profiles.keys)
            ..addOption('theme', allowed: themes)
            ..addOption('chromium')
            ..addOption('chromedriver')
            ..addOption('replay')
            ..addOption('jobs', defaultsTo: '4'))
          .parse(arguments);
  final replays = <String, String>{};
  for (final scene in ['board', 'setup', 'roll', 'cards', 'finished']) {
    final result = await Process.run(Platform.resolvedExecutable, [
      '--packages=.dart_tool/package_config.json',
      'tool/make_screenshot_replay.dart',
      scene,
    ]);
    if (result.exitCode != 0) {
      throw StateError('Replay $scene failed: ${result.stderr}');
    }
    final value = result.stdout.toString().trim();
    jsonDecode(value);
    replays[scene] = value;
  }
  if (args.option('replay') case final String replay) {
    replays['board'] = File(replay).readAsStringSync();
    jsonDecode(replays['board']!);
  }
  final selectedProfiles = profiles.keys.where(
    (x) => args.option('profile') == null || args.option('profile') == x,
  );
  final selectedThemes = themes.where(
    (x) => args.option('theme') == null || args.option('theme') == x,
  );
  final staged = await Directory.systemTemp.createTemp('stone-screens-');
  final chrome = await ChromeHarness.start(
    executable: args.option('chromedriver'),
  );
  HttpServer? server;
  try {
    var url = args.option('url')!;
    if (args.option('web') case final String web) {
      final path = args.wasParsed('url') ? Uri.parse(url).path : '/';
      final prefix = path.replaceFirst(RegExp(r'^/'), '');
      final handler = createStaticHandler(web, defaultDocument: 'index.html');
      server = await shelf.serve(
        (request) {
          if (prefix.isEmpty) return handler(request);
          if (!request.url.path.startsWith(prefix)) {
            return http.Response.notFound('Not found');
          }
          return handler(request.change(path: prefix));
        },
        InternetAddress.loopbackIPv4,
        0,
      );
      url = 'http://127.0.0.1:${server.port}$path';
    }
    final tasks = [
      for (final profile in selectedProfiles)
        for (final theme in selectedThemes) (profile, theme),
    ];
    final jobs = int.parse(args.option('jobs')!);
    if (jobs < 1) throw ArgumentError('jobs must be positive');
    Future<void> worker() async {
      while (tasks.isNotEmpty) {
        final (profile, theme) = tasks.removeAt(0);
        await captureProfile(
          chrome,
          url,
          staged,
          profile,
          theme,
          replays,
          args.option('chromium'),
        );
      }
    }

    await Future.wait(List.generate(jobs, (_) => worker()));
    final gallery = Directory(args.option('gallery')!);
    if (args.option('profile') != null || args.option('theme') != null) {
      copyTree(staged, gallery);
    } else {
      buildGallery(staged, gallery);
      exportStore(
        staged,
        Directory(args.option('output')!),
        Directory(args.option('desktop-output')!),
      );
    }
  } finally {
    await chrome.close();
    await server?.close(force: true);
    await staged.delete(recursive: true);
  }
}
