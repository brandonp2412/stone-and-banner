// Ephemeral WebRTC negotiation and live friend invitations. Game messages
// always use DataChannels. No accounts, persistent contact lists, game state
// or SDP logs are kept here. Uses the existing Free Durable Object binding.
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

async function friendId(secret) {
  if (typeof secret !== 'string' || !FRIEND_KEY.test(secret)) return null;
  const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(secret));
  return [...new Uint8Array(hash)].map(x => x.toString(16).padStart(2, '0')).join('');
}

async function friends(request, env, url) {
  const match = /^\/friends\/([a-f0-9]{64})(\/invite|\/presence)?$/.exec(url.pathname);
  if (!match) return fail('Not found', 404);
  const origin = request.headers.get('Origin');
  if (origin && !ALLOWED_ORIGINS.has(origin) &&
      !/^http:\/\/(?:localhost|127\.0\.0\.1)(?::\d+)?$/.test(origin)) return fail('Origin not allowed', 403);
  const headers = {
    'Access-Control-Allow-Origin': origin || '*',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Authorization, Content-Type',
    'Cache-Control': 'no-store',
    'Content-Type': 'application/json',
  };
  const reply = (body, status = 200) => new Response(JSON.stringify(body), {status, headers});
  if (request.method === 'OPTIONS') return new Response(null, {status: 204, headers});
  const target = env.SIGNAL_ROOMS.get(env.SIGNAL_ROOMS.idFromName('friend:' + match[1]));
  if (!match[2]) {
    if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket') return reply({error:'Expected websocket'}, 426);
    return target.fetch(request);
  }
  if (request.method !== 'POST') return reply({error:'Method not allowed'}, 405);
  const secret = request.headers.get('Authorization')?.replace(/^Bearer /, '');
  const from = await friendId(secret);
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
  constructor(state) { this.state = state; }

  async fetch(request) {
    const path = new URL(request.url).pathname;
    if (path === '/friends/presence') {
      const online = this.state.getWebSockets('friend').some(ws => {
        const info = ws.deserializeAttachment();
        return ws.readyState === 1 && info?.authenticated &&
          info.lastSeen > Date.now() - 150000;
      });
      return Response.json({online});
    }
    if (path === '/friends/deliver') {
      const msg = await request.json();
      let delivered = 0, limited = false;
      for (const ws of this.state.getWebSockets('friend')) {
        const info = ws.deserializeAttachment();
        if (!info?.authenticated) continue;
        const recent = (info.recent || []).filter(t => t > Date.now() - 60000);
        if (recent.length >= 5) { limited = true; continue; }
        try {
          ws.send(JSON.stringify(msg));
          ws.serializeAttachment({...info, recent:[...recent, Date.now()]});
          delivered++;
        } catch (_) {}
      }
      if (!delivered && !limited && msg.op === 'invite') {
        // Nobody is connected: queue it for the recipient's next sign-in.
        const now = Date.now();
        const pending = ((await this.state.storage.get('pending')) || [])
          .filter(i => i.expires > now &&
            !(i.from === msg.from && i.roomKey === msg.roomKey));
        pending.push({...msg, expires: now + INVITE_TTL});
        await this.state.storage.put('pending', pending.slice(-MAX_PENDING));
        return new Response(JSON.stringify({delivered:false, queued:true}), {status: 202});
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
      const hosts = this.state.getWebSockets('host');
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
    const role = new URL(request.url).searchParams.get('role');
    const activeHosts = this.state.getWebSockets('host');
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
      ...(role === 'host' && !rejection ? {ready: false} : {}),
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

  _host() { return this.state.getWebSockets('host')[0]; }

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
