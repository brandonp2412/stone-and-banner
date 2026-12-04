import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:webdriver/async_io.dart' as wd;

class ChromeHarness {
  ChromeHarness._(this.process, this.endpoint);
  final Process process;
  final Uri endpoint;
  final sessions = <BrowserPage>[];

  static Future<ChromeHarness> start({String? executable}) async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    final process = await Process.start(
      executable ?? Platform.environment['CHROMEDRIVER'] ?? 'chromedriver',
      ['--port=$port'],
    );
    unawaited(process.stdout.drain<void>());
    unawaited(process.stderr.drain<void>());
    final endpoint = Uri.parse('http://127.0.0.1:$port/');
    final client = HttpClient();
    try {
      for (var attempt = 0; attempt < 100; attempt++) {
        try {
          final response = await (await client.getUrl(
            endpoint.resolve('status'),
          )).close();
          await response.drain<void>();
          if (response.statusCode == 200) {
            return ChromeHarness._(process, endpoint);
          }
        } on SocketException {
          // ChromeDriver is still starting.
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      throw StateError('ChromeDriver did not start');
    } catch (_) {
      process.kill();
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<BrowserPage> page({
    required int width,
    required int height,
    double scale = 1,
    String? binary,
    String? theme,
    String? initScript,
    bool clipboard = false,
    bool localNetwork = false,
  }) async {
    final session = await wd.createDriver(
      uri: endpoint,
      desired: {
        'browserName': 'chrome',
        'pageLoadStrategy': 'eager',
        'goog:loggingPrefs': {'browser': 'ALL'},
        'goog:chromeOptions': {
          if ((binary ?? Platform.environment['CHROMIUM_EXECUTABLE'])
              case final String chrome)
            'binary': chrome,
          'args': [
            '--headless',
            '--class=hidden',
            '--no-sandbox',
            '--disable-dev-shm-usage',
            '--disable-background-timer-throttling',
            '--force-prefers-reduced-motion',
            '--lang=en-US',
            if (localNetwork) '--disable-features=LocalNetworkAccessChecks',
          ],
          'mobileEmulation': {
            'deviceMetrics': {
              'width': width,
              'height': height,
              'pixelRatio': scale,
              'mobile': false,
              'touch': false,
            },
          },
        },
      },
    );
    final page = BrowserPage(session);
    sessions.add(page);
    try {
      if (theme != null) {
        await page.cdp('Emulation.setEmulatedMedia', {
          'features': [
            {'name': 'prefers-color-scheme', 'value': theme},
            {'name': 'prefers-reduced-motion', 'value': 'reduce'},
          ],
        });
      }
      if (initScript != null) {
        await page.cdp('Page.addScriptToEvaluateOnNewDocument', {
          'source': initScript,
        });
      }
      if (clipboard) {
        await page.cdp('Browser.grantPermissions', {
          'permissions': ['clipboardReadWrite', 'clipboardSanitizedWrite'],
        });
      }
      return page;
    } catch (_) {
      await page.close();
      rethrow;
    }
  }

  Future<void> close() async {
    for (final page in sessions.reversed) {
      await page.close();
    }
    process.kill();
    await process.exitCode;
  }
}

class BrowserPage {
  BrowserPage(this.driver);
  final wd.WebDriver driver;
  bool _closed = false;
  Future<dynamic> cdp(String command, Map<String, dynamic> params) => driver
      .postRequest('goog/cdp/execute', {'cmd': command, 'params': params});
  Future<dynamic> js(String script, [List<dynamic> args = const []]) =>
      driver.execute(script, args);
  Future<void> go(String url) => driver.get(url);
  Future<void> refresh() => driver.refresh();
  Future<void> front() async {
    await cdp('Page.bringToFront', {});
  }

  Future<void> waitFor(
    String condition, {
    List<dynamic> args = const [],
    int timeout = 30000,
  }) async {
    final watch = Stopwatch()..start();
    while (watch.elapsedMilliseconds < timeout) {
      try {
        if (await js(condition, args) == true) return;
      } on wd.WebDriverException {
        /* Navigation can replace the document. */
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw StateError(
      'Browser condition timed out after ${watch.elapsedMilliseconds}ms: $condition; args=$args',
    );
  }

  String selector(String id) => '[flt-semantics-identifier=${jsonEncode(id)}]';
  Future<void> enableSemantics() async {
    await waitFor(
      "return !!document.querySelector('flt-semantics-placeholder') || !!document.querySelector('[flt-semantics-identifier]')",
    );
    await js("document.querySelector('flt-semantics-placeholder')?.click()");
  }

  Future<void> waitId(
    String id, {
    int timeout = 30000,
    bool hidden = false,
  }) async {
    await waitFor(
      'const el=document.querySelector(arguments[0]);const visible=!!el && el.getBoundingClientRect().width>0 && el.getBoundingClientRect().height>0;return arguments[1] ? !visible : visible;',
      args: [selector(id), hidden],
      timeout: timeout,
    );
  }

  Future<int> countId(String id) async => (await js(
    'return document.querySelectorAll(arguments[0]).length',
    [selector(id)],
  )) as int;
  Future<String> textId(String id) async {
    await waitId(id);
    return (await js(
      "const el=document.querySelector(arguments[0]);return el.innerText || el.getAttribute('aria-label') || el.textContent || '';",
      [selector(id)],
    )).toString();
  }

  Future<void> clickId(String id, {int timeout = 30000}) async {
    await front();
    final watch = Stopwatch()..start();
    wd.WebDriverException? lastError;
    while (watch.elapsedMilliseconds < timeout) {
      await waitId(id, timeout: timeout - watch.elapsedMilliseconds);
      try {
        final element = await driver.findElement(
          wd.By.cssSelector(selector(id)),
        );
        await element.click();
        return;
      } on wd.WebDriverException catch (error) {
        lastError = error;
        // Wait for transitional overlays and rebuilt semantics nodes to clear.
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
    throw StateError(
      'Browser click timed out: $id; last WebDriver error: $lastError',
    );
  }

  Future<List<String>> prefixIds(String prefix) async {
    final ids = await js(
      "return Array.from(document.querySelectorAll('[flt-semantics-identifier]')).map(e=>e.getAttribute('flt-semantics-identifier')).filter(id=>id.startsWith(arguments[0])).sort()",
      [prefix],
    );
    return (ids as List).cast<String>();
  }

  Future<String> uniqueId(String prefix, {int timeout = 30000}) async {
    await waitFor(
      "return Array.from(document.querySelectorAll('[flt-semantics-identifier]')).filter(e=>e.getAttribute('flt-semantics-identifier').startsWith(arguments[0])).length===1",
      args: [prefix],
      timeout: timeout,
    );
    return (await prefixIds(prefix)).single;
  }

  Future<void> move(double x, double y) async {
    await cdp('Input.dispatchMouseEvent', {
      'type': 'mouseMoved',
      'x': x,
      'y': y,
    });
  }

  Future<void> tapBoardTarget(String id) => tapVisualTarget(id);

  /// Flutter's clipped or painted targets may not have clickable DOM nodes.
  /// Resolve the real visible target from its stable semantics identifier.
  Future<void> tapVisualTarget(String id) async {
    await front();
    await waitId(id);
    if (await countId(id) != 1) {
      throw StateError('Expected one visual target: $id');
    }
    final bounds = (await js(
      'const r=document.querySelector(arguments[0]).getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2];',
      [selector(id)],
    )) as List;
    final x = (bounds[0] as num).toDouble(), y = (bounds[1] as num).toDouble();
    final inViewport = await js(
      'return arguments[0]>=0 && arguments[1]>=0 && arguments[0]<innerWidth && arguments[1]<innerHeight',
      [x, y],
    );
    if (inViewport != true) {
      throw StateError('Visual target outside viewport: $id ($x, $y)');
    }
    await js(
      "const style=document.createElement('style');style.id='test-pointer-style';style.textContent='flt-semantics { pointer-events: none !important; }';document.head.append(style)",
    );
    try {
      await cdp('Input.dispatchMouseEvent', {
        'type': 'mousePressed',
        'x': x,
        'y': y,
        'button': 'left',
        'clickCount': 1,
      });
      await cdp('Input.dispatchMouseEvent', {
        'type': 'mouseReleased',
        'x': x,
        'y': y,
        'button': 'left',
        'clickCount': 1,
      });
    } finally {
      await js("document.getElementById('test-pointer-style')?.remove()");
    }
  }

  Future<String> clipboard(String predicate, {int timeout = 30000}) async {
    final watch = Stopwatch()..start();
    while (watch.elapsedMilliseconds < timeout) {
      await front();
      final value = await driver.executeAsync(
        "const done=arguments[arguments.length-1];navigator.clipboard.readText().then(value=>done(($predicate)?value:null)).catch(()=>done(null));",
        [],
      );
      if (value is String) return value;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw StateError('Clipboard did not contain expected value');
  }

  Future<void> enterName(String id, String text) async {
    await clickId(id);
    final element = (await driver.activeElement)!;
    await element.sendKeys('${wd.Keyboard.control}a\uE000');
    await element.sendKeys(text);
    await element.sendKeys(wd.Keyboard.tab);
  }

  Future<String> body() async =>
      (await js('return document.body.innerText')).toString();
  Future<void> save(String path) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(await driver.captureScreenshotAsList());
  }

  Future<void> assertNoErrors() async {
    final logs = await driver.logs.get(wd.LogType.browser).toList();
    final errors = logs.where(
      (e) =>
          e.level == wd.LogLevel.severe &&
          (e.message ?? '').contains('Uncaught'),
    );
    if (errors.isNotEmpty) throw StateError('Browser errors: $errors');
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await driver.quit();
    } catch (_) {}
  }
}
