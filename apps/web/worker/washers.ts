// Washer photos in Cloudflare R2 (bucket bound as WASHERS — see wrangler.jsonc).
//
// Upload: POST /api/washer-photo  (multipart: serial, kind = engraved|stamped, file)
//   1. The rider's own sign-in token (Authorization) and the app's public key (apikey) come with
//      the request. The Worker holds no Supabase secrets.
//   2. Ask the database whether this rider may set this photo (fn_pbs_washer_photo_rights).
//   3. Store the file as <SERIAL>/<kind>-<random id>.<ext>.
//   4. Record it (fn_pbs_set_washer_photo). If the database says no, the file is deleted again.
//   Both database calls run as the signed-in rider, so the rules live in one place: the database.
//
// Read: GET /washers/<SERIAL>/<kind>-<id>.<ext> — public, cached for a year (a new photo gets a
// new name, so a file never changes). Old files are kept: replacing a photo adds one, the record
// keeps the history (pbs.washer_photo).

export interface R2Object { httpEtag: string; writeHttpMetadata(headers: Headers): void }
export interface R2ObjectBody extends R2Object { body: ReadableStream }
export interface R2Bucket {
  get(key: string): Promise<R2ObjectBody | null>
  put(key: string, value: ArrayBuffer, options?: { httpMetadata?: { contentType?: string; cacheControl?: string } }): Promise<unknown>
  delete(key: string): Promise<void>
}
export interface Env {
  WASHERS: R2Bucket
  ASSETS: { fetch(request: Request): Promise<Response> }
  SUPABASE_URL: string
}

export const MAX_BYTES = 5 * 1024 * 1024
const EXT: Record<string, string> = { 'image/webp': 'webp', 'image/jpeg': 'jpg', 'image/png': 'png' }
const SERIAL_RE = /^[A-Z0-9-]{4,24}$/
export const KEY_RE = /^[A-Z0-9-]{4,24}\/(engraved|stamped)-[a-z0-9-]{6,40}\.(jpg|png|webp)$/
const CACHE = 'public, max-age=31536000, immutable'

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json', 'cache-control': 'no-store' } })
const fail = (status: number, error: string) => json(status, { error })

/** The file really is the image type it claims (first bytes), so nothing else gets served as a photo. */
export function looksLike(type: string, b: Uint8Array) {
  if (type === 'image/jpeg') return b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff
  if (type === 'image/png') return b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47
  if (type === 'image/webp') {
    const s = (i: number, n: number) => String.fromCharCode(...b.subarray(i, i + n))
    return s(0, 4) === 'RIFF' && s(8, 4) === 'WEBP'
  }
  return false
}

type Rights = { serial: string; can_engraved: boolean; can_stamped: boolean }

export async function handleWasherUpload(request: Request, env: Env, fetchFn: typeof fetch = fetch, newId = () => crypto.randomUUID()) {
  if (request.method !== 'POST') return fail(405, 'Use POST')
  const auth = request.headers.get('authorization') ?? ''
  const apikey = request.headers.get('apikey') ?? ''
  if (!auth.startsWith('Bearer ') || !apikey) return fail(401, 'Sign in first')
  if (!env.SUPABASE_URL) return fail(500, 'Photo uploads aren’t set up yet')

  let form: FormData
  try { form = await request.formData() } catch { return fail(400, 'Send the photo as a form') }
  const serial = String(form.get('serial') ?? '').trim().toUpperCase()
  const kind = String(form.get('kind') ?? '')
  const file = form.get('file')
  if (!SERIAL_RE.test(serial)) return fail(400, 'That isn’t a washer serial')
  if (kind !== 'engraved' && kind !== 'stamped') return fail(400, 'Photo kind is engraved or stamped')
  if (!(file instanceof Blob) || file.size === 0) return fail(400, 'No photo attached')
  if (!EXT[file.type]) return fail(415, 'Photos must be JPG, PNG or WebP')
  if (file.size > MAX_BYTES) return fail(413, 'That photo is too big (5 MB max)')
  const bytes = await file.arrayBuffer()
  if (!looksLike(file.type, new Uint8Array(bytes.slice(0, 12)))) return fail(415, 'That file isn’t a photo')

  const rpc = (fn: string, args: Record<string, unknown>) =>
    fetchFn(`${env.SUPABASE_URL}/rest/v1/rpc/${fn}`, {
      method: 'POST',
      headers: { authorization: auth, apikey, 'content-type': 'application/json' },
      body: JSON.stringify(args)
    })
  const dbError = async (r: Response) => {
    const body = (await r.json().catch(() => null)) as { message?: string } | null
    return fail(r.status === 401 || r.status === 403 ? r.status : 400, body?.message ?? 'The database said no')
  }

  const rightsRes = await rpc('fn_pbs_washer_photo_rights', { p_serial: serial })
  if (!rightsRes.ok) return dbError(rightsRes)
  const rights = ((await rightsRes.json()) as Rights[])[0]
  if (!rights) return fail(404, 'Washer not found')
  if (!(kind === 'engraved' ? rights.can_engraved : rights.can_stamped)) {
    return fail(403, kind === 'engraved' ? 'Only stampers add the engraved photo' : 'Only the holder or a stamper can add the stamped photo')
  }

  const key = `${rights.serial}/${kind}-${newId()}.${EXT[file.type]}`
  await env.WASHERS.put(key, bytes, { httpMetadata: { contentType: file.type, cacheControl: CACHE } })
  const setRes = await rpc('fn_pbs_set_washer_photo', { p_serial: rights.serial, p_kind: kind, p_path: key })
  if (!setRes.ok) {
    await env.WASHERS.delete(key)
    return dbError(setRes)
  }
  return json(200, { path: key })
}

export async function serveWasherPhoto(request: Request, key: string, env: Env) {
  if (request.method !== 'GET' && request.method !== 'HEAD') return fail(405, 'Use GET')
  if (!KEY_RE.test(key)) return new Response('Not found', { status: 404 })
  const obj = await env.WASHERS.get(key)
  if (!obj) return new Response('Not found', { status: 404 })
  const headers = new Headers()
  obj.writeHttpMetadata(headers)
  headers.set('etag', obj.httpEtag)
  headers.set('cache-control', CACHE)
  headers.set('x-content-type-options', 'nosniff')
  return new Response(request.method === 'HEAD' ? null : obj.body, { headers })
}
