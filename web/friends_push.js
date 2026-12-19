'use strict';
// Friends on the web, in browser tabs and the installed app. Storage is asked
// to persist so the friend identity survives; iOS only allows Web Push in the
// installed (home-screen) app.
(() => {
  const media = (query) => {
    try { return window.matchMedia(query).matches; } catch (_) { return false; }
  };
  const installed = () => navigator.standalone === true ||
    media('(display-mode: standalone)') || media('(display-mode: fullscreen)') ||
    media('(display-mode: minimal-ui)');
  const supported = () => window.isSecureContext && 'serviceWorker' in navigator &&
    'PushManager' in window && 'Notification' in window;
  const applicationKey = (value) => {
    const padded = value.replace(/-/g, '+').replace(/_/g, '/') +
      '==='.slice((value.length + 3) % 4);
    return Uint8Array.from(atob(padded), (c) => c.charCodeAt(0));
  };
  const sameKey = (subscription, key) => {
    const current = subscription.options && subscription.options.applicationServerKey;
    if (!current) return true;
    const bytes = new Uint8Array(current);
    return bytes.length === key.length && bytes.every((b, i) => b === key[i]);
  };
  const registration = async () => {
    const existing = await navigator.serviceWorker.getRegistration();
    return existing || navigator.serviceWorker.ready;
  };
  let inviteListener = null;
  const pendingKeys = [];
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.addEventListener('message', (event) => {
      const data = event.data || {};
      if (data.type !== 'stone-friend-invite' || !/^[a-f0-9]{32}$/.test(data.key || '')) return;
      if (inviteListener) inviteListener(data.key); else pendingKeys.push(data.key);
    });
  }

  window.stoneFriendsPush = {
    installed,
    supported,
    async persist() {
      try {
        const storage = navigator.storage;
        if (!storage || !storage.persist) return false;
        if (storage.persisted && await storage.persisted()) return true;
        return await storage.persist();
      } catch (_) { return false; }
    },
    permission: () => supported() ? Notification.permission : 'unsupported',
    // Call from a tap: the permission prompt must start inside the gesture.
    async subscribe(key) {
      if (!supported()) return '';
      const permission = await Notification.requestPermission();
      if (permission !== 'granted') return '';
      const reg = await registration();
      const serverKey = applicationKey(key);
      let subscription = await reg.pushManager.getSubscription();
      if (subscription && !sameKey(subscription, serverKey)) {
        await subscription.unsubscribe();
        subscription = null;
      }
      subscription = subscription || await reg.pushManager.subscribe({
        userVisibleOnly: true, applicationServerKey: serverKey,
      });
      return JSON.stringify(subscription.toJSON());
    },
    async current() {
      if (!supported() || Notification.permission !== 'granted') return '';
      const reg = await navigator.serviceWorker.getRegistration();
      const subscription = reg && await reg.pushManager.getSubscription();
      return subscription ? JSON.stringify(subscription.toJSON()) : '';
    },
    async unsubscribe() {
      if (!supported()) return '';
      const reg = await navigator.serviceWorker.getRegistration();
      const subscription = reg && await reg.pushManager.getSubscription();
      if (!subscription) return '';
      const endpoint = subscription.endpoint;
      await subscription.unsubscribe();
      return endpoint;
    },
    // Taps on an invitation notification while the app is already open.
    onInvite(callback) {
      inviteListener = callback;
      while (callback && pendingKeys.length) callback(pendingKeys.shift());
    },
  };
})();
