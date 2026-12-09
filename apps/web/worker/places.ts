// Address search as you type: GET /api/places?q=meijer%20westn&lat=42.2&lng=-85.6
//
// The phone asks LotDaze, LotDaze asks the search service, so:
//   * the service's API key stays here (a Cloudflare secret), never in the app;
//   * the service never sees who is typing (no rider IP, no sign-in) — only the words and the town;
//   * switching services is a change in this file only.
// Signed-in riders only (checked with Supabase once per sign-in, then remembered while it's valid),
// so strangers can't run up the daily allowance. Answers are cached for a day per query and town.
//
// Services (docs/address-search.md has the costs as LotDaze grows):
//   Geoapify   — used when the GEOAPIFY_KEY secret is set. Free: 3,000 requests/day, needs the
//                "Powered by Geoapify" link (the app shows it under the suggestions).
//   Photon     — Komoot's free public server, no key. Used when there's no key or Geoapify fails.
//                Fair use only; fine as a backup, not to lean on.
// Both are OpenStreetMap data, so the suggestions always credit "© OpenStreetMap contributors".

export interface PlacesEnv {
  SUPABASE_URL: string
  GEOAPIFY_KEY?: string
}

export type Suggestion = { label: string; address: string; lat: number; lng: number }
export type PlacesAnswer = { results: Suggestion[]; provider: 'geoapify' | 'photon'; attribution: string }

const json = (status: number, body: unknown, cache = 'no-store') =>
  new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json', 'cache-control': cache } })

// ---------- who's asking ----------
// token → when it stops being valid (ms). One Supabase check per sign-in per Worker instance.
const known = new Map<string, number>()

/** The expiry inside a Supabase sign-in token (not trusted on its own — only used to size the cache). */
export function tokenExpiry(token: string): number | null {
  try {
    const part = token.split('.')[1]
    const payload = JSON.parse(atob(part.replace(/-/g, '+').replace(/_/g, '/'))) as { exp?: number }
    return typeof payload.exp === 'number' ? payload.exp * 1000 : null
  } catch { return null }
}

async function signedIn(request: Request, env: PlacesEnv, fetchFn: typeof fetch): Promise<boolean> {
  const auth = request.headers.get('authorization') ?? ''
  const apikey = request.headers.get('apikey') ?? ''
  if (!auth.startsWith('Bearer ') || !apikey) return false
  const token = auth.slice(7)
  const until = known.get(token)
  if (until && until > Date.now()) return true
  const r = await fetchFn(`${env.SUPABASE_URL}/auth/v1/user`, { headers: { authorization: auth, apikey } })
  if (!r.ok) return false
  if (known.size > 5000) known.clear()
  known.set(token, Math.min(tokenExpiry(token) ?? Date.now() + 5 * 60_000, Date.now() + 60 * 60_000))
  return true
}

// ---------- the services ----------
type GeoapifyResult = { name?: string; formatted?: string; address_line1?: string; address_line2?: string; lat: number; lon: number; country_code?: string }
type PhotonFeature = {
  geometry: { coordinates: [number, number] }
  properties: { name?: string; housenumber?: string; street?: string; city?: string; town?: string; village?: string; state?: string; postcode?: string; countrycode?: string }
}

const STATES: Record<string, string> = {
  Alabama: 'AL', Alaska: 'AK', Arizona: 'AZ', Arkansas: 'AR', California: 'CA', Colorado: 'CO', Connecticut: 'CT', Delaware: 'DE',
  'District of Columbia': 'DC', Florida: 'FL', Georgia: 'GA', Hawaii: 'HI', Idaho: 'ID', Illinois: 'IL', Indiana: 'IN', Iowa: 'IA',
  Kansas: 'KS', Kentucky: 'KY', Louisiana: 'LA', Maine: 'ME', Maryland: 'MD', Massachusetts: 'MA', Michigan: 'MI', Minnesota: 'MN',
  Mississippi: 'MS', Missouri: 'MO', Montana: 'MT', Nebraska: 'NE', Nevada: 'NV', 'New Hampshire': 'NH', 'New Jersey': 'NJ',
  'New Mexico': 'NM', 'New York': 'NY', 'North Carolina': 'NC', 'North Dakota': 'ND', Ohio: 'OH', Oklahoma: 'OK', Oregon: 'OR',
  Pennsylvania: 'PA', 'Rhode Island': 'RI', 'South Carolina': 'SC', 'South Dakota': 'SD', Tennessee: 'TN', Texas: 'TX', Utah: 'UT',
  Vermont: 'VT', Virginia: 'VA', Washington: 'WA', 'West Virginia': 'WV', Wisconsin: 'WI', Wyoming: 'WY'
}

export function fromGeoapify(rows: GeoapifyResult[]): Suggestion[] {
  return rows
    .filter((r) => (r.country_code ?? 'us') === 'us')
    .map((r) => {
      const street = r.address_line1 ?? r.formatted ?? ''
      // label: the place's name (Meijer, a church) or, for a plain address, its street line. address: the full postal address.
      const named = !!r.name && r.name !== street
      return {
        label: named ? r.name! : street,
        address: [street, r.address_line2].filter(Boolean).join(', ').replace(/, United States of America$/, ''),
        lat: r.lat, lng: r.lon
      }
    })
}

export function fromPhoton(features: PhotonFeature[]): Suggestion[] {
  return features
    .filter((f) => (f.properties.countrycode ?? 'US').toUpperCase() === 'US')
    .map((f) => {
      const p = f.properties
      const street = [p.housenumber, p.street].filter(Boolean).join(' ')
      const town = p.city ?? p.town ?? p.village
      const tail = [town, [STATES[p.state ?? ''] ?? p.state, p.postcode].filter(Boolean).join(' ')].filter(Boolean).join(', ')
      return {
        label: p.name || street || town || '',
        address: [street || null, tail].filter(Boolean).join(', '),
        lat: f.geometry.coordinates[1], lng: f.geometry.coordinates[0]
      }
    })
    .filter((s) => s.label)
}

const OSM = '© OpenStreetMap contributors'

async function askGeoapify(q: string, near: { lat: number; lng: number } | null, key: string, fetchFn: typeof fetch): Promise<PlacesAnswer> {
  const u = new URL('https://api.geoapify.com/v1/geocode/autocomplete')
  u.searchParams.set('text', q)
  u.searchParams.set('filter', 'countrycode:us')
  if (near) u.searchParams.set('bias', `proximity:${near.lng},${near.lat}`)
  u.searchParams.set('limit', '6')
  u.searchParams.set('format', 'json')
  u.searchParams.set('apiKey', key)
  const r = await fetchFn(u.toString())
  if (!r.ok) throw new Error(`geoapify ${r.status}`)
  const body = (await r.json()) as { results?: GeoapifyResult[] }
  return { results: fromGeoapify(body.results ?? []), provider: 'geoapify', attribution: OSM }
}

async function askPhoton(q: string, near: { lat: number; lng: number } | null, fetchFn: typeof fetch): Promise<PlacesAnswer> {
  const u = new URL('https://photon.komoot.io/api/')
  u.searchParams.set('q', q)
  u.searchParams.set('limit', '8')
  u.searchParams.set('lang', 'en')
  if (near) { u.searchParams.set('lat', String(near.lat)); u.searchParams.set('lon', String(near.lng)) }
  const r = await fetchFn(u.toString(), { headers: { 'user-agent': 'LotDaze (lotdaze.recd-it.app)' } })
  if (!r.ok) throw new Error(`photon ${r.status}`)
  const body = (await r.json()) as { features?: PhotonFeature[] }
  return { results: fromPhoton(body.features ?? []).slice(0, 6), provider: 'photon', attribution: OSM }
}

// ---------- the endpoint ----------
type EdgeCache = { match(req: Request): Promise<Response | undefined>; put(req: Request, res: Response): Promise<void> }

export async function handlePlaces(request: Request, env: PlacesEnv, fetchFn: typeof fetch = fetch,
                                   cache: EdgeCache | null = (globalThis as unknown as { caches?: { default: EdgeCache } }).caches?.default ?? null) {
  if (request.method !== 'GET') return json(405, { error: 'Use GET' })
  const url = new URL(request.url)
  const q = (url.searchParams.get('q') ?? '').replace(/\s+/g, ' ').trim()
  if (q.length < 3) return json(200, { results: [], provider: 'none', attribution: '' })
  if (q.length > 120) return json(400, { error: 'That’s too long to search' })
  const lat = Number(url.searchParams.get('lat'))
  const lng = Number(url.searchParams.get('lng'))
  // The town is rounded to ~1 km: enough to rank nearby results first, and it makes cached answers reusable.
  const near = Number.isFinite(lat) && Number.isFinite(lng) && url.searchParams.has('lat')
    ? { lat: Math.round(lat * 100) / 100, lng: Math.round(lng * 100) / 100 } : null

  if (!(await signedIn(request, env, fetchFn))) return json(401, { error: 'Sign in first' })

  const key = new Request(`https://places.cache/v1?q=${encodeURIComponent(q.toLowerCase())}&near=${near ? `${near.lat},${near.lng}` : ''}`)
  const hit = cache ? await cache.match(key) : undefined
  if (hit) return json(200, await hit.json(), 'private, max-age=300')

  let answer: PlacesAnswer
  try {
    answer = env.GEOAPIFY_KEY ? await askGeoapify(q, near, env.GEOAPIFY_KEY, fetchFn) : await askPhoton(q, near, fetchFn)
  } catch {
    try { answer = await askPhoton(q, near, fetchFn) } catch { return json(502, { error: 'Address search isn’t answering right now — type it in.' }) }
  }
  // The shared copy (kept a day under the made-up key) and the rider's copy (their browser keeps it 5 minutes).
  if (cache) await cache.put(key, json(200, answer, 'public, max-age=86400'))
  return json(200, answer, 'private, max-age=300')
}
