// node --test tool/iab_banner_test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const banner = require('../web/iab_banner.js');

const UA = {
  messengerAndroid: 'Mozilla/5.0 (Linux; Android 14; SM-S931B Build/UP1A) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/130.0 Mobile Safari/537.36 [FB_IAB/Orca-Android;FBAV/480.0.0.0.0;]',
  messengerIos: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/22A5 [FBAN/MessengerForiOS;FBAV/480.0;FBBV/1;FBDV/iPhone16,1]',
  chrome: 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Mobile Safari/537.36',
  safari: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1',
};

test('detects Messenger on both platforms and ignores real browsers', () => {
  assert.equal(banner.detect(UA.messengerAndroid), 'android');
  assert.equal(banner.detect(UA.messengerIos), 'ios');
  assert.equal(banner.detect(UA.chrome), null);
  assert.equal(banner.detect(UA.safari), null);
  assert.equal(banner.detect(undefined), null);
});

test('instructions name the right menu per platform', () => {
  assert.match(banner.message('ios'), /Safari/);
  assert.match(banner.message('android'), /browser/);
});

function fakeWindow(ua, href) {
  const nodes = [];
  const make = (tag) => {
    const el = {tag, style: {}, children: [], listeners: {}, attrs: {},
      setAttribute(k, v) { this.attrs[k] = v; },
      addEventListener(e, f) { this.listeners[e] = f; },
      append(...c) { this.children.push(...c); },
      remove() { nodes.splice(nodes.indexOf(this), 1); }};
    return el;
  };
  const store = new Map();
  const copied = [];
  const win = {
    location: {href},
    navigator: {userAgent: ua, clipboard: {writeText: async (t) => { copied.push(t); }}},
    sessionStorage: {getItem: (k) => store.get(k) ?? null, setItem: (k, v) => store.set(k, v)},
    document: {body: {appendChild: (el) => nodes.push(el)}, createElement: make},
  };
  return {win, nodes, copied, store};
}

test('copy button copies the full URL including the invite hash', async () => {
  const href = 'https://brandonp2412.github.io/stone-and-banner/#p2p=abc123';
  const {win, nodes, copied} = fakeWindow(UA.messengerIos, href);
  banner.init(win);
  assert.equal(nodes.length, 1);
  const [, copyButton] = nodes[0].children;
  await copyButton.listeners.click();
  assert.deepEqual(copied, [href]);
  assert.equal(copyButton.textContent, 'Copied');
});

test('dismiss removes the banner and stays dismissed; URL is never touched', () => {
  const href = 'https://brandonp2412.github.io/stone-and-banner/#p2p=abc123';
  const first = fakeWindow(UA.messengerAndroid, href);
  banner.init(first.win);
  first.nodes[0].children[2].listeners.click();
  assert.equal(first.nodes.length, 0);
  assert.equal(first.win.location.href, href);
  const again = fakeWindow(UA.messengerAndroid, href);
  again.store.set('stone-banner-iab-dismissed', '1');
  banner.init(again.win);
  assert.equal(again.nodes.length, 0);
});

test('no banner in a normal browser', () => {
  const {win, nodes} = fakeWindow(UA.chrome, 'https://x/');
  banner.init(win);
  assert.equal(nodes.length, 0);
});
