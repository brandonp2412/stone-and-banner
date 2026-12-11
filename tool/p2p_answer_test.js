// node --test tool/p2p_answer_test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');

const bridgeSource = fs.readFileSync(path.join(__dirname, '../web/p2p.js'), 'utf8');

function makeBrowser(bus, local = new Map(), session = new Map(), navigationType = "navigate") {
  const listeners = new Map();
  const location = {
    origin: 'https://brandonp2412.github.io',
    hash: '',
    href: 'https://brandonp2412.github.io/stone-and-banner/',
    pathname: '/stone-and-banner/',
    search: '',
  };
  const history = {
    state: {},
    replaced: [],
    pushed: [],
    pushState(state, _title, url) {
      this.state = state; this.pushed.push(url); location.href = url;
    },
    replaceState(_state, _title, url) {
      this.replaced.push(url);
      location.hash = '';
      location.href = 'https://brandonp2412.github.io' + url;
    },
  };
  class Channel {
    constructor(name) {
      this.name = name;
      this.callbacks = [];
      bus.add(this);
    }
    addEventListener(event, handler) {
      assert.equal(event, 'message');
      this.callbacks.push(handler);
    }
    postMessage(message) {
      for (const other of bus) {
        if (other !== this && other.name === this.name) {
          for (const handler of other.callbacks) handler({data: message});
        }
      }
    }
  }
  const browser = {
    addEventListener(type, handler) { listeners.set(type, handler); },
  };
  let nextTimer = 0;
  const intervals = new Map();
  const context = {
    window: browser, location, history, BroadcastChannel: Channel,
    performance: {getEntriesByType: () => [{type: navigationType}]},
    crypto: {randomUUID: () => 'receipt-' + Math.random()},
    sessionStorage: {getItem: k => session.get(k) ?? null, setItem: (k,v) => session.set(k,v), removeItem: k => session.delete(k)},
    localStorage: {getItem: k => local.get(k) ?? null, setItem: (k,v) => local.set(k,v), removeItem: k => local.delete(k)},
    atob, btoa, setTimeout, clearTimeout,
    setInterval(fn) {const id = ++nextTimer; intervals.set(id, fn); return id;},
    clearInterval(id) { intervals.delete(id); },
  };
  vm.runInNewContext(bridgeSource, context);
  return {api: browser.stoneP2p, location, history, listeners, intervals};
}

test('two tabs require a real host acknowledgement before reporting success', async () => {
  const bus = new Set();
  const host = makeBrowser(bus);
  const replyTab = makeBrowser(bus);
  const answer = 'https://brandonp2412.github.io/stone-and-banner/#p2p=abc';
  const received = [];
  host.api.onAnswer((link, receiptId) => {
    received.push(link);
    host.api.acknowledgeAnswer(receiptId, true);
  });
  const accepted = await replyTab.api.forwardAnswer(answer);
  assert.equal(accepted, true);
  assert.deepEqual(received, [answer]);
  assert.equal(replyTab.intervals.size, 0);
});

test('an unrelated response tab is not falsely marked delivered', async () => {
  const bus = new Set();
  const guest = makeBrowser(bus);
  const response = guest.api.forwardAnswer('https://example.test/#p2p=abc');
  assert.equal(guest.intervals.size, 1);
  for (let i = 0; i < 60; i++) {
    const timer = [...guest.intervals.values()][0];
    if (timer) timer();
  }
  assert.equal(await response, false);
  assert.equal(guest.intervals.size, 0);
});

test('a response opened in the original host tab does not destroy it', () => {
  const bus = new Set();
  const host = makeBrowser(bus);
  const received = [];
  host.api.setHosting(true);
  host.api.onAnswer((link, receiptId) => {
    received.push({link, receiptId});
    host.api.acknowledgeAnswer(receiptId, true);
  });
  const encoded = Buffer.from(JSON.stringify({type: 'answer'})).toString('base64url');
  const reply = 'https://brandonp2412.github.io/stone-and-banner/#p2p=' + encoded;
  host.location.href = reply;
  host.location.hash = '#p2p=' + encoded;
  let stopped = false;
  host.listeners.get('hashchange')({stopImmediatePropagation() {stopped = true;}});
  assert.equal(received.length, 1);
  assert.equal(received[0].link, reply);
  assert.match(received[0].receiptId, /^receipt-/);
  assert.equal(stopped, true, 'prevent Flutter hash routing from replacing the host');
  assert.deepEqual(host.history.replaced, ['/stone-and-banner/']);
  assert.equal(host.location.hash, '');
  assert.equal(host.intervals.size, 0, 'host must stop retries once accepted');
});


test('leaving preserves room credential without auto-resuming; same browser can reclaim it', () => {
  const bus = new Set(), local = new Map(), session = new Map();
  const key = 'a'.repeat(32), token = 'b'.repeat(64);
  const guest = makeBrowser(bus, local, session);
  guest.api.rememberGuestSession(key, 'Guest', token);
  guest.api.clearGuestSession();
  assert.equal(guest.api.initialLink(), null);
  assert.equal(JSON.parse(guest.api.guestSession()), null);
  assert.deepEqual(JSON.parse(guest.api.guestSession(key)), {key, name:'Guest', token});
  const reopened = makeBrowser(bus, local);
  assert.equal(reopened.api.initialLink(), null);
  assert.equal(JSON.parse(reopened.api.guestSession(key)).token, token);
  assert.equal(JSON.parse(reopened.api.guestSession('c'.repeat(32))), null);
  assert.equal(JSON.parse(makeBrowser(bus).api.guestSession(key)), null);
});

test('legacy active token is retained when leaving after upgrade', () => {
  const key = 'c'.repeat(32), token = 'd'.repeat(64);
  const session = new Map([['stone-banner-guest-session-v1', JSON.stringify({key, name:'Guest', token})]]);
  const guest = makeBrowser(new Set(), new Map(), session);
  assert.match(guest.api.initialLink(), /#p2p=/);
  guest.api.clearGuestSession();
  assert.equal(JSON.parse(guest.api.guestSession(key)).token, token);
});

test('a new tab can offer the saved seat without automatically taking it over', () => {
  const bus = new Set(), local = new Map();
  const key = 'a'.repeat(32), token = 'b'.repeat(64);
  const guest = makeBrowser(bus, local);
  guest.api.rememberGuestSession(key, 'Guest', token);
  const reopened = makeBrowser(bus, local);
  assert.equal(reopened.api.initialLink(), null);
  assert.deepEqual(JSON.parse(reopened.api.recoverableGuest()), {key, name:'Guest', token});
  reopened.api.clearGuestSession(key);
  assert.equal(JSON.parse(makeBrowser(bus, local).api.recoverableGuest()), null);
  assert.equal(JSON.parse(reopened.api.guestSession(key)).token, token);
});

test('beforeunload prompts only while a match is active', () => {
  const guest = makeBrowser(new Set());
  let prompted = 0;
  const unload = () => guest.listeners.get('beforeunload')({
    preventDefault() { prompted++; },
  });
  unload();
  assert.equal(prompted, 0);
  guest.api.trackActiveMatch(true);
  unload();
  assert.equal(prompted, 1);
  guest.api.trackActiveMatch(false);
  unload();
  assert.equal(prompted, 1);
});


test('reloading after iOS discards tab storage restores the durable room', () => {
  const bus = new Set(), local = new Map();
  const key = 'a'.repeat(32), token = 'b'.repeat(64);
  const guest = makeBrowser(bus, local);
  guest.api.rememberGuestSession(key, 'Tyla', token);
  const restored = makeBrowser(bus, local, new Map(), 'reload');
  const link = restored.api.initialLink();
  assert.ok(link);
  assert.deepEqual(JSON.parse(Buffer.from(link.split('#p2p=')[1], 'base64url')), {v:2,type:'room',key});
  assert.equal(JSON.parse(restored.api.guestSession(key)).token, token);
  restored.api.clearGuestSession(key);
  assert.equal(makeBrowser(bus, local, new Map(), 'reload').api.initialLink(), null);
});


test('browser back while in a multiplayer room requests confirmation and preserves its history entry', () => {
  const guest = makeBrowser(new Set());
  let prompts = 0, stopped = 0;
  guest.api.setRoomBackHandler(() => prompts++);
  assert.equal(guest.history.pushed.length, 1);
  const back = () => guest.listeners.get('popstate')({stopImmediatePropagation() { stopped++; }});
  back(); back();
  assert.equal(prompts, 2);
  assert.equal(stopped, 2);
  assert.equal(guest.history.pushed.length, 3);
  guest.api.setRoomBackHandler(null);
  back();
  assert.equal(prompts, 2);
  assert.equal(stopped, 2);
});

test('auto-joined Safari room rearms history on the first genuine tap release', () => {
  const guest = makeBrowser(new Set());
  let prompts = 0;
  guest.api.setRoomBackHandler(() => prompts++);
  assert.equal(guest.history.pushed.length, 1);
  guest.listeners.get('touchend')({isTrusted:false});
  assert.equal(guest.history.pushed.length, 1);
  guest.listeners.get('touchend')({isTrusted:true});
  assert.equal(guest.history.pushed.length, 2);
  guest.listeners.get('click')({isTrusted:true});
  assert.equal(guest.history.pushed.length, 2);
  guest.listeners.get('popstate')({stopImmediatePropagation(){}});
  assert.equal(prompts, 1);
  guest.api.setRoomBackHandler(null);
  guest.listeners.get('touchend')({isTrusted:true});
  assert.equal(guest.history.pushed.length, 3);
});

test('dismissing an unjoined invitation stops Multiplayer reopening it but keeps the seat', () => {
  const key = 'e'.repeat(32), token = 'f'.repeat(64);
  const session = new Map([['stone-banner-guest-session-v1', JSON.stringify({key, name:'Guest', token})]]);
  const guest = makeBrowser(new Set(), new Map(), session);
  assert.match(guest.api.initialLink(), /#p2p=/);
  guest.api.dismissInitialLink();
  assert.equal(guest.api.initialLink(), null);
  assert.equal(JSON.parse(guest.api.guestSession(key)).token, token);
});
