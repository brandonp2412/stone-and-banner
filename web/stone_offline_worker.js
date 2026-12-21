'use strict';

const scope = new URL(self.registration.scope);
const params = new URL(self.location.href).searchParams;
const version = params.get('v') || 'dev';
// The Dart bundle this browser runs: main.dart.wasm with its loader, or
// main.dart.js. Only that one is installed, so updates do not fetch both.
const wasm = params.get('main') === 'wasm';
const prefix = 'stone-banner-offline:' + scope.pathname + ':';
const cacheName = prefix + version;
const manifestKey = '__offline_manifest';
const asset = (path) => new URL(path, scope).href;

// Cache the app shell before taking control. Fonts and renderer assets are
// cached as the engine loads them; all bundled resource icon packs are small.
const packs = ['banner', 'treasury', 'carved-stone', 'game-icons',
  'mdi', 'fluent-emoji-flat', 'noto', 'twemoji'];
const goods = ['wood', 'brick', 'wheat', 'wool', 'ore', 'paper', 'cloth', 'coin'];
const shell = [
  'index.html', 'flutter_bootstrap.js', 'p2p.js', 'iab_banner.js', 'friends_push.js', 'profile.js',
  ...(wasm ? ['main.dart.wasm', 'main.dart.mjs'] : ['main.dart.js']),
  'manifest.json', 'favicon.png', 'version.json',
  'assets/AssetManifest.bin', 'assets/AssetManifest.bin.json',
  'assets/FontManifest.json', 'assets/fonts/MaterialIcons-Regular.otf',
  'assets/assets/fonts/NotoSans-Regular.ttf', 'assets/assets/fonts/NotoSans-Bold.ttf',
  'assets/assets/art/stone_banner_crest.jpg',
  ...goods.slice(0, 5).map((good) => 'assets/assets/icons/tabletop/' + good + '.png'),
  ...packs.flatMap((pack) => goods.map((good) => 'assets/assets/icons/' + pack + '/' + good + '.png')),
];
const bundle = ['main.dart.js', 'main.dart.wasm', 'main.dart.mjs'];
const cacheable = (path) => shell.includes(path) || bundle.includes(path) ||
  path.startsWith('assets/') || path.startsWith('canvaskit/') || path.startsWith('icons/');

async function readManifest(cache) {
  try {
    const response = await cache.match(manifestKey);
    return response ? (await response.json()).files || {} : {};
  } catch (_) {
    return {};
  }
}

self.addEventListener('install', (event) => {
  event.waitUntil((async () => {
    let files = {};
    try {
      const response = await fetch(asset('offline_manifest.json'), {cache: 'no-cache'});
      if (response.ok) files = (await response.json()).files || {};
    } catch (_) {}
    const cache = await caches.open(cacheName);
    // Reuse every file whose content hash is unchanged since an earlier
    // install, including engine files cached on demand.
    for (const name of await caches.keys()) {
      if (!name.startsWith(prefix) || name === cacheName) continue;
      const old = await caches.open(name);
      const previous = await readManifest(old);
      for (const [path, hash] of Object.entries(files)) {
        if (previous[path] !== hash || await cache.match(asset(path))) continue;
        const response = await old.match(asset(path));
        if (response) await cache.put(asset(path), response);
      }
    }
    // Revalidate the rest against the HTTP cache: a page that has just loaded
    // these files gets 304 responses rather than a second download.
    await Promise.all(shell.map(async (path) => {
      if (await cache.match(asset(path))) return;
      const response = await fetch(new Request(asset(path), {cache: 'no-cache'}));
      if (!response.ok) throw new Error('Could not cache ' + path);
      await cache.put(asset(path), response);
    }));
    await cache.put(manifestKey, new Response(JSON.stringify({files}),
      {headers: {'Content-Type': 'application/json'}}));
    await self.skipWaiting();
  })());
});

self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    for (const name of await caches.keys()) {
      if (name.startsWith(prefix) && name !== cacheName) await caches.delete(name);
    }
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  const url = new URL(request.url);
  if (request.method !== 'GET' || url.origin !== scope.origin ||
      !url.pathname.startsWith(scope.pathname)) return;
  const path = url.pathname.slice(scope.pathname.length);

  // The shell and bootstrap check for a new deployment online. They fall
  // back to the last complete installed build rather than mixing versions.
  if (request.mode === 'navigate' || path === 'flutter_bootstrap.js') {
    event.respondWith((async () => {
      const fallback = request.mode === 'navigate' ? asset('index.html') : asset(path);
      try {
        const response = await fetch(request);
        if (response.ok) return response;
      } catch (_) {}
      return (await (await caches.open(cacheName)).match(fallback)) || Response.error();
    })());
    return;
  }

  // Only cache this build's static files; never intercept signalling or APIs.
  if (!cacheable(path)) return;
  event.respondWith((async () => {
    const cache = await caches.open(cacheName);
    const key = asset(path);
    const cached = await cache.match(key);
    if (cached) return cached;
    const response = await fetch(request);
    if (response.ok) await cache.put(key, response.clone());
    return response;
  })());
});

// A first visit renders before the worker installs. Cache the engine and
// other same-origin static files the page loaded, for offline reloads.
self.addEventListener('message', (event) => {
  if (event.data?.type !== 'cache-startup-resources' ||
      !Array.isArray(event.data.urls)) return;
  event.waitUntil((async () => {
    const cache = await caches.open(cacheName);
    await Promise.allSettled(event.data.urls.map(async (value) => {
      const url = new URL(value);
      if (url.origin !== scope.origin || !url.pathname.startsWith(scope.pathname)) return;
      const path = url.pathname.slice(scope.pathname.length);
      if (!cacheable(path)) return;
      const key = asset(path);
      if (await cache.match(key)) return;
      const response = await fetch(key, {cache: 'no-cache'});
      if (response.ok) await cache.put(key, response);
    }));
  })());
});

// Friend invitations pushed to the installed web app while it is closed.
const roomLink = (key) => {
  const json = JSON.stringify({v: 2, type: 'room', key, via: 'invite'});
  const encoded = btoa(json).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  return new URL('#p2p=' + encoded, scope).href;
};

self.addEventListener('push', (event) => {
  let data = {};
  try { data = event.data ? event.data.json() : {}; } catch (_) {}
  const key = /^[a-f0-9]{32}$/.test(data.roomKey || '') ? data.roomKey : null;
  const name = typeof data.name === 'string' && data.name.trim()
    ? data.name.trim().slice(0, 32) : 'A friend';
  event.waitUntil(self.registration.showNotification(name + ' invited you', {
    body: key ? 'Tap to join their Stone & Banner lobby.' : 'Open Stone & Banner to see it.',
    icon: asset('icons/Icon-192.png'),
    badge: asset('icons/Icon-192.png'),
    tag: 'friend-invite-' + (key || 'unknown'),
    renotify: true,
    data: {key, expires: typeof data.expires === 'number' ? data.expires : null},
  }));
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const {key, expires} = event.notification.data || {};
  const live = key && (!expires || expires > Date.now());
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({type: 'window', includeUncontrolled: true});
    for (const client of windows) {
      if (!client.url.startsWith(scope.href)) continue;
      if (live) client.postMessage({type: 'stone-friend-invite', key});
      if ('focus' in client) return client.focus();
    }
    return self.clients.openWindow(live ? roomLink(key) : scope.href);
  })());
});
