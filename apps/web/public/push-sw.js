// Notifications for LotDaze (docs/notifications.md). Loaded into the app's service worker
// (vite.config.ts → workbox.importScripts), which runs in the background even when the app is closed.
//   push               a notification arrived: tell any open copy of the app to refresh its unread counts,
//                      set the number on the app icon, and show it (one per chat: a newer one replaces it)
//   notificationclick  open the app on that chat (reusing an open window if there is one)
/* eslint-disable no-restricted-globals */

self.addEventListener('push', (event) => {
  let data = {}
  try {
    data = event.data ? event.data.json() : {}
  } catch (e) {
    data = { title: 'LotDaze', body: event.data ? event.data.text() : '' }
  }
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true })
    for (const win of windows) win.postMessage({ type: 'lotdaze-push', conversation_id: data.conversation_id || null })

    if (typeof data.badge === 'number' && 'setAppBadge' in self.navigator) {
      try { data.badge > 0 ? await self.navigator.setAppBadge(data.badge) : await self.navigator.clearAppBadge() } catch (e) { /* not supported here */ }
    }

    // Already looking at that chat? Skip the banner — except on Apple devices, which turn notifications
    // off for sites that receive a push without showing one.
    const apple = /iPhone|iPad|iPod|Macintosh/.test(self.navigator.userAgent) && !/Chrome|Chromium|Edg|Firefox|Android/.test(self.navigator.userAgent)
    const watching = data.url && windows.some((win) => win.focused && win.visibilityState === 'visible' && new URL(win.url).pathname === data.url)
    if (watching && !apple) return

    await self.registration.showNotification(data.title || 'LotDaze', {
      body: data.body || '',
      tag: data.tag || undefined,
      renotify: Boolean(data.tag),
      icon: '/icon-192.png',
      data: { url: data.url || '/messages' }
    })
  })())
})

self.addEventListener('notificationclick', (event) => {
  event.notification.close()
  const url = new URL((event.notification.data && event.notification.data.url) || '/messages', self.location.origin).href
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true })
    const open = windows.find((win) => new URL(win.url).origin === self.location.origin)
    if (open) {
      await open.focus()
      if ('navigate' in open) {
        try { await open.navigate(url); return } catch (e) { /* not controlled yet: fall through */ }
      }
      open.postMessage({ type: 'lotdaze-open', url })
      return
    }
    await self.clients.openWindow(url)
  })())
})
