import { describe, expect, it } from 'vitest'
import { handleWasherUpload, looksLike, serveWasherPhoto, type Env, type R2Bucket } from './washers'

const WEBP = new Uint8Array([0x52, 0x49, 0x46, 0x46, 1, 0, 0, 0, 0x57, 0x45, 0x42, 0x50, 0, 0, 0, 0])
const JPEG = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 0, 0, 0, 0, 0, 0, 0, 0])

function fakeBucket() {
  const store = new Map<string, { bytes: ArrayBuffer; type?: string }>()
  const bucket: R2Bucket = {
    async get(key) {
      const o = store.get(key)
      if (!o) return null
      return { body: new Blob([o.bytes]).stream(), httpEtag: '"e"', writeHttpMetadata: (h: Headers) => { if (o.type) h.set('content-type', o.type) } }
    },
    async put(key, value, opts) { store.set(key, { bytes: value, type: opts?.httpMetadata?.contentType }) },
    async delete(key) { store.delete(key) }
  }
  return { bucket, store }
}

/** A stand-in for Supabase: rights per serial, and whether recording succeeds. */
function fakeDb(rights: Record<string, { can_engraved: boolean; can_stamped: boolean }>, recordOk = true) {
  const calls: { fn: string; body: Record<string, unknown>; auth: string | null }[] = []
  const fetchFn = (async (url: string, init: RequestInit) => {
    const fn = url.split('/rpc/')[1]
    const body = JSON.parse(String(init.body))
    calls.push({ fn, body, auth: new Headers(init.headers).get('authorization') })
    if (fn === 'fn_pbs_washer_photo_rights') {
      const r = rights[body.p_serial]
      return new Response(JSON.stringify(r ? [{ serial: body.p_serial, ...r }] : []), { status: 200 })
    }
    return recordOk ? new Response(null, { status: 204 }) : new Response(JSON.stringify({ message: 'This washer was voided' }), { status: 400 })
  }) as unknown as typeof fetch
  return { fetchFn, calls }
}

function upload(fields: Record<string, string | Blob>, headers: Record<string, string> = { authorization: 'Bearer t', apikey: 'k' }) {
  const fd = new FormData()
  for (const [k, v] of Object.entries(fields)) fd.append(k, v)
  return new Request('https://x/api/washer-photo', { method: 'POST', body: fd, headers })
}
const env = (bucket: R2Bucket): Env => ({ WASHERS: bucket, ASSETS: { fetch: async () => new Response('app') }, SUPABASE_URL: 'https://db' })
const photo = (bytes: Uint8Array, type: string) => new Blob([bytes], { type })

describe('washer photo upload', () => {
  it('stores the photo and records it as the signed-in rider', async () => {
    const { bucket, store } = fakeBucket()
    const db = fakeDb({ 'PBS-0043': { can_engraved: false, can_stamped: true } })
    const res = await handleWasherUpload(upload({ serial: 'pbs-0043', kind: 'stamped', file: photo(WEBP, 'image/webp') }), env(bucket), db.fetchFn, () => 'abc123-def')
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ path: 'PBS-0043/stamped-abc123-def.webp' })
    expect([...store.keys()]).toEqual(['PBS-0043/stamped-abc123-def.webp'])
    expect(db.calls.map((c) => c.fn)).toEqual(['fn_pbs_washer_photo_rights', 'fn_pbs_set_washer_photo'])
    expect(db.calls.every((c) => c.auth === 'Bearer t')).toBe(true)
  })
  it('refuses without permission and stores nothing', async () => {
    const { bucket, store } = fakeBucket()
    const db = fakeDb({ 'PBS-0043': { can_engraved: false, can_stamped: true } })
    const res = await handleWasherUpload(upload({ serial: 'PBS-0043', kind: 'engraved', file: photo(JPEG, 'image/jpeg') }), env(bucket), db.fetchFn)
    expect(res.status).toBe(403)
    expect(store.size).toBe(0)
  })
  it('deletes the file again if the database won’t record it', async () => {
    const { bucket, store } = fakeBucket()
    const db = fakeDb({ 'PBS-0043': { can_engraved: true, can_stamped: true } }, false)
    const res = await handleWasherUpload(upload({ serial: 'PBS-0043', kind: 'engraved', file: photo(JPEG, 'image/jpeg') }), env(bucket), db.fetchFn)
    expect(res.status).toBe(400)
    expect((await res.json()).error).toBe('This washer was voided')
    expect(store.size).toBe(0)
  })
  it('needs a sign-in', async () => {
    const { bucket } = fakeBucket()
    const res = await handleWasherUpload(upload({ serial: 'PBS-0043', kind: 'stamped', file: photo(WEBP, 'image/webp') }, {}), env(bucket), fakeDb({}).fetchFn)
    expect(res.status).toBe(401)
  })
  it('refuses files that aren’t really photos', async () => {
    const { bucket } = fakeBucket()
    const html = new TextEncoder().encode('<html><script>alert(1)</script>')
    const res = await handleWasherUpload(upload({ serial: 'PBS-0043', kind: 'stamped', file: photo(html, 'image/webp') }), env(bucket), fakeDb({}).fetchFn)
    expect(res.status).toBe(415)
  })
  it('unknown washer → 404', async () => {
    const { bucket } = fakeBucket()
    const res = await handleWasherUpload(upload({ serial: 'PBS-9999', kind: 'stamped', file: photo(WEBP, 'image/webp') }), env(bucket), fakeDb({}).fetchFn)
    expect(res.status).toBe(404)
  })
})

describe('washer photo read', () => {
  it('serves a stored photo with long caching; odd paths are 404', async () => {
    const { bucket } = fakeBucket()
    await bucket.put('PBS-0043/stamped-abc123.webp', WEBP.buffer, { httpMetadata: { contentType: 'image/webp' } })
    const get = (p: string) => serveWasherPhoto(new Request('https://x/washers/' + p), p, env(bucket))
    const ok = await get('PBS-0043/stamped-abc123.webp')
    expect(ok.status).toBe(200)
    expect(ok.headers.get('content-type')).toBe('image/webp')
    expect(ok.headers.get('cache-control')).toContain('immutable')
    expect((await get('../secret')).status).toBe(404)
    expect((await get('PBS-0043/stamped-nope00.webp')).status).toBe(404)
  })
  it('checks the first bytes', () => {
    expect(looksLike('image/webp', WEBP)).toBe(true)
    expect(looksLike('image/jpeg', WEBP)).toBe(false)
  })
})
