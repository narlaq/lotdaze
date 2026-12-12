// Push notifications (036, docs/notifications.md). Two routes:
//   GET  /api/push/key   the public VAPID key the app needs to turn notifications on. Public by design.
//   POST /api/push/send  called by the database (pg_net) with {notifications: [...]}; checks the shared
//                        secret, encrypts each notification for its device and posts it to that device's
//                        push service. Answers {results: [{endpoint, status}]} so the database can drop
//                        devices that are gone (404/410).
// Standards: Web Push message encryption (RFC 8291, aes128gcm, RFC 8188) and VAPID (RFC 8292), done with
// the Worker's built-in WebCrypto — no packages, no third-party service. The push services (Apple, Google,
// Mozilla, Microsoft) only ever see ciphertext.
//
// Settings (Cloudflare → the lotdaze Worker → Settings → Variables and secrets). Add the first three as
// type **Secret**: plain-text variables set in the dashboard are wiped on the next deploy.
//   VAPID_PUBLIC_KEY   from scripts/push/new-push-keys.ps1 (public, but a Secret so it survives deploys)
//   VAPID_PRIVATE_KEY  from the same script
//   PUSH_HOOK_SECRET   from the same script; the same value goes in the database's Vault as push_hook_secret
//   VAPID_SUBJECT      in wrangler.jsonc: who's sending, for the push services

export type PushEnv = {
  VAPID_PUBLIC_KEY?: string
  VAPID_PRIVATE_KEY?: string
  VAPID_SUBJECT?: string
  PUSH_HOOK_SECRET?: string
}

export type OutgoingNotification = {
  endpoint: string
  p256dh: string
  auth: string
  payload: unknown
  ttl?: number
  urgency?: 'very-low' | 'low' | 'normal' | 'high'
  topic?: string
}

// The same hosts the database accepts (private.fn_push_endpoint_ok).
const PUSH_HOSTS = /^https:\/\/(fcm\.googleapis\.com|([a-z0-9-]+\.)*push\.services\.mozilla\.com|web\.push\.apple\.com|([a-z0-9-]+\.)*notify\.windows\.com)\//
const MAX_BATCH = 500
const MAX_PAYLOAD_BYTES = 3000 // push services take ~4 KB after encryption

// ---------- bytes ----------
/** Bytes backed by an ordinary ArrayBuffer — what WebCrypto accepts. */
export type Bytes = Uint8Array<ArrayBuffer>
const enc = new TextEncoder()
export function b64urlToBytes(text: string): Bytes {
  const b64 = text.replace(/-/g, '+').replace(/_/g, '/').replace(/=+$/, '')
  const bin = atob(b64 + '='.repeat((4 - (b64.length % 4)) % 4))
  return Uint8Array.from(bin, (c) => c.charCodeAt(0))
}
export function bytesToB64url(bytes: Bytes): string {
  let bin = ''
  for (const b of bytes) bin += String.fromCharCode(b)
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}
function concat(...parts: Bytes[]): Bytes {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0))
  let at = 0
  for (const p of parts) { out.set(p, at); at += p.length }
  return out
}
async function hmac(key: Bytes, data: Bytes): Promise<Bytes> {
  const k = await crypto.subtle.importKey('raw', key, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'])
  return new Uint8Array(await crypto.subtle.sign('HMAC', k, data))
}
function equalBytes(a: Bytes, b: Bytes): boolean {
  if (a.length !== b.length) return false
  let diff = 0
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i]
  return diff === 0
}

// A P-256 key pair from its raw parts (public key = 0x04 || x || y, private = d).
async function importEcPrivate(publicRaw: Bytes, privateRaw: Bytes, usage: 'ECDH' | 'ECDSA'): Promise<CryptoKey> {
  const jwk = { kty: 'EC', crv: 'P-256', x: bytesToB64url(publicRaw.slice(1, 33)), y: bytesToB64url(publicRaw.slice(33, 65)), d: bytesToB64url(privateRaw), ext: true }
  return usage === 'ECDH'
    ? crypto.subtle.importKey('jwk', jwk, { name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits'])
    : crypto.subtle.importKey('jwk', jwk, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign'])
}

// ---------- RFC 8291: encrypt one message for one device ----------
/** The encrypted body to POST to the push service. `fixed` is only for testing against the RFC's example. */
export async function encryptPayload(
  plaintext: Bytes, uaPublicB64: string, authB64: string,
  fixed?: { asPublic: Bytes; asPrivate: Bytes; salt: Bytes }
): Promise<Bytes> {
  const uaPublic = b64urlToBytes(uaPublicB64)
  const authSecret = b64urlToBytes(authB64)
  if (uaPublic.length !== 65 || uaPublic[0] !== 4) throw new Error('bad p256dh key')
  if (authSecret.length !== 16) throw new Error('bad auth secret')

  // A one-off key pair for this message ("application server" keys in the RFC).
  let asPublic: Bytes
  let asPrivateKey: CryptoKey
  if (fixed) {
    asPublic = fixed.asPublic
    asPrivateKey = await importEcPrivate(fixed.asPublic, fixed.asPrivate, 'ECDH')
  } else {
    const pair = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, true, ['deriveBits']) as CryptoKeyPair
    asPublic = new Uint8Array(await crypto.subtle.exportKey('raw', pair.publicKey))
    asPrivateKey = pair.privateKey
  }
  const salt = fixed?.salt ?? crypto.getRandomValues(new Uint8Array(16))
  const uaKey = await crypto.subtle.importKey('raw', uaPublic, { name: 'ECDH', namedCurve: 'P-256' }, false, [])
  const ecdhSecret = new Uint8Array(await crypto.subtle.deriveBits({ name: 'ECDH', public: uaKey }, asPrivateKey, 256))

  // HKDF steps from RFC 8291 §3.4 and RFC 8188 §2.2, written out with HMAC so each one is visible.
  const prkKey = await hmac(authSecret, ecdhSecret)
  const keyInfo = concat(enc.encode('WebPush: info\0'), uaPublic, asPublic)
  const ikm = (await hmac(prkKey, concat(keyInfo, new Uint8Array([1])))).slice(0, 32)
  const prk = await hmac(salt, ikm)
  const cek = (await hmac(prk, concat(enc.encode('Content-Encoding: aes128gcm\0'), new Uint8Array([1])))).slice(0, 16)
  const nonce = (await hmac(prk, concat(enc.encode('Content-Encoding: nonce\0'), new Uint8Array([1])))).slice(0, 12)

  // One record: the message, then the 0x02 "last record" delimiter.
  const aesKey = await crypto.subtle.importKey('raw', cek, { name: 'AES-GCM' }, false, ['encrypt'])
  const ciphertext = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv: nonce }, aesKey, concat(plaintext, new Uint8Array([2]))))

  // Header: salt (16) · record size (4, big-endian 4096) · key length (1) · the one-off public key (65).
  const header = concat(salt, new Uint8Array([0, 0, 0x10, 0]), new Uint8Array([asPublic.length]), asPublic)
  return concat(header, ciphertext)
}

// ---------- RFC 8292: VAPID — proves to the push service that the notification is from us ----------
export async function vapidAuthorization(endpoint: string, env: Required<Pick<PushEnv, 'VAPID_PUBLIC_KEY' | 'VAPID_PRIVATE_KEY'>> & PushEnv, now = Date.now()): Promise<string> {
  const publicRaw = b64urlToBytes(env.VAPID_PUBLIC_KEY)
  const key = await importEcPrivate(publicRaw, b64urlToBytes(env.VAPID_PRIVATE_KEY), 'ECDSA')
  const header = bytesToB64url(enc.encode(JSON.stringify({ typ: 'JWT', alg: 'ES256' })))
  const claims = bytesToB64url(enc.encode(JSON.stringify({
    aud: new URL(endpoint).origin,
    exp: Math.floor(now / 1000) + 12 * 3600,
    sub: env.VAPID_SUBJECT || 'https://lotdaze.recd-it.app'
  })))
  const signature = new Uint8Array(await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, enc.encode(`${header}.${claims}`)))
  return `vapid t=${header}.${claims}.${bytesToB64url(signature)}, k=${env.VAPID_PUBLIC_KEY}`
}

// ---------- the routes ----------
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } })

export function handlePushKey(env: PushEnv): Response {
  if (!env.VAPID_PUBLIC_KEY) return json({ error: 'Notifications aren’t set up on this server yet' }, 503)
  return json({ publicKey: env.VAPID_PUBLIC_KEY })
}

export async function sendOne(n: OutgoingNotification, env: PushEnv, fetcher: typeof fetch = fetch): Promise<number> {
  if (!PUSH_HOSTS.test(n.endpoint)) return 400
  const body = enc.encode(JSON.stringify(n.payload))
  if (body.length > MAX_PAYLOAD_BYTES) return 413
  const encrypted = await encryptPayload(body, n.p256dh, n.auth)
  const headers: Record<string, string> = {
    Authorization: await vapidAuthorization(n.endpoint, env as Required<PushEnv>),
    'Content-Encoding': 'aes128gcm',
    'Content-Type': 'application/octet-stream',
    TTL: String(Math.max(0, Math.min(n.ttl ?? 86400, 7 * 86400))),
    Urgency: n.urgency ?? 'normal'
  }
  // Topic: a newer notification for the same chat replaces one still waiting on the push service.
  if (n.topic && /^[A-Za-z0-9_-]{1,32}$/.test(n.topic)) headers.Topic = n.topic
  const response = await fetcher(n.endpoint, { method: 'POST', headers, body: encrypted })
  return response.status
}

export async function handlePushSend(request: Request, env: PushEnv, fetcher: typeof fetch = fetch): Promise<Response> {
  if (request.method !== 'POST') return json({ error: 'POST only' }, 405)
  if (!env.PUSH_HOOK_SECRET || !env.VAPID_PUBLIC_KEY || !env.VAPID_PRIVATE_KEY) return json({ error: 'not configured' }, 503)
  const given = enc.encode(request.headers.get('x-push-secret') ?? '')
  if (!equalBytes(given, enc.encode(env.PUSH_HOOK_SECRET))) return json({ error: 'forbidden' }, 403)

  let notifications: OutgoingNotification[]
  try {
    const parsed = await request.json() as { notifications?: OutgoingNotification[] }
    notifications = Array.isArray(parsed.notifications) ? parsed.notifications : []
  } catch {
    return json({ error: 'bad JSON' }, 400)
  }
  if (notifications.length > MAX_BATCH) return json({ error: `at most ${MAX_BATCH} per call` }, 413)

  const results = await Promise.all(notifications.map(async (n) => {
    try {
      return { endpoint: n.endpoint, status: await sendOne(n, env, fetcher) }
    } catch {
      return { endpoint: n.endpoint, status: 0 }
    }
  }))
  return json({ results })
}
