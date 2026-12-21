// Facebook/Messenger in-app browsers (iOS and Android) swallow history entries
// and cannot be left from page code, so Back can close the game. Never
// redirect: invite links carry #p2p= hashes that a redirect would destroy.
// Only show a dismissible note telling the player how to open the same URL in
// their real browser, plus a button that copies the full link.
(function (root) {
  'use strict';
  const IAB = /FBAN|FBAV|FB_IAB|FBIOS|FBSS|FB4A|Orca-Android|MessengerLite|Messenger/i;
  const DISMISSED = 'stone-banner-iab-dismissed';

  function detect(userAgent) {
    const ua = String(userAgent || '');
    if (!IAB.test(ua)) return null;
    return /iPhone|iPad|iPod/i.test(ua) ? 'ios' : 'android';
  }

  function message(platform) {
    return platform === 'ios'
      ? 'Back may close the game here. Tap ⋯, then “Open in Safari”. Your name and friends come with you.'
      : 'Back may close the game here. Tap ⋮, then “Open in browser”. Your name and friends come with you.';
  }

  async function copy(text, doc, nav) {
    try {
      if (nav && nav.clipboard && nav.clipboard.writeText) {
        await nav.clipboard.writeText(text);
        return true;
      }
    } catch (_) { /* fall through to the legacy path */ }
    try {
      const field = doc.createElement('textarea');
      field.value = text;
      field.setAttribute('readonly', '');
      field.style.cssText = 'position:fixed;opacity:0;top:0;left:0';
      doc.body.appendChild(field);
      field.select();
      const ok = doc.execCommand('copy');
      field.remove();
      return ok;
    } catch (_) { return false; }
  }

  function show(win, platform) {
    const doc = win.document;
    try { if (win.sessionStorage.getItem(DISMISSED)) return null; } catch (_) {}
    const bar = doc.createElement('div');
    bar.id = 'stone-iab-banner';
    bar.setAttribute('role', 'region');
    bar.setAttribute('aria-label', 'Open in your browser');
    bar.style.cssText = 'position:fixed;left:8px;right:8px;bottom:8px;z-index:10000;' +
      'box-sizing:border-box;padding:10px 12px;display:flex;gap:10px;align-items:center;' +
      'background:#15252c;color:#efd6a3;border:1px solid #987a4a;border-radius:8px;' +
      'font:14px/1.3 system-ui,sans-serif;box-shadow:0 4px 18px #000a';
    const text = doc.createElement('span');
    text.style.flex = '1';
    text.textContent = message(platform);
    const button = (id, label) => {
      const b = doc.createElement('button');
      b.id = id; b.type = 'button'; b.textContent = label;
      b.style.cssText = 'flex:none;padding:8px 10px;border-radius:6px;border:1px solid #987a4a;' +
        'background:#223742;color:#ffedc7;font:inherit';
      return b;
    };
    const copyButton = button('stone-iab-copy', 'Copy link');
    const close = button('stone-iab-dismiss', '✕');
    close.setAttribute('aria-label', 'Dismiss');
    copyButton.addEventListener('click', async () => {
      const ok = await copy(win.location.href, doc, win.navigator);
      copyButton.textContent = ok ? 'Copied' : 'Copy failed';
    });
    close.addEventListener('click', () => {
      try { win.sessionStorage.setItem(DISMISSED, '1'); } catch (_) {}
      bar.remove();
    });
    bar.append(text, copyButton, close);
    doc.body.appendChild(bar);
    return bar;
  }

  function init(win) {
    const platform = detect(win.navigator && win.navigator.userAgent);
    if (!platform) return;
    const run = () => show(win, platform);
    if (win.document.body) run();
    else win.document.addEventListener('DOMContentLoaded', run, {once: true});
  }

  const api = {detect, message, show, copy, init};
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else {
    root.stoneIab = api;
    init(root);
  }
})(typeof window !== 'undefined' ? window : globalThis);
