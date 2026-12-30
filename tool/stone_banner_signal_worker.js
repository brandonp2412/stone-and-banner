// Ephemeral WebRTC negotiation and live friend invitations. Game messages
// always use DataChannels. No accounts, readable contact lists, game state
// or SDP logs are kept here: a profile backup is encrypted in the browser
// with a key derived from the player's secret, and a profile handoff link is
// single-use and expires in minutes. Uses the existing Free Durable Object
// binding.
// The website moved to sb.dickhq.nz; the old GitHub Pages origin stays allowed
// while pages opened there before the move are still running.
const ALLOWED_ORIGINS = new Set(['https://sb.dickhq.nz', 'https://brandonp2412.github.io']);
const MAX_MESSAGE = 20000;
const SIGNAL_PROTOCOL = 2;
const ROOM_KEY = /^[a-f0-9]{32}$/;
const FRIEND_KEY = /^[a-f0-9]{64}$/;
// Invites for offline friends are held briefly and delivered on next connect.
const INVITE_TTL = 30 * 60000;
const MAX_PENDING = 5;
// A friend socket counts as live only while its heartbeat is recent.
const LIVE_SOCKET = 70000;
// Web Push subscriptions (installed web app). Only known push services are
// contacted so a stored endpoint cannot make this Worker call arbitrary hosts.
const MAX_PUSH_DEVICES = 4;
const PUSH_HOSTS = [/(^|\.)push\.apple\.com$/, /^fcm\.googleapis\.com$/,
  /(^|\.)push\.services\.mozilla\.com$/, /(^|\.)notify\.windows\.com$/,
  /^android\.googleapis\.com$/, /^jmt\d+\.google\.com$/];
const PUSH_LIMIT = 12, PUSH_WINDOW = 10 * 60000;
// Moving a profile to another browser or device (an in-app browser to the
// real browser, a phone to a computer): one use, then gone.
const HANDOFF_TTL = 30 * 60000;
const HANDOFF_KEY = /^[a-f0-9]{32}$/;
const MAX_PROFILE = 16000, MAX_BACKUP = 32000;

const enc = s => new TextEncoder().encode(s);
const b64u = bytes => btoa(String.fromCharCode(...new Uint8Array(bytes)))
  .replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const unb64u = s => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/') +
  '==='.slice((s.length + 3) % 4)), c => c.charCodeAt(0));
const concat = (...parts) => {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let offset = 0;
  for (const p of parts) { out.set(p, offset); offset += p.length; }
  return out;
};

function validSubscription(sub) {
  if (!sub || typeof sub.endpoint !== 'string' || sub.endpoint.length > 1000 ||
      typeof sub.keys?.p256dh !== 'string' || typeof sub.keys?.auth !== 'string') return false;
  let url;
  try { url = new URL(sub.endpoint); } catch (_) { return false; }
  if (url.protocol !== 'https:' || !PUSH_HOSTS.some(r => r.test(url.hostname))) return false;
  try {
    return unb64u(sub.keys.p256dh).length === 65 && unb64u(sub.keys.auth).length === 16;
  } catch (_) { return false; }
}

async function hkdf(salt, ikm, info, length) {
  const key = await crypto.subtle.importKey('raw', ikm, 'HKDF', false, ['deriveBits']);
  return new Uint8Array(await crypto.subtle.deriveBits(
    {name: 'HKDF', hash: 'SHA-256', salt, info}, key, length * 8));
}

// RFC 8291 message encryption with the aes128gcm content coding (RFC 8188).
export async function encryptPush(sub, payload, salt = crypto.getRandomValues(new Uint8Array(16))) {
  const uaPublic = unb64u(sub.keys.p256dh), auth = unb64u(sub.keys.auth);
  const local = await crypto.subtle.generateKey({name: 'ECDH', namedCurve: 'P-256'}, true, ['deriveBits']);
  const asPublic = new Uint8Array(await crypto.subtle.exportKey('raw', local.publicKey));
  const uaKey = await crypto.subtle.importKey('raw', uaPublic, {name: 'ECDH', namedCurve: 'P-256'}, false, []);
  const secret = new Uint8Array(await crypto.subtle.deriveBits({name: 'ECDH', public: uaKey}, local.privateKey, 256));
  const ikm = await hkdf(auth, secret, concat(enc('WebPush: info\0'), uaPublic, asPublic), 32);
  const cek = await hkdf(salt, ikm, enc('Content-Encoding: aes128gcm\0'), 16);
  const nonce = await hkdf(salt, ikm, enc('Content-Encoding: nonce\0'), 12);
  const key = await crypto.subtle.importKey('raw', cek, 'AES-GCM', false, ['encrypt']);
  const cipher = new Uint8Array(await crypto.subtle.encrypt({name: 'AES-GCM', iv: nonce}, key,
    concat(payload, new Uint8Array([2]))));
  const header = new Uint8Array(21);
  header.set(salt, 0);
  new DataView(header.buffer).setUint32(16, 4096);
  header[20] = asPublic.length;
  return concat(header, asPublic, cipher);
}

async function vapidHeader(env, endpoint) {
  const pub = unb64u(env.VAPID_PUBLIC_KEY);
  const key = await crypto.subtle.importKey('jwk', {
    kty: 'EC', crv: 'P-256', x: b64u(pub.slice(1, 33)), y: b64u(pub.slice(33, 65)),
    d: env.VAPID_PRIVATE_KEY, ext: true,
  }, {name: 'ECDSA', namedCurve: 'P-256'}, false, ['sign']);
  const body = b64u(enc(JSON.stringify({typ: 'JWT', alg: 'ES256'}))) + '.' +
    b64u(enc(JSON.stringify({aud: new URL(endpoint).origin,
      exp: Math.floor(Date.now() / 1000) + 12 * 3600, sub: 'https://sb.dickhq.nz/'})));
  const signature = await crypto.subtle.sign({name: 'ECDSA', hash: 'SHA-256'}, key, enc(body));
  return `vapid t=${body}.${b64u(signature)}, k=${env.VAPID_PUBLIC_KEY}`;
}

async function friendId(secret) {
  if (typeof secret !== 'string' || !FRIEND_KEY.test(secret)) return null;
  const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(secret));
  return [...new Uint8Array(hash)].map(x => x.toString(16).padStart(2, '0')).join('');
}

async function readJson(request, limit) {
  const raw = await request.text();
  if (raw.length > limit) throw new RangeError('Payload too large');
  return JSON.parse(raw);
}

function validProfile(profile) {
  if (!profile || typeof profile !== 'object' || Array.isArray(profile)) return false;
  if (profile.name != null && (typeof profile.name !== 'string' || profile.name.length > 32)) return false;
  for (const list of [profile.contacts, profile.recent]) {
    if (list == null) continue;
    if (!Array.isArray(list) || list.length > 200 ||
        list.some(c => !c || !FRIEND_KEY.test(c.id) || typeof c.name !== 'string' || c.name.length > 32))
      return false;
  }
  return true;
}

async function friends(request, env, url) {
  const match = /^\/friends\/([a-f0-9]{64})(\/invite|\/presence|\/push|\/handoff|\/backup|\/restore)?$/.exec(url.pathname);
  const handoff = /^\/friends\/handoff\/([a-f0-9]{32})$/.exec(url.pathname);
  const vapid = url.pathname === '/friends/vapid';
  if (!match && !vapid && !handoff) return fail('Not found', 404);
  const origin = request.headers.get('Origin');
  if (origin && !ALLOWED_ORIGINS.has(origin) &&
      !/^http:\/\/(?:localhost|127\.0\.0\.1)(?::\d+)?$/.test(origin)) return fail('Origin not allowed', 403);
  const headers = {
    'Access-Control-Allow-Origin': origin || '*',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Authorization, Content-Type',
    'Cache-Control': 'no-store',
    'Content-Type': 'application/json',
  };
  const reply = (body, status = 200) => new Response(JSON.stringify(body), {status, headers});
  if (request.method === 'OPTIONS') return new Response(null, {status: 204, headers});
  if (vapid) {
    if (!env.VAPID_PUBLIC_KEY || !env.VAPID_PRIVATE_KEY) return reply({error:'Notifications unavailable'}, 503);
    return reply({key: env.VAPID_PUBLIC_KEY});
  }
  if (handoff) {
    // GET shows whose profile this is, so the player can confirm it is
    // theirs; POST takes it, once.
    if (request.method !== 'GET' && request.method !== 'POST') return reply({error:'Method not allowed'}, 405);
    const box = env.SIGNAL_ROOMS.get(env.SIGNAL_ROOMS.idFromName('handoff:' + handoff[1]));
    const response = await box.fetch(new Request(
      'https://internal/handoff/' + (request.method === 'GET' ? 'peek' : 'claim'), {method:'POST'}));
    return new Response(response.body, {status:response.status, headers});
  }
  const target = env.SIGNAL_ROOMS.get(env.SIGNAL_ROOMS.idFromName('friend:' + match[1]));
  if (!match[2]) {
    if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket') return reply({error:'Expected websocket'}, 426);
    return target.fetch(request);
  }
  if (request.method !== 'POST') return reply({error:'Method not allowed'}, 405);
  const secret = request.headers.get('Authorization')?.replace(/^Bearer /, '');
  const from = await friendId(secret);
  if (match[2] === '/push') {
    if (from !== match[1]) return reply({error:'Invalid identity'}, 403);
    let payload;
    try {
      const raw = await request.text();
      if (raw.length > 3000) return reply({error:'Payload too large'}, 413);
      payload = JSON.parse(raw);
    } catch (_) { return reply({error:'Invalid request'}, 400); }
    if (payload?.remove === true && typeof payload.endpoint === 'string') {
      const response = await target.fetch(new Request('https://internal/friends/push', {
        method:'POST', body:JSON.stringify({remove:payload.endpoint})}));
      return new Response(response.body, {status:response.status, headers});
    }
    if (!validSubscription(payload?.subscription)) return reply({error:'Invalid subscription'}, 400);
    const {endpoint, keys} = payload.subscription;
    const response = await target.fetch(new Request('https://internal/friends/push', {
      method:'POST', body:JSON.stringify({add:{endpoint, keys:{p256dh:keys.p256dh, auth:keys.auth}}})}));
    return new Response(response.body, {status:response.status, headers});
  }
  if (match[2] === '/handoff' || match[2] === '/backup' || match[2] === '/restore') {
    if (from !== match[1]) return reply({error:'Invalid identity'}, 403);
    let payload;
    try {
      payload = await readJson(request, match[2] === '/backup' ? MAX_BACKUP : MAX_PROFILE);
    } catch (error) {
      return reply({error: error instanceof RangeError ? 'Payload too large' : 'Invalid request'},
        error instanceof RangeError ? 413 : 400);
    }
    if (match[2] === '/restore') {
      const response = await target.fetch(new Request('https://internal/friends/restore', {method:'POST'}));
      return new Response(response.body, {status:response.status, headers});
    }
    if (match[2] === '/backup') {
      // Ciphertext only: the key never leaves the player's browser.
      if (typeof payload?.data !== 'string' || !/^[A-Za-z0-9_-]{24,}$/.test(payload.data))
        return reply({error:'Invalid backup'}, 400);
      const response = await target.fetch(new Request('https://internal/friends/backup', {
        method:'POST', body:JSON.stringify({data:payload.data})}));
      return new Response(response.body, {status:response.status, headers});
    }
    if (!validProfile(payload?.profile)) return reply({error:'Invalid profile'}, 400);
    const token = [...crypto.getRandomValues(new Uint8Array(16))]
      .map(x => x.toString(16).padStart(2, '0')).join('');
    const box = env.SIGNAL_ROOMS.get(env.SIGNAL_ROOMS.idFromName('handoff:' + token));
    const response = await box.fetch(new Request('https://internal/handoff/put', {
      method:'POST', body:JSON.stringify({id:from, secret, profile:payload.profile})}));
    if (!response.ok) return reply({error:'Could not create link'}, 503);
    return reply({token, expires:Date.now() + HANDOFF_TTL});
  }
  if (match[2] === '/presence') {
    if (from !== match[1]) return reply({error:'Invalid identity'}, 403);
    let ids;
    try {
      const raw = await request.text();
      if (raw.length > 4000) return reply({error:'Payload too large'}, 413);
      ids = JSON.parse(raw).ids;
    } catch (_) { return reply({error:'Invalid request'}, 400); }
    if (!Array.isArray(ids) || ids.length > 25 ||
        ids.some(id => typeof id !== 'string' || !FRIEND_KEY.test(id) || id === from))
      return reply({error:'Invalid friend ids'}, 400);
    const entries = await Promise.all([...new Set(ids)].map(async id => {
      try {
        const friend = env.SIGNAL_ROOMS.get(env.SIGNAL_ROOMS.idFromName('friend:' + id));
        const response = await friend.fetch(new Request('https://internal/friends/presence'));
        if (!response.ok) return [id, null];
        const result = await response.json();
        return [id, typeof result.online === 'boolean' ? result.online : null];
      } catch (_) { return [id, null]; }
    }));
    return reply({presence:Object.fromEntries(entries)});
  }
  if (!from || from === match[1]) return reply({error:'Invalid sender'}, 403);
  let payload;
  try {
    const raw = await request.text();
    if (raw.length > 512) return reply({error:'Payload too large'}, 413);
    payload = JSON.parse(raw);
  } catch (_) { return reply({error:'Invalid request'}, 400); }
  if (!payload || !ROOM_KEY.test(payload.roomKey) || typeof payload.name !== 'string' ||
      !payload.name.trim() || payload.name.length > 32) return reply({error:'Invalid invitation'}, 400);
  const response = await target.fetch(new Request('https://internal/friends/deliver', {
    method:'POST', body:JSON.stringify({op:'invite', from, name:payload.name.trim(),
      roomKey:payload.roomKey, expires:Date.now() + 120000}),
  }));
  return new Response(response.body, {status:response.status, headers});
}

function fail(message, status = 400) {
  return new Response(JSON.stringify({error: message}), {
    status, headers: {'Content-Type': 'application/json', 'Cache-Control': 'no-store'},
  });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname.startsWith('/friends/')) return friends(request, env, url);
    const match = /^\/signal\/([a-f0-9]{32})$/.exec(url.pathname);
    const status = /^\/signal\/status\/([a-f0-9]{32})$/.exec(url.pathname);
    if ((!match && !status) || !ROOM_KEY.test((match || status)[1]))
      return fail('Not found', 404);
    // Browsers must be able to probe the Worker after an opaque WebSocket
    // handshake failure. No room keys, SDP or addresses appear in diagnostics.
    const origin = request.headers.get('Origin');
    const allowed = !origin || ALLOWED_ORIGINS.has(origin) ||
      /^http:\/\/(?:localhost|127\.0\.0\.1)(?::\d+)?$/.test(origin);
    const cors = {
      'Access-Control-Allow-Origin': allowed ? (origin || '*') : 'null',
      'Access-Control-Expose-Headers': 'CF-Ray',
      'Cache-Control': 'no-store',
    };
    if (status) {
      if (!allowed) return fail('Origin not allowed', 403);
      if (request.method !== 'GET') return fail('Method not allowed', 405);
      const instance = env.SIGNAL_ROOMS.get(env.SIGNAL_ROOMS.idFromName(status[1]));
      const response = await instance.fetch(request);
      return new Response(response.body, {
        status: response.status, headers: {...cors, 'Content-Type': 'application/json'},
      });
    }
    if (!allowed) return fail('Origin not allowed', 403);
    if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket')
      return fail('Expected websocket', 426);
    const role = url.searchParams.get('role');
    if (role !== 'host' && role !== 'guest') return fail('Invalid role');
    const instance = env.SIGNAL_ROOMS.get(env.SIGNAL_ROOMS.idFromName(match[1]));
    return instance.fetch(request);
  },
};

export class SignalRoom {
  constructor(state, env) { this.state = state; this.env = env || {}; }

  _liveFriends() {
    const cutoff = Date.now() - LIVE_SOCKET;
    return this.state.getWebSockets('friend').filter(ws => {
      const info = ws.deserializeAttachment();
      return info?.authenticated && (info.lastSeen ?? 0) > cutoff;
    });
  }

  async _push(msg) {
    const env = this.env;
    if (!env.VAPID_PUBLIC_KEY || !env.VAPID_PRIVATE_KEY) return 0;
    const subs = (await this.state.storage.get('push')) || [];
    if (!subs.length) return 0;
    const now = Date.now();
    const log = ((await this.state.storage.get('pushLog')) || []).filter(t => t > now - PUSH_WINDOW);
    if (log.length >= PUSH_LIMIT) return 0;
    await this.state.storage.put('pushLog', [...log, now]);
    const payload = enc(JSON.stringify({type:'invite', name:msg.name, roomKey:msg.roomKey,
      expires:msg.expires}));
    const gone = new Set();
    let sent = 0;
    await Promise.all(subs.map(async sub => {
      try {
        const response = await fetch(sub.endpoint, {method:'POST', headers:{
          Authorization: await vapidHeader(env, sub.endpoint),
          'Content-Encoding': 'aes128gcm', 'Content-Type': 'application/octet-stream',
          TTL: String(Math.floor(INVITE_TTL / 1000)), Urgency: 'high',
          Topic: msg.roomKey.slice(0, 32),
        }, body: await encryptPush(sub, payload)});
        if (response.status === 404 || response.status === 410) gone.add(sub.endpoint);
        else if (response.ok) sent++;
      } catch (_) { /* Push service unavailable. */ }
    }));
    if (gone.size) {
      await this.state.storage.put('push', subs.filter(s => !gone.has(s.endpoint)));
    }
    return sent;
  }

  async alarm() {
    // Only handoff boxes set alarms: an unclaimed profile link expires.
    await this.state.storage.delete('handoff');
  }

  async fetch(request) {
    const path = new URL(request.url).pathname;
    if (path === '/handoff/put') {
      const {id, secret, profile} = await request.json();
      const expires = Date.now() + HANDOFF_TTL;
      await this.state.storage.put('handoff', {id, secret, profile, expires});
      await this.state.storage.setAlarm(expires);
      return Response.json({ok:true});
    }
    if (path === '/handoff/peek' || path === '/handoff/claim') {
      const box = await this.state.storage.get('handoff');
      if (!box || box.expires <= Date.now()) {
        if (box) await this.state.storage.delete('handoff');
        return Response.json({error:'This link has expired or was already used.'}, {status:404});
      }
      if (path === '/handoff/peek') {
        return Response.json({id:box.id, name:box.profile?.name ?? null,
          friends:box.profile?.contacts?.length ?? 0, expires:box.expires});
      }
      await this.state.storage.delete('handoff');
      await this.state.storage.deleteAlarm();
      return Response.json({id:box.id, secret:box.secret, profile:box.profile});
    }
    if (path === '/friends/backup') {
      const {data} = await request.json();
      await this.state.storage.put('backup', {data, saved:Date.now()});
      return Response.json({ok:true});
    }
    if (path === '/friends/restore') {
      const backup = await this.state.storage.get('backup');
      return backup ? Response.json({data:backup.data, saved:backup.saved})
        : Response.json({error:'No backup'}, {status:404});
    }
    if (path === '/friends/presence') {
      const online = this.state.getWebSockets('friend').some(ws => {
        const info = ws.deserializeAttachment();
        return ws.readyState === 1 && info?.authenticated &&
          info.lastSeen > Date.now() - 150000;
      });
      return Response.json({online});
    }
    if (path === '/friends/push') {
      const body = await request.json();
      let subs = (await this.state.storage.get('push')) || [];
      if (body.remove) subs = subs.filter(s => s.endpoint !== body.remove);
      if (body.add) {
        subs = subs.filter(s => s.endpoint !== body.add.endpoint);
        subs.push({...body.add, added: Date.now()});
        subs = subs.slice(-MAX_PUSH_DEVICES);
      }
      await this.state.storage.put('push', subs);
      return Response.json({devices: subs.length});
    }
    if (path === '/friends/deliver') {
      const msg = await request.json();
      let delivered = 0, visible = 0, limited = false;
      for (const ws of this._liveFriends()) {
        const info = ws.deserializeAttachment();
        const recent = (info.recent || []).filter(t => t > Date.now() - 60000);
        if (recent.length >= 5) { limited = true; continue; }
        try {
          ws.send(JSON.stringify(msg));
          ws.serializeAttachment({...info, recent:[...recent, Date.now()]});
          delivered++;
          if (info.visible !== false) visible++;
        } catch (_) {}
      }
      if (!visible && !limited && msg.op === 'invite') {
        // Nobody is looking at the app: keep it for the next sign-in and
        // notify installed web apps that subscribed to invitations.
        const now = Date.now();
        const pending = ((await this.state.storage.get('pending')) || [])
          .filter(i => i.expires > now &&
            !(i.from === msg.from && i.roomKey === msg.roomKey));
        const queued = {...msg, expires: now + INVITE_TTL};
        pending.push(queued);
        await this.state.storage.put('pending', pending.slice(-MAX_PENDING));
        const notified = await this._push(queued);
        return new Response(JSON.stringify({delivered:delivered > 0, queued:true, notified:notified > 0}),
          {status: 202});
      }
      return new Response(JSON.stringify({delivered:delivered > 0}),
        {status: delivered ? 200 : limited ? 429 : 409});
    }
    if (path.startsWith('/friends/')) {
      const id = path.split('/')[2];
      const pair = new WebSocketPair();
      const client = pair[0], server = pair[1];
      this.state.acceptWebSocket(server, ['friend']);
      server.serializeAttachment({role:'friend', id, authenticated:false});
      return new Response(null, {status:101, webSocket:client});
    }
    if (request.method === 'GET' &&
        new URL(request.url).pathname.includes('/signal/status/')) {
      const hosts = this._hosts();
      const guestCount = this.state.getWebSockets('guest').length;
      const hostReady = hosts.some(h => h.deserializeAttachment()?.ready === true);
      return new Response(JSON.stringify({
        protocol: SIGNAL_PROTOCOL,
        state: hostReady ? 'host_ready' : hosts.length ? 'host_connecting' : 'host_absent',
        hostSocketCount: hosts.length,
        pendingGuests: guestCount,
        serverTimeUtc: new Date().toISOString(),
      }), {headers: {'Content-Type': 'application/json', 'Cache-Control': 'no-store'}});
    }
    const params = new URL(request.url).searchParams;
    const role = params.get('role');
    const session = /^[a-f0-9]{32}$/.test(params.get('session') ?? '')
      ? params.get('session') : null;
    if (role === 'host' && session) {
      // A suspended phone leaves a dead socket that still looks open here. The
      // same host may replace it. Guests know the room key but never the
      // session, so they cannot take the room over.
      for (const old of this._hosts()) {
        const state = old.deserializeAttachment();
        if (state.session !== session) continue;
        old.serializeAttachment({...state, role: 'replaced', ready: false});
        try { old.close(1000, 'Replaced by the same host'); } catch (_) { /* already closed */ }
      }
    }
    const activeHosts = this._hosts();
    const guestCount = this.state.getWebSockets('guest').length;
    // Upgrade first: browsers hide 404/409 WebSocket bodies.
    const rejection = role === 'host' && activeHosts.length
      ? {code: 'host_busy', message: 'This host is already connected.'}
      : role === 'guest' && guestCount >= 5
      ? {code: 'room_full', message: 'This room has reached its guest limit.'}
      : null;
    const pair = new WebSocketPair();
    const client = pair[0], server = pair[1];
    const peer = role === 'guest' ? crypto.randomUUID() : null;
    this.state.acceptWebSocket(server, [rejection ? 'rejected' : role]);
    server.serializeAttachment({
      role: rejection ? 'rejected' : role, peer,
      ...(role === 'host' && !rejection ? {ready: false, session} : {}),
    });
    if (role === 'host' && !rejection) {
      // Older Android/web builds do not send host_ready. Give modern clients
      // time to initialize and then allow legacy hosts to receive guests.
      setTimeout(() => {
        try {
          const state = server.deserializeAttachment();
          if (state?.role === 'host' && !state.ready) {
            server.serializeAttachment({...state, ready: true, legacyReady: true});
            this._announceHost(server);
          }
        } catch (_) { /* Legacy host disconnected during grace period */ }
      }, 1500);
    }
    if (rejection) {
      server.send(JSON.stringify({op: 'error', ...rejection}));
      server.close(1000, 'Join rejected');
      return new Response(null, {status: 101, webSocket: client});
    }
    server.send(JSON.stringify({op: 'ready', protocol: SIGNAL_PROTOCOL, ...(peer ? {peer} : {})}));
    if (role === 'guest') {
      const readyHosts = activeHosts.filter(h => h.deserializeAttachment()?.ready);
      if (!readyHosts.length) {
        this._send(server, {op: 'waiting', code: 'host_offline',
          message: 'Waiting for the host to reopen this room…'});
      } else {
        for (const host of readyHosts) this._send(host, {op: 'join', peer});
      }
    }
    return new Response(null, {status: 101, webSocket: client});
  }

  // Replaced sockets keep their 'host' tag until they finish closing.
  _hosts() {
    return this.state.getWebSockets('host')
      .filter(ws => ws.deserializeAttachment()?.role === 'host');
  }

  _host() { return this._hosts()[0]; }

  _announceHost(host) {
    for (const guest of this.state.getWebSockets('guest')) {
      const attachment = guest.deserializeAttachment();
      if (attachment?.peer && !attachment.paired) {
        this._send(guest, {op: 'host_online'});
        this._send(host, {op: 'join', peer: attachment.peer});
      }
    }
  }

  _guest(peer) {
    return this.state.getWebSockets('guest')
      .find(ws => ws.deserializeAttachment()?.peer === peer);
  }

  _send(ws, message) {
    if (ws) {
      try { ws.send(JSON.stringify(message)); } catch (_) { /* disconnected */ }
    }
  }

  async webSocketMessage(ws, data) {
    if (typeof data !== 'string' || data.length > MAX_MESSAGE) {
      this._send(ws, {op:'error', message:'Signalling payload too large'});
      return;
    }
    let msg;
    try { msg = JSON.parse(data); } catch (_) { return; }
    const identity = ws.deserializeAttachment();
    if (!identity) return;
    if (identity.role === 'friend') {
      if (!identity.authenticated) {
        if (msg.op !== 'auth' || await friendId(msg.secret) !== identity.id) {
          ws.close(1008, 'Invalid identity'); return;
        }
        ws.serializeAttachment({...identity, authenticated:true, lastSeen:Date.now()});
        this._send(ws, {op:'ready'});
        const now = Date.now();
        const pending = (await this.state.storage.get('pending')) || [];
        if (pending.length) {
          await this.state.storage.delete('pending');
          for (const invite of pending) if (invite.expires > now) this._send(ws, invite);
        }
      } else if (msg.op === 'ping') {
        ws.serializeAttachment({...identity, lastSeen:Date.now()});
        this._send(ws, {op:'pong'});
      } else if (msg.op === 'visibility' && typeof msg.visible === 'boolean') {
        ws.serializeAttachment({...identity, visible:msg.visible, lastSeen:Date.now()});
        if (msg.visible) {
          // Coming back to the app collects invitations that were queued
          // while it was hidden.
          const now = Date.now();
          const pending = (await this.state.storage.get('pending')) || [];
          if (pending.length) {
            await this.state.storage.delete('pending');
            for (const invite of pending) if (invite.expires > now) this._send(ws, invite);
          }
        }
      }
      return;
    }
    if (msg.op === 'ping') {
      this._send(ws, {op: 'pong'});
      return;
    }
    if (identity.role === 'host' && msg.op === 'host_ready') {
      ws.serializeAttachment({...identity, ready: true});
      // Do not dispatch pending guests until the host has installed callbacks.
      this._announceHost(ws);
      return;
    }
    if (identity.role === 'host') {
      if (!['offer', 'reject'].includes(msg.op) || typeof msg.peer !== 'string') return;
      if (msg.op === 'offer' &&
          (typeof msg.sdp !== 'string' || msg.sdp.length > 18000 ||
           typeof msg.room !== 'string' || !/^[a-fA-F0-9]{8}$/.test(msg.room))) return;
      this._send(this._guest(msg.peer),
        msg.op === 'offer' ? {op:'offer', peer:msg.peer, room:msg.room, sdp:msg.sdp}
                           : {op:'error', message:'Room has no available player seats'});
    } else if (identity.role === 'guest' && msg.op === 'answer' &&
               typeof msg.sdp === 'string' && msg.sdp.length <= 18000) {
      // Peer identity comes from the socket attachment, not a client claim.
      ws.serializeAttachment({...identity, paired: true});
      this._send(this._host(), {op:'answer', peer:identity.peer, sdp:msg.sdp});
    }
  }

  webSocketClose(ws) { this._closed(ws); }
  webSocketError(ws) { this._closed(ws); }

  _closed(ws) {
    const identity = ws.deserializeAttachment();
    if (!identity) return;
    if (identity.role === 'host') {
      // Keep pending guest connections alive while the host reconnects.
      for (const guest of this.state.getWebSockets('guest')) {
        this._send(guest, {op: 'waiting', code: 'host_offline',
          message: 'Host disconnected. Waiting for reconnection…'});
      }
    } else if (identity.role === 'guest') {
      this._send(this._host(), {op: 'left', peer: identity.peer});
    }
  }
}
