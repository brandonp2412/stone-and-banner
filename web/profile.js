// Keeps a web player's friend identity across storage loss.
//
// Friends know a player by an ID derived from a secret kept in localStorage.
// Safari wipes script-written storage after seven days without a visit, and
// players clear site data, so this script also keeps:
//  - the secret in a first-party HttpOnly cookie (functions/api/identity.js),
//    which that purge leaves alone; and
//  - a backup of the name, friends and recent players on the signalling
//    Worker, encrypted here with a key derived from the secret, so the Worker
//    cannot read it.
// When the page starts without an identity, both are restored before the
// game boots. Nothing here may stop the game from starting.
(function (root) {
  'use strict';
  const KEYS = {
    identity: 'flutter.friends_identity_v2',
    contacts: 'flutter.friends_contacts_v2',
    recent: 'flutter.friends_recent_v1',
    name: 'flutter.multiplayer_player_name',
  };
  const ENDPOINT_KEY = 'stone-friends-endpoint';
  const DEFAULT_ENDPOINT = 'https://stone-banner-signal.brandonp2412.workers.dev/friends/';
  const COOKIE_MARK = 'stone-identity-cookie';
  const BACKUP_MARK = 'stone-profile-backup';
  const COOKIE_REFRESH = 7 * 24 * 3600 * 1000;
  const SECRET = /^[a-f0-9]{64}$/;
  const FRIEND = /^[a-f0-9]{64}$/;
  const store = root.localStorage;
  const subtle = root.crypto && root.crypto.subtle;

  const read = key => {
    try { return JSON.parse(store.getItem(key)); } catch (_) { return null; }
  };
  const write = (key, value) => {
    try { store.setItem(key, JSON.stringify(value)); } catch (_) {}
  };
  const secret = () => {
    const value = read(KEYS.identity);
    return typeof value === 'string' && SECRET.test(value) ? value : null;
  };
  const endpoint = () => {
    let value = null;
    try { value = store.getItem(ENDPOINT_KEY); } catch (_) {}
    return /^(https|http):\/\/[^ ]+\/friends\/$/.test(value || '') ? value : DEFAULT_ENDPOINT;
  };
  const people = key => {
    const out = [];
    const raw = read(key);
    if (!Array.isArray(raw)) return out;
    for (const item of raw) {
      try {
        const person = JSON.parse(item);
        if (FRIEND.test(person.id) && typeof person.name === 'string') {
          out.push({id: person.id, name: person.name});
        }
      } catch (_) {}
    }
    return out;
  };
  const savePeople = (key, list) =>
    write(key, list.map(p => JSON.stringify({id: p.id, name: p.name})));

  const hex = bytes => [...new Uint8Array(bytes)].map(b => b.toString(16).padStart(2, '0')).join('');
  const b64u = bytes => btoa(String.fromCharCode(...new Uint8Array(bytes)))
    .replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  const unb64u = text => Uint8Array.from(atob(text.replace(/-/g, '+').replace(/_/g, '/') +
    '==='.slice((text.length + 3) % 4)), c => c.charCodeAt(0));
  const sha256 = async text => hex(await subtle.digest('SHA-256', new TextEncoder().encode(text)));

  async function backupKey(value) {
    const material = await subtle.importKey('raw', new TextEncoder().encode(value), 'HKDF', false, ['deriveKey']);
    return subtle.deriveKey(
      {name: 'HKDF', hash: 'SHA-256', salt: new TextEncoder().encode('stone-banner'),
        info: new TextEncoder().encode('profile backup v1')},
      material, {name: 'AES-GCM', length: 256}, false, ['encrypt', 'decrypt']);
  }

  async function timed(url, options, ms) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), ms);
    try {
      return await fetch(url, {...options, signal: controller.signal});
    } finally {
      clearTimeout(timer);
    }
  }

  function profile() {
    const name = read(KEYS.name);
    return {
      v: 1,
      name: typeof name === 'string' ? name : null,
      contacts: people(KEYS.contacts),
      recent: people(KEYS.recent),
    };
  }

  // Adds a backed-up or handed-off profile to what this browser has.
  function merge(incoming) {
    if (!incoming || typeof incoming !== 'object') return;
    const join = (key, list) => {
      if (!Array.isArray(list)) return;
      const merged = new Map(people(key).map(p => [p.id, p]));
      for (const p of list) {
        if (p && FRIEND.test(p.id) && typeof p.name === 'string' && !merged.has(p.id)) {
          merged.set(p.id, {id: p.id, name: p.name});
        }
      }
      savePeople(key, [...merged.values()]);
    };
    join(KEYS.contacts, incoming.contacts);
    join(KEYS.recent, incoming.recent);
    if (typeof incoming.name === 'string' && incoming.name.trim() && read(KEYS.name) == null) {
      write(KEYS.name, incoming.name);
    }
  }

  async function restore() {
    if (secret() || !subtle) return false;
    let saved = null;
    try {
      const response = await timed('api/identity', {credentials: 'same-origin'}, 1500);
      if (response.ok) saved = (await response.json()).secret;
    } catch (_) {
      return false;
    }
    if (typeof saved !== 'string' || !SECRET.test(saved) || secret()) return false;
    write(KEYS.identity, saved);
    try {
      const id = await sha256(saved);
      const response = await timed(endpoint() + id + '/restore', {
        method: 'POST',
        headers: {'Authorization': 'Bearer ' + saved, 'Content-Type': 'application/json'},
        body: '{}',
      }, 2500);
      if (response.ok) {
        const bytes = unb64u((await response.json()).data);
        const plain = await subtle.decrypt({name: 'AES-GCM', iv: bytes.slice(0, 12)},
          await backupKey(saved), bytes.slice(12));
        merge(JSON.parse(new TextDecoder().decode(plain)));
      }
    } catch (_) {
      // The identity alone still lets friends find this player.
    }
    return true;
  }

  async function keepCookie() {
    const value = secret();
    if (!value) return;
    const mark = read(COOKIE_MARK);
    const digest = (await sha256('cookie:' + value)).slice(0, 16);
    if (mark && mark.d === digest && Date.now() - mark.t < COOKIE_REFRESH) return;
    try {
      const response = await timed('api/identity', {
        method: 'POST', credentials: 'same-origin',
        headers: {'Content-Type': 'application/json'},
        body: JSON.stringify({secret: value}),
      }, 5000);
      if (response.ok) write(COOKIE_MARK, {d: digest, t: Date.now()});
    } catch (_) {}
  }

  let backingUp = false;
  async function backup() {
    const value = secret();
    if (!value || backingUp || !subtle) return;
    const current = profile();
    if (!current.contacts.length && !current.recent.length && !current.name) return;
    const plain = JSON.stringify(current);
    const digest = (await sha256(value + '\n' + plain)).slice(0, 32);
    if (read(BACKUP_MARK) === digest) return;
    backingUp = true;
    try {
      const iv = root.crypto.getRandomValues(new Uint8Array(12));
      const cipher = await subtle.encrypt({name: 'AES-GCM', iv}, await backupKey(value),
        new TextEncoder().encode(plain));
      const body = new Uint8Array(12 + cipher.byteLength);
      body.set(iv, 0);
      body.set(new Uint8Array(cipher), 12);
      const id = await sha256(value);
      const response = await timed(endpoint() + id + '/backup', {
        method: 'POST',
        headers: {'Authorization': 'Bearer ' + value, 'Content-Type': 'application/json'},
        body: JSON.stringify({data: b64u(body)}),
      }, 8000);
      if (response.ok) write(BACKUP_MARK, digest);
    } catch (_) {
      // Tried again on the next check.
    } finally {
      backingUp = false;
    }
  }

  function maintain() {
    keepCookie();
    backup();
  }

  let booted = false;
  function boot() {
    if (booted) return;
    booted = true;
    const script = document.createElement('script');
    script.src = 'flutter_bootstrap.js';
    script.async = true;
    document.body.appendChild(script);
  }

  const api = {
    // Called by the app after it changes the identity or the friends list.
    sync() { setTimeout(maintain, 0); },
    profile, merge,
    restored: false,
  };
  root.stoneProfile = api;

  // Restore must never hold the game back for long.
  const deadline = setTimeout(boot, 4500);
  (async () => {
    try {
      api.restored = await restore();
    } catch (_) {
      // Start with whatever this browser has.
    } finally {
      clearTimeout(deadline);
      boot();
    }
    setTimeout(maintain, 3000);
    setInterval(maintain, 60000);
    document.addEventListener('visibilitychange', () => {
      if (document.visibilityState === 'hidden') maintain();
    });
  })();
})(window);
