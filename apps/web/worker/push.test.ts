import { describe, expect, it } from 'vitest'
import { b64urlToBytes, bytesToB64url, encryptPayload, handlePushKey, handlePushSend, vapidAuthorization } from './push'

// RFC 8291 Appendix A — the published example. If our encryption matches it byte for byte, any browser can read it.
const RFC = {
  plaintext: 'When I grow up, I want to be a watermelon',
  asPublic: 'BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8',
  asPrivate: 'yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw',
  uaPublic: 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4',
  uaPrivate: 'q1dXpw3UpT5VOmu_cf_v6ih07Aems3njxI-JWgLcM94',
  auth: 'BTBZMqHH6r4Tts7J_aSIgg',
  salt: 'DGv6ra1nlYgDCS1FRnbzlw',
  body: 'DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN'
}

/** What a browser does on receipt (RFC 8291 from the device's side) — to prove a round trip with random keys. */
async function decrypt(body: Uint8Array, uaPublicB64: string, uaPrivateB64: string, authB64: string): Promise<string> {
  const salt = body.slice(0, 16)
  const idLen = body[20]
  const asPublic = body.slice(21, 21 + idLen)
  const ciphertext = body.slice(21 + idLen)
  const uaPublic = b64urlToBytes(uaPublicB64)
  const uaPriv = await crypto.subtle.importKey('jwk', {
    kty: 'EC', crv: 'P-256', x: bytesToB64url(uaPublic.slice(1, 33)), y: bytesToB64url(uaPublic.slice(33, 65)), d: uaPrivateB64
  }, { name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits'])
  const asKey = await crypto.subtle.importKey('raw', asPublic, { name: 'ECDH', namedCurve: 'P-256' }, false, [])
  const secret = new Uint8Array(await crypto.subtle.deriveBits({ name: 'ECDH', public: asKey }, uaPriv, 256))
  const hmac = async (k: Uint8Array, d: Uint8Array) => new Uint8Array(await crypto.subtle.sign('HMAC',
    await crypto.subtle.importKey('raw', k, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']), d))
  const te = new TextEncoder()
  const join = (...p: Uint8Array[]) => { const o = new Uint8Array(p.reduce((n, x) => n + x.length, 0)); let i = 0; for (const x of p) { o.set(x, i); i += x.length } return o }
  const prkKey = await hmac(b64urlToBytes(authB64), secret)
  const ikm = await hmac(prkKey, join(te.encode('WebPush: info\0'), uaPublic, asPublic, new Uint8Array([1])))
  const prk = await hmac(salt, ikm)
  const cek = (await hmac(prk, join(te.encode('Content-Encoding: aes128gcm\0'), new Uint8Array([1])))).slice(0, 16)
  const nonce = (await hmac(prk, join(te.encode('Content-Encoding: nonce\0'), new Uint8Array([1])))).slice(0, 12)
  const plain = new Uint8Array(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: nonce },
    await crypto.subtle.importKey('raw', cek, { name: 'AES-GCM' }, false, ['decrypt']), ciphertext))
  expect(plain[plain.length - 1]).toBe(2)
  return new TextDecoder().decode(plain.slice(0, -1))
}

async function newKeys() {
  const pair = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']) as CryptoKeyPair
  const jwk = await crypto.subtle.exportKey('jwk', pair.privateKey)
  const raw = new Uint8Array(await crypto.subtle.exportKey('raw', pair.publicKey))
  return { publicKey: bytesToB64url(raw), privateKey: jwk.d!, verifyKey: pair.publicKey }
}

describe('Web Push encryption (RFC 8291)', () => {
  it('matches the RFC example byte for byte', async () => {
    const body = await encryptPayload(new TextEncoder().encode(RFC.plaintext), RFC.uaPublic, RFC.auth, {
      asPublic: b64urlToBytes(RFC.asPublic), asPrivate: b64urlToBytes(RFC.asPrivate), salt: b64urlToBytes(RFC.salt)
    })
    expect(bytesToB64url(body)).toBe(RFC.body)
  })

  it('round-trips with fresh keys, the way a device reads it', async () => {
    const message = JSON.stringify({ title: 'LotDaze', body: 'New message from @bree' })
    const body = await encryptPayload(new TextEncoder().encode(message), RFC.uaPublic, RFC.auth)
    expect(await decrypt(body, RFC.uaPublic, RFC.uaPrivate, RFC.auth)).toBe(message)
  })

  it('refuses keys of the wrong shape', async () => {
    await expect(encryptPayload(new Uint8Array([1]), 'AAAA', RFC.auth)).rejects.toThrow('p256dh')
  })
})

describe('VAPID (RFC 8292)', () => {
  it('signs a token for the push service that our public key verifies', async () => {
    const keys = await newKeys()
    const header = await vapidAuthorization('https://fcm.googleapis.com/fcm/send/abc', {
      VAPID_PUBLIC_KEY: keys.publicKey, VAPID_PRIVATE_KEY: keys.privateKey, VAPID_SUBJECT: 'https://lotdaze.recd-it.app'
    }, Date.UTC(2026, 11, 12))
    const [, token, k] = header.match(/^vapid t=([^,]+), k=(.+)$/)!
    expect(k).toBe(keys.publicKey)
    const [h, c, s] = token.split('.')
    const claims = JSON.parse(new TextDecoder().decode(b64urlToBytes(c)))
    expect(claims.aud).toBe('https://fcm.googleapis.com')
    expect(claims.sub).toBe('https://lotdaze.recd-it.app')
    expect(claims.exp).toBe(Date.UTC(2026, 11, 12) / 1000 + 12 * 3600)
    const ok = await crypto.subtle.verify({ name: 'ECDSA', hash: 'SHA-256' }, keys.verifyKey, b64urlToBytes(s), new TextEncoder().encode(`${h}.${c}`))
    expect(ok).toBe(true)
  })
})

describe('/api/push routes', () => {
  it('serves the public key, or says it isn’t set up', async () => {
    expect((await handlePushKey({ VAPID_PUBLIC_KEY: 'abc' }).json())).toEqual({ publicKey: 'abc' })
    expect(handlePushKey({}).status).toBe(503)
  })

  it('only takes calls with the shared secret, and only to real push services', async () => {
    const keys = await newKeys()
    const env = { VAPID_PUBLIC_KEY: keys.publicKey, VAPID_PRIVATE_KEY: keys.privateKey, PUSH_HOOK_SECRET: 's3cret' }
    const sent: { url: string; headers: Record<string, string> }[] = []
    const fakeFetch = (async (url: string, init: RequestInit) => {
      sent.push({ url, headers: init.headers as Record<string, string> })
      return new Response(null, { status: url.includes('gone') ? 410 : 201 })
    }) as unknown as typeof fetch
    const call = (secret: string, notifications: unknown[]) => handlePushSend(new Request('https://x/api/push/send', {
      method: 'POST', headers: { 'x-push-secret': secret }, body: JSON.stringify({ notifications })
    }), env, fakeFetch)
    const base = { p256dh: RFC.uaPublic, auth: RFC.auth, payload: { title: 'LotDaze', body: 'hi' }, topic: 'abc123', urgency: 'high' as const }

    expect((await call('wrong', [])).status).toBe(403)
    const res = await call('s3cret', [
      { ...base, endpoint: 'https://fcm.googleapis.com/fcm/send/ok' },
      { ...base, endpoint: 'https://web.push.apple.com/gone' },
      { ...base, endpoint: 'https://evil.example.com/steal' }
    ])
    expect(await res.json()).toEqual({ results: [
      { endpoint: 'https://fcm.googleapis.com/fcm/send/ok', status: 201 },
      { endpoint: 'https://web.push.apple.com/gone', status: 410 },
      { endpoint: 'https://evil.example.com/steal', status: 400 }
    ] })
    // Sent in parallel, so in no particular order — and never to the made-up host.
    expect(sent.map((s) => s.url).sort()).toEqual(['https://fcm.googleapis.com/fcm/send/ok', 'https://web.push.apple.com/gone'])
    const fcm = sent.find((s) => s.url.includes('fcm'))!.headers
    expect(fcm['Content-Encoding']).toBe('aes128gcm')
    expect(fcm.Topic).toBe('abc123')
    expect(fcm.Urgency).toBe('high')
    expect(fcm.Authorization).toMatch(/^vapid t=.+, k=/)
  })
})
