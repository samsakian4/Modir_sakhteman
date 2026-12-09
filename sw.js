// سرویس‌ورکر شش‌دنگ — فقط برای اعلان‌های پوش
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (e) => e.waitUntil(self.clients.claim()));

self.addEventListener('push', (e) => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch (_) { d = { title: 'شش‌دنگ', body: e.data ? e.data.text() : '' }; }
  e.waitUntil((async () => {
    const list = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    // اگر برنامه همین الان جلوی چشم کاربر است، خودِ برنامه اعلان درون‌برنامه‌ای نشان می‌دهد
    if (list.some((c) => c.visibilityState === 'visible')) return;
    await self.registration.showNotification(d.title || 'شش‌دنگ', {
      body: d.body || '',
      icon: new URL('icon-192.png', self.registration.scope).href,
      badge: new URL('favicon-48.png', self.registration.scope).href,
      tag: d.tag || undefined,
      dir: 'rtl',
      lang: 'fa',
      data: { url: self.registration.scope + '#notifs' },
    });
  })());
});

self.addEventListener('notificationclick', (e) => {
  e.notification.close();
  e.waitUntil((async () => {
    const list = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const c of list) {
      if ('focus' in c) {
        await c.focus();
        c.postMessage('open-notifications');
        return;
      }
    }
    if (self.clients.openWindow) await self.clients.openWindow(self.registration.scope + '#notifs');
  })());
});
