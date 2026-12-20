import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:shelf/shelf_io.dart' as shelf;
import 'package:shelf_static/shelf_static.dart';

import 'browser_harness.dart';

void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

const sessionKey = 'stone-banner-guest-session-v1';

class Smoke {
  Smoke(this.chrome, this.site, this.output);
  final ChromeHarness chrome;
  final String site, output;
  final pages = <BrowserPage>[];
  Future<BrowserPage> player({
    int width = 1280,
    int height = 800,
    String? init,
  }) async {
    final page = await chrome.page(
      width: width,
      height: height,
      clipboard: true,
      localNetwork: site.startsWith('http://127.0.0.1:'),
      initScript: init,
    );
    pages.add(page);
    return page;
  }

  Future<void> open(BrowserPage page, String url) async {
    await page.go(url);
    await page.enableSemantics();
  }

  Future<String> hostInvite(BrowserPage host, {bool four = false}) async {
    await open(host, site);
    await host.clickId('home-multiplayer');
    if (four) await host.clickId('p2p-seats-4');
    await host.clickId('p2p-host');
    await host.clickId('p2p-copy-invite', timeout: 40000);
    final link = await host.clipboard("value.includes('#p2p=')");
    check(link.startsWith('$site#p2p='), 'Invalid invitation');
    return link;
  }

  Future<void> join(BrowserPage page, String invite, {String? name}) async {
    await open(page, invite);
    if (name != null) await page.enterName('p2p-name', name);
    await page.clickId('p2p-join');
    await page.waitId('p2p-connected', timeout: 65000);
  }

  Future<void> save(BrowserPage page, String name) =>
      page.save('$output/$name.png');
  Future<void> allReady(List<BrowserPage> players) async {
    for (final p in players) {
      await p.waitId('realm-map', timeout: 60000);
    }
  }

  Future<void> oneLink() async {
    final host = await player(), guest = await player(), other = await player();
    final invite = await hostInvite(host);
    await save(host, 'one-link-host');
    await join(guest, invite);
    await join(other, invite, name: 'Bob');
    await host.waitId('lobby-connected-2');
    check(
      (await host.textId('lobby-human-2')).contains('Bob'),
      'Second guest name missing',
    );
    await save(host, 'one-link-two-guests');
    await save(other, 'one-link-guest2');
    await host.clickId('p2p-start');
    await allReady([host, guest, other]);
    await save(guest, 'one-link-guest');
    await save(host, 'one-link-host-after');
    stdout.writeln(
      'PASS reusable invitation connects two guests and starts real WebRTC match',
    );
  }

  Future<void> twoHumansTwoBots() async {
    final host = await player(), guest = await player();
    final invite = await hostInvite(host, four: true);
    await join(guest, invite, name: 'HumanGuest');
    await host.waitId('lobby-connected-1');
    await host.clickId('p2p-fill-bots');
    await host.waitId('lobby-bot-2');
    await host.waitId('lobby-bot-3');
    check(
      await host.countId('lobby-bot-2') == 1 &&
          await host.countId('lobby-bot-3') == 1,
      'Missing bot seats',
    );
    check(
      (await host.textId('lobby-human-1')).contains('HumanGuest'),
      'Guest seat name missing',
    );
    await save(host, 'two-human-two-bots-lobby');
    await host.clickId('p2p-start');
    await allReady([host, guest]);
    for (final page in [host, guest]) {
      check(await page.countId('realm-map') == 1, 'Match not visible');
      check(
        !(await page.body()).contains('Resume computer'),
        'Unrequested resume control',
      );
    }
    await save(host, 'two-human-two-bots-host-match');
    await save(guest, 'two-human-two-bots-guest-match');
    stdout.writeln(
      'PASS two humans, two bots, real WebRTC start, no resume control',
    );
  }

  /// The host freezes mid-match (Android screen off, backgrounded mobile
  /// tab). The guest must notice the silent host instead of running its turn
  /// clock out on a dead match, and both must recover once the host returns.
  Future<void> hostSuspend() async {
    final host = await player(), guest = await player();
    final invite = await hostInvite(host, four: true);
    await join(guest, invite, name: 'HumanGuest');
    await host.waitId('lobby-connected-1');
    await host.clickId('p2p-fill-bots');
    await host.waitId('lobby-bot-3');
    await host.clickId('p2p-start');
    await allReady([host, guest]);
    await host.cdp('Page.setWebLifecycleState', {'state': 'frozen'});
    var noticed = false;
    for (var i = 0; i < 60 && !noticed; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      final text = await guest.body();
      noticed =
          text.contains('Host disconnected') || text.contains('Reconnecting');
    }
    await save(guest, 'host-suspend-guest-noticed');
    if (!noticed) {
      stdout.writeln(
        'GUEST BODY: ${(await guest.body()).replaceAll('\n', ' | ')}',
      );
    }
    check(noticed, 'Guest never noticed the frozen host');
    await host.cdp('Page.setWebLifecycleState', {'state': 'active'});
    var recovered = false;
    for (var i = 0; i < 120 && !recovered; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      recovered =
          !(await guest.body()).contains('Host disconnected') &&
          !(await guest.body()).contains('Reconnecting') &&
          await guest.countId('realm-map') == 1 &&
          await host.countId('p2p-disconnected') == 0 &&
          await guest.countId('p2p-disconnected') == 0;
    }
    await save(host, 'host-suspend-host-after');
    await save(guest, 'host-suspend-guest-after');
    if (!recovered) {
      stdout.writeln(
        'GUEST AFTER: ${(await guest.body()).replaceAll('\n', ' | ')}',
      );
      stdout.writeln(
        'HOST AFTER: ${(await host.body()).replaceAll('\n', ' | ')}',
      );
    }
    check(recovered, 'Match did not recover after the host resumed');
    stdout.writeln(
      'PASS frozen host detected by guest, match recovered after host resumed',
    );
  }

  Future<String?> session(BrowserPage page) async => (await page.js(
    'return sessionStorage.getItem(arguments[0])',
    [sessionKey],
  )) as String?;
  Future<String> token(BrowserPage page) async =>
      (jsonDecode((await session(page))!) as Map)['token'] as String;
  Future<void> reload(BrowserPage page) async {
    await page.refresh();
    await page.enableSemantics();
  }

  Future<void> freshTab(BrowserPage page) async {
    final old = await page.driver.window;
    final newWindow =
        await page.driver.postRequest('window/new', {'type': 'tab'}) as Map;
    await old.close();
    await page.driver.postRequest('window', {'handle': newWindow['handle']});
  }

  Future<BrowserPage> activeTarget(
    List<BrowserPage> players,
    String prefix,
  ) async {
    final watch = Stopwatch()..start();
    while (watch.elapsed < const Duration(seconds: 30)) {
      for (final page in players) {
        if ((await page.prefixIds(prefix)).isNotEmpty) return page;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw StateError('No active board target: $prefix');
  }

  Future<void> reconnect() async {
    final host = await player(width: 1440, height: 900),
        guest = await player(width: 1440, height: 900),
        other = await player(width: 1440, height: 900);
    final invite = await hostInvite(host);
    await join(guest, invite);
    await join(other, invite, name: 'OtherGuest');
    await save(guest, '01-guest-lobby');
    await save(host, '01-full-lobby');
    final savedToken = await token(guest);
    check(savedToken.length == 64, 'Wrong seat token length');
    await reload(guest);
    await guest.waitId('p2p-connected');
    check(
      (await guest.textId('p2p-connected')).contains('Seat 2'),
      'Lobby recovery changed seat',
    );
    await save(guest, '02-recovered-lobby');
    await save(host, '02-recovered-host');
    await host.clickId('p2p-start');
    await allReady([host, guest, other]);
    await save(guest, '03-match-before-refresh');
    var recovered = false;
    for (var step = 0; step < 6; step++) {
      final active = await activeTarget([host, guest, other], 'board-vertex-');
      final legal = await active.prefixIds('board-vertex-');
      check(legal.isNotEmpty, 'No legal setup village');
      await active.tapBoardTarget(legal.first);
      await activeTarget([active], 'board-edge-');
      if (identical(active, guest) && step >= 3) {
        await save(guest, '03-second-road-before-loss');
        await guest.js('history.back()');
        await guest.waitId('p2p-stay');
        await save(guest, '03-browser-back-confirmation');
        await guest.clickId('p2p-stay');
        await activeTarget([guest], 'board-edge-');
        await guest.js('history.forward()');
        await activeTarget([guest], 'board-edge-');
        check(
          await token(guest) == savedToken,
          'Back/Forward changed guest token',
        );
        await guest.js('sessionStorage.clear()');
        await reload(guest);
        await activeTarget([guest], 'board-edge-');
        check(
          await token(guest) == savedToken,
          'Storage eviction changed guest token',
        );
        await save(guest, '03-second-road-restored');
        recovered = true;
      }
      final roads = await active.prefixIds('board-edge-');
      check(roads.isNotEmpty, 'No legal setup road');
      await active.tapBoardTarget(roads.first);
      await active.waitFor(
        "return !Array.from(document.querySelectorAll('[flt-semantics-identifier]')).some(n=>n.getAttribute('flt-semantics-identifier').startsWith('board-edge-'))",
      );
      stdout.writeln('PASS setup placement ${step + 1}');
    }
    check(recovered, 'Guest second-road recovery not exercised');
    await guest.clickId('own-player-tile');
    await guest.clickId('match-leave-room-menu');
    await guest.waitId('p2p-stay');
    await save(guest, '03a-leave-confirmation');
    await guest.clickId('p2p-confirm-leave');
    await guest.waitId('home-multiplayer');
    await host.waitId('p2p-disconnected');
    await save(host, '03c-host-disconnect-modal');
    await host.clickId('p2p-error-diagnostics');
    final report = jsonDecode(
      await host.clipboard("value.includes('signallingTrace')"),
    ) as Map;
    check(
      report['role'] == 'host' && report['computer']['paused'] == true,
      'Host did not pause with disconnect diagnostics',
    );
    check(await session(guest) == null, 'Leaving did not clear tab session');
    await save(guest, '03b-left-match');
    await freshTab(guest);
    await open(guest, invite);
    await guest.waitId('realm-map');
    final saved = jsonDecode((await session(guest))!) as Map;
    check(
      saved['token'] == savedToken && saved['name'] == 'Guest',
      'Fresh tab did not restore original seat',
    );
    await save(guest, '04-rejoined-after-leave');
    await host.waitId('p2p-disconnected', hidden: true);
    final stranger = await player(width: 1440, height: 900);
    await open(stranger, invite);
    await stranger.clickId('p2p-join');
    await stranger.waitId('p2p-status-banner');
    check(
      (await stranger.textId('p2p-status-banner'))
          .contains('Room has no available player seats'),
      'Unauthorized same-name guest not rejected',
    );
    check(
      await stranger.countId('realm-map') == 0,
      'Unauthorized guest got match access',
    );
    await save(stranger, '05-unauthorized-guest-rejected');
    await guest.js('sessionStorage.clear()');
    await reload(guest);
    await guest.waitId('realm-map');
    check(
      await token(guest) == savedToken,
      'Live match storage eviction changed token',
    );
    await save(guest, '05a-recovered-after-storage-loss');
    for (var i = 0; i < 2; i++) {
      await reload(guest);
      await guest.waitId('realm-map');
      await save(guest, '06-recovered-match-$i');
      final current = jsonDecode((await session(guest))!) as Map;
      check(
        current['token'] == savedToken && current['name'] == 'Guest',
        'Repeated refresh changed original guest',
      );
    }
    stdout.writeln(
      'PASS lobby and match recovery, Back/Forward, second road, leave, fresh tab, unauthorized rejection, repeated refresh',
    );
  }

  Future<void> friends() async {
    const observe = """window.testGuestChannels = [];
  window.RTCPeerConnection = class extends RTCPeerConnection {
    constructor(...args) {super(...args);this.addEventListener('datachannel',event=>{
      window.testGuestChannels.push(event.channel);const count=window.testGuestChannels.length;
      event.channel.addEventListener('open',()=>{document.documentElement.dataset.testGuestChannel=count;});
    });}
  };""";
    final host = await player(width: 390, height: 844, init: observe),
        guest = await player(width: 390, height: 844, init: observe);
    final invite = await hostInvite(host);
    await join(guest, invite);
    await host.waitId('lobby-connected-1');
    await host.clickId('p2p-friends');
    final add = await host.uniqueId('friend-add-');
    final friend = add.substring('friend-add-'.length);
    await host.clickId(add);
    await host.waitId('friend-joined-$friend');
    await save(host, '01-added-friend');
    await host.clickId('friends-back');
    for (final page in [guest, host]) {
      await page.clickId('p2p-back');
      await page.clickId('p2p-confirm-leave');
      await page.waitId('home-multiplayer');
    }
    for (final page in [host, guest]) {
      await reload(page);
      await page.waitId('home-multiplayer');
    }
    await host.clickId('home-multiplayer');
    await host.clickId('p2p-host');
    await host.waitId('p2p-copy-invite');
    await host.clickId('p2p-friends');
    await host.waitId('friend-invite-$friend');
    await save(host, '02-new-lobby-invite');
    await host.clickId('friend-invite-$friend');
    await host.waitId('friend-invite-sent-$friend');
    await guest.waitId('friend-invite-join');
    await save(guest, '03-accept-invitation');
    await guest.clickId('friend-invite-join');
    await guest.waitId('p2p-connected', timeout: 60000);
    await save(guest, '04-joined-new-lobby');
    await host.waitId('friend-joined-$friend');
    await save(host, '05-friend-in-new-lobby');
    await host.clickId('friends-back');
    await host.waitId('p2p-copy-invite');
    await save(host, '06-host-lobby');
    await host.clickId('p2p-fill-bots');
    await host.waitId('lobby-bot-2');
    await host.clickId('p2p-start');
    await allReady([host, guest]);
    final original = await session(guest);
    check(
      original != null && original.contains('"name":"Guest"'),
      'Original guest session absent',
    );
    final count =
        await guest.js('return window.testGuestChannels.length') as int;
    await guest.js('window.testGuestChannels.at(-1).close()');
    await guest.waitFor(
      'return document.documentElement.dataset.testGuestChannel===String(arguments[0])',
      args: [count + 1],
      timeout: 60000,
    );
    await guest.waitId('realm-map');
    await guest.waitId('p2p-status-banner', hidden: true);
    await guest.waitId('p2p-disconnected', hidden: true);
    check(
      await session(guest) == original,
      'Data channel recovery changed original seat',
    );
    await guest.js('history.back()');
    await guest.waitId('p2p-stay');
    await guest.clickId('p2p-stay');
    await guest.waitId('realm-map');
    await reload(guest);
    await guest.waitId('realm-map', timeout: 60000);
    check(await session(guest) == original, 'Reload changed friend seat');
    await freshTab(guest);
    await open(guest, site);
    check(await session(guest) == null, 'New tab carried old session');
    await guest.clickId('home-reconnect');
    await guest.waitId('realm-map', timeout: 60000);
    check(
      await session(guest) == original,
      'Fresh tab recovery changed friend seat',
    );
    stdout.writeln(
      'PASS friend persistence, fresh invitation, channel reconnect, Back confirmation, reload and new tab recovery',
    );
  }

  Future<void> diagnostics() async {
    const key = '1234567890abcdef1234567890abcdef';
    final encoded = base64Url
        .encode(utf8.encode(jsonEncode({'v': 2, 'type': 'room', 'key': key})))
        .replaceAll('=', '');
    final page = await player(width: 1200, height: 800);
    await open(page, '$site#p2p=$encoded');
    await page.clickId('p2p-join');
    await page.waitId('p2p-error-diagnostics', timeout: 60000);
    await page.clickId('p2p-error-diagnostics');
    final report = jsonDecode(
      await page.clipboard("value.includes('signallingTrace')"),
    ) as Map;
    final trace = (report['signallingTrace'] as List).cast<Map>();
    check(
      report['status']['activePeerConnections'] == 0,
      'Unexpected active peers after handshake failure',
    );
    check(
      trace.where((x) => x['event'] == 'connect_attempt').length == 3,
      'Wrong connection attempt count',
    );
    check(
      trace.where((x) => x['event'] == 'connect_attempt_failed').length == 3,
      'Wrong connection failure count',
    );
    final probes = trace.where((x) => x['event'] == 'http_probe').toList();
    check(
      probes.isNotEmpty &&
          probes.last['httpStatus'] == 200 &&
          probes.last['roomState'] == 'host_ready' &&
          probes.last['serverProtocol'] == 2 &&
          probes.last['cloudflareRay'] == 'deadbeef-AKL',
      'HTTP probe evidence missing',
    );
    check(
      !jsonEncode(report).contains(key),
      'Private room key leaked in diagnostics',
    );
    await save(page, 'diagnostic-websocket-503');
    stdout.writeln(
      'PASS failed WebSocket, reachable HTTP probe, diagnostics and key redaction',
    );
  }

  Future<void> run(String scenario) async {
    try {
      switch (scenario) {
        case 'one-link':
          await oneLink();
        case 'two-humans-two-bots':
          await twoHumansTwoBots();
        case 'reconnect':
          await reconnect();
        case 'friends':
          await friends();
        case 'host-suspend':
          await hostSuspend();
        case 'diagnostics':
          await diagnostics();
        default:
          throw ArgumentError('Unknown scenario: $scenario');
      }
      for (final page in pages) {
        await page.assertNoErrors();
      }
    } catch (_) {
      for (var i = 0; i < pages.length; i++) {
        try {
          await save(pages[i], 'failure-$scenario-$i');
          stderr.writeln(await pages[i].body());
        } catch (_) {
          // Best-effort diagnostic capture must not hide the original failure.
        }
      }
      rethrow;
    } finally {
      for (final page in pages) {
        await page.close();
      }
      pages.clear();
    }
  }
}

Future<HttpServer> diagnosticWorker(int port) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  server.listen((request) async {
    if (request.uri.path.startsWith('/signal/status/')) {
      request.response.headers.contentType = ContentType.json;
      request.response.headers.set('Access-Control-Allow-Origin', '*');
      request.response.headers.set('Access-Control-Expose-Headers', 'CF-Ray');
      request.response.headers.set('CF-Ray', 'deadbeef-AKL');
      request.response.write(
        jsonEncode({
          'protocol': 2,
          'state': 'host_ready',
          'hostSocketCount': 1,
          'pendingGuests': 0,
        }),
      );
    } else {
      request.response.statusCode = 503;
      request.response.write('Cloudflare-style failed handshake');
    }
    await request.response.close();
  });
  return server;
}

Future<void> main(List<String> arguments) async {
  final parser = ArgParser()
    ..addOption(
      'url',
      defaultsTo:
          Platform.environment['STONE_TEST_URL'] ?? 'http://127.0.0.1:8768/',
    )
    ..addOption('web')
    ..addOption(
      'output',
      defaultsTo:
          Platform.environment['STONE_TEST_SCREENSHOTS'] ??
          '/tmp/stone-browser-smoke',
    )
    ..addOption('chromedriver')
    ..addOption('worker-port', defaultsTo: '8799')
    ..addFlag(
      'external-worker',
      defaultsTo: Platform.environment.containsKey('STONE_EXTERNAL_WORKER'),
    );
  final args = parser.parse(arguments);
  if (args.rest.length != 1) {
    throw ArgumentError(
      'Choose one-link, two-humans-two-bots, friends, reconnect, host-suspend, or diagnostics',
    );
  }
  final scenario = args.rest.single;
  final chrome = await ChromeHarness.start(
    executable: args.option('chromedriver'),
  );
  HttpServer? siteServer, diagnostics;
  Process? worker;
  try {
    var site = args.option('url')!;
    if (args.option('web') case final String web) {
      siteServer = await shelf.serve(
        createStaticHandler(web, defaultDocument: 'index.html'),
        InternetAddress.loopbackIPv4,
        0,
      );
      site = 'http://127.0.0.1:${siteServer.port}/';
    }
    final port = int.parse(args.option('worker-port')!);
    if (scenario == 'diagnostics') {
      diagnostics = await diagnosticWorker(port);
    } else if (!args.flag('external-worker')) {
      worker = await Process.start('npx', [
        '--yes',
        'wrangler',
        'dev',
        '--config',
        'wrangler.signalling.jsonc',
        '--port',
        '$port',
        '--ip',
        '127.0.0.1',
        '--local',
        '--inspector-port',
        '0',
      ]);
      unawaited(worker.stdout.transform(utf8.decoder).forEach(stdout.write));
      unawaited(worker.stderr.transform(utf8.decoder).forEach(stderr.write));
      final client = HttpClient();
      var ready = false;
      try {
        for (var i = 0; i < 300; i++) {
          try {
            final response = await (await client.getUrl(
              Uri.parse('http://127.0.0.1:$port/'),
            )).close();
            await response.drain<void>();
            ready = true;
            break;
          } on SocketException {
            // The local server may still be starting; retry below.
          }
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      } finally {
        client.close(force: true);
      }
      check(ready, 'Local signaling Worker did not start');
    }
    await Smoke(chrome, site, args.option('output')!).run(scenario);
  } finally {
    await chrome.close();
    await siteServer?.close(force: true);
    await diagnostics?.close(force: true);
    if (worker != null) {
      worker.kill();
      await worker.exitCode;
    }
  }
}
