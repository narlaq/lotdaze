// Notifications on this device (docs/notifications.md). The browser side of 036:
//   pushSupport()      can this browser do it at all? (iPhone/iPad: only once added to the Home Screen)
//   pushPermission()   has the rider allowed / blocked notifications for LotDaze?
//   thisDeviceEndpoint()  this device's push address, if it's turned on
//   enablePush()       ask permission, get a push address from the browser, store it (fn_push_subscribe)
//   disablePush()      forget it on both sides
//   refreshPush()      on app start: re-store the address if it's on, so it stays current
//   setIconBadge(n)    the number on the installed app's icon
// The service worker part (showing a notification, opening the chat) is public/push-sw.js.
import { supabase } from './supabase'

export type PushSupport = 'ok' | 'ios-needs-install' | 'unsupported'

const standalone = () =>
  window.matchMedia?.('(display-mode: standalone)').matches || (navigator as Navigator & { standalone?: boolean }).standalone === true
const isIos = () =>
  /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.userAgent.includes('Macintosh') && navigator.maxTouchPoints > 1)

export function pushSupport(): PushSupport {
  if (typeof window === 'undefined') return 'unsupported'
  if (isIos() && !standalone()) return 'ios-needs-install'
  if (!('serviceWorker' in navigator) || !('PushManager' in window) || !('Notification' in window)) return 'unsupported'
  return 'ok'
}

export const pushPermission = (): NotificationPermission | 'unsupported' =>
  'Notification' in window ? Notification.permission : 'unsupported'

/** A short name for this device, so the list of devices makes sense ("iPhone · Safari"). */
export function deviceLabel(ua = navigator.userAgent): string {
  const device = /iPhone/.test(ua) ? 'iPhone' : /iPad/.test(ua) ? 'iPad' : /Android/.test(ua) ? 'Android'
    : /Windows/.test(ua) ? 'Windows' : /Macintosh/.test(ua) ? 'Mac' : /CrOS/.test(ua) ? 'Chromebook' : /Linux/.test(ua) ? 'Linux' : 'Device'
  const browser = /Edg\//.test(ua) ? 'Edge' : /SamsungBrowser/.test(ua) ? 'Samsung Internet' : /Firefox|FxiOS/.test(ua) ? 'Firefox'
    : /OPR\//.test(ua) ? 'Opera' : /Chrome|CriOS/.test(ua) ? 'Chrome' : /Safari/.test(ua) ? 'Safari' : 'browser'
  return `${device} · ${browser}`
}

/** The service worker, or null if it isn't running (e.g. the dev server) within a few seconds. */
async function registration(): Promise<ServiceWorkerRegistration | null> {
  if (!('serviceWorker' in navigator)) return null
  return Promise.race([navigator.serviceWorker.ready, new Promise<null>((resolve) => setTimeout(() => resolve(null), 4000))])
}

export async function thisDeviceEndpoint(): Promise<string | null> {
  const reg = await registration()
  const sub = await reg?.pushManager.getSubscription()
  return sub?.endpoint ?? null
}

function keyBytes(base64url: string): Uint8Array {
  const b64 = base64url.replace(/-/g, '+').replace(/_/g, '/')
  const bin = atob(b64 + '='.repeat((4 - (b64.length % 4)) % 4))
  return Uint8Array.from(bin, (c) => c.charCodeAt(0))
}

async function save(sub: PushSubscription) {
  const json = sub.toJSON()
  const { error } = await supabase.rpc('fn_push_subscribe', {
    p_endpoint: sub.endpoint, p_p256dh: json.keys?.p256dh ?? '', p_auth: json.keys?.auth ?? '', p_device: deviceLabel()
  })
  if (error) throw error
}

async function serverKey(): Promise<string | null> {
  const res = await fetch('/api/push/key').catch(() => null)
  if (!res?.ok) return null
  return ((await res.json()) as { publicKey: string }).publicKey
}

/** Was this address made with the server's current key? (Addresses made with an old key stop working.) */
function madeWith(sub: PushSubscription, publicKey: string): boolean {
  if (!sub.options.applicationServerKey) return true
  const current = new Uint8Array(sub.options.applicationServerKey)
  const wanted = keyBytes(publicKey)
  return current.length === wanted.length && current.every((b, i) => b === wanted[i])
}

export async function enablePush(): Promise<void> {
  if (pushSupport() !== 'ok') throw new Error('This browser can’t show notifications from LotDaze.')
  const publicKey = await serverKey()
  if (!publicKey) throw new Error('Notifications aren’t set up on the server yet.')
  const permission = await Notification.requestPermission()
  if (permission !== 'granted') throw new Error(permission === 'denied'
    ? 'Notifications are blocked for LotDaze. Allow them in your phone or browser settings, then try again.'
    : 'Notifications weren’t allowed.')
  const reg = await registration()
  if (!reg) throw new Error('The app’s background worker isn’t running yet — reload the page and try again.')
  let sub = await reg.pushManager.getSubscription()
  // An address made with an old key won't work with the current one: start fresh.
  if (sub && !madeWith(sub, publicKey)) { await sub.unsubscribe(); sub = null }
  try {
    sub ??= await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: keyBytes(publicKey) as BufferSource })
  } catch (e) {
    throw new Error(explainSubscribeError(e))
  }
  await save(sub)
}

/** The browser's own words when it won't hand out a push address, as something the rider can act on.
 *  Brave on computers ships with its push service switched off ("Registration failed - push service error"). */
export function explainSubscribeError(e: unknown, isBrave = typeof navigator !== 'undefined' && 'brave' in navigator): string {
  const message = e instanceof Error ? e.message : String(e)
  if (/push service (error|not available)/i.test(message)) {
    return isBrave
      ? 'Brave keeps notifications from websites switched off on computers. Open brave://settings/privacy, turn on “Use Google services for push messaging”, restart Brave, then try again.'
      : 'This browser’s notification service didn’t answer. If you block tracking sites (a hosts file, Pi-hole, a firewall), make sure it isn’t blocking the browser’s own push service, then try again.'
  }
  return message
}

export async function disablePush(): Promise<void> {
  const reg = await registration()
  const sub = await reg?.pushManager.getSubscription()
  if (!sub) return
  await supabase.rpc('fn_push_unsubscribe', { p_endpoint: sub.endpoint })
  await sub.unsubscribe()
}

/** On app start: if this device has notifications on, store the address again (it can change).
 *  If the server's keys were changed since, get a fresh address (some browsers need a tap for that:
 *  then the old one is dropped and Me → Notifications offers Turn on again). */
export async function refreshPush(): Promise<void> {
  if (pushSupport() !== 'ok' || pushPermission() !== 'granted') return
  const reg = await registration()
  let sub = await reg?.pushManager.getSubscription()
  if (!reg || !sub) return
  const publicKey = await serverKey()
  if (publicKey && !madeWith(sub, publicKey)) {
    await supabase.rpc('fn_push_unsubscribe', { p_endpoint: sub.endpoint })
    await sub.unsubscribe()
    sub = await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: keyBytes(publicKey) as BufferSource }).catch(() => null)
    if (!sub) return
  }
  await save(sub).catch(() => undefined)
}

export function setIconBadge(count: number) {
  const nav = navigator as Navigator & { setAppBadge?: (n?: number) => Promise<void>; clearAppBadge?: () => Promise<void> }
  if (!nav.setAppBadge) return
  ;(count > 0 ? nav.setAppBadge(count) : nav.clearAppBadge?.())?.catch(() => undefined)
}
