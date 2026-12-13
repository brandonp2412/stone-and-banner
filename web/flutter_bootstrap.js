{{flutter_js}}
{{flutter_build_config}}

// Flutter's deprecated worker now unregisters itself. Keep local games
// reloadable offline and serve the renderer from this site's own build.
const bundleKey = 'stone-banner-main-bundle';

function storedBundle() {
  try {
    return localStorage.getItem(bundleKey);
  } catch (_) {
    return null;
  }
}

async function prepareOffline(bundle) {
  if (!('serviceWorker' in navigator) || !window.isSecureContext) return;
  try {
    const workerUrl = new URL('stone_offline_worker.js', document.baseURI);
    workerUrl.searchParams.set('v', {{flutter_service_worker_version}});
    if (bundle) workerUrl.searchParams.set('main', bundle);
    const registration = await navigator.serviceWorker.register(workerUrl, {
      updateViaCache: 'none',
    });
    const worker = registration.installing || registration.waiting || registration.active;
    if (worker && worker.state !== 'activated') {
      await new Promise((resolve) => {
        const done = () => {
          if (worker.state === 'activated' || worker.state === 'redundant') {
            worker.removeEventListener('statechange', done);
            resolve();
          }
        };
        worker.addEventListener('statechange', done);
        done();
      });
    }
    if (registration.active) await navigator.serviceWorker.ready;
  } catch (_) {
    // Private mode or an unavailable worker must not block local play.
  }
}

(async () => {
  const controlled = !!navigator.serviceWorker?.controller;
  // A returning controlled page must switch to the new version before loading
  // its Dart bundle. The new worker copies unchanged files from the old
  // cache, so this waits only for files the page would download anyway.
  if (controlled) await prepareOffline(storedBundle());
  window.addEventListener('flutter-first-frame', async () => {
    const loaded = performance.getEntriesByType('resource').map(entry => entry.name);
    const bundle = loaded.some(url => url.includes('main.dart.wasm')) ? 'wasm' : 'js';
    try {
      localStorage.setItem(bundleKey, bundle);
    } catch (_) {}
    if (controlled) return;
    // A first visit installs the worker only after the game is showing, so
    // its downloads never compete with the files needed to start.
    await prepareOffline(bundle);
    const worker = navigator.serviceWorker?.controller;
    if (!worker) return;
    worker.postMessage({type: 'cache-startup-resources', urls: loaded});
  }, { once: true });
  try {
    await _flutter.loader.load({
      config: { canvasKitBaseUrl: new URL('canvaskit/', document.baseURI).href },
    });
  } catch (_) {
    const message = document.getElementById('stone-loading-message');
    if (message) message.textContent = 'Could not load the game. Please reload.';
  }
})();
