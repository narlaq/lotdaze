import { describe, expect, it } from 'vitest'
import { fromGeoapify, fromPhoton, handlePlaces, tokenExpiry } from './places'

const env = { SUPABASE_URL: 'https://db.example', GEOAPIFY_KEY: 'gk' }
const token = (exp: number) => `x.${btoa(JSON.stringify({ exp })).replace(/=+$/, '')}.y`
const req = (q: string, extra = '', headers: Record<string, string> = { authorization: `Bearer ${token(Date.now() / 1000 + 3600)}`, apikey: 'anon' }) =>
  new Request(`https://lotdaze.test/api/places?q=${encodeURIComponent(q)}${extra}`, { headers })

/** Fake upstreams: Supabase auth says yes/no; Geoapify and Photon answer or fail. */
function fakeNet(opts: { authOk?: boolean; geoapify?: 'ok' | 'fail'; photon?: 'ok' | 'fail' } = {}) {
  const calls: string[] = []
  const fetchFn = (async (input: string) => {
    const url = String(input)
    calls.push(url)
    if (url.includes('/auth/v1/user')) return new Response('{}', { status: opts.authOk === false ? 401 : 200 })
    if (url.includes('geoapify')) {
      if (opts.geoapify === 'fail') return new Response('quota', { status: 429 })
      return new Response(JSON.stringify({ results: [
        { name: 'Meijer', address_line1: '5121 S Westnedge Ave', address_line2: 'Portage, MI 49002, United States of America', lat: 42.2, lon: -85.59, country_code: 'us' },
        { address_line1: '6200 Lovers Ln', address_line2: 'Portage, MI 49002, United States of America', lat: 42.21, lon: -85.6, country_code: 'us' }
      ] }))
    }
    if (opts.photon === 'fail') return new Response('busy', { status: 503 })
    return new Response(JSON.stringify({ features: [
      { geometry: { coordinates: [-85.59, 42.2] }, properties: { name: 'Meijer', housenumber: '5121', street: 'South Westnedge Avenue', city: 'Portage', state: 'Michigan', postcode: '49002', countrycode: 'US' } },
      { geometry: { coordinates: [-79.4, 43.7] }, properties: { name: 'Meijer?', city: 'Toronto', countrycode: 'CA' } }
    ] }))
  }) as unknown as typeof fetch
  return { fetchFn, calls }
}

describe('handlePlaces', () => {
  it('asks Geoapify near the town and reads named places and plain addresses', async () => {
    const net = fakeNet()
    const r = await handlePlaces(req('meijer westn', '&lat=42.2012&lng=-85.5800'), env, net.fetchFn, null)
    const body = await r.json()
    expect(body.provider).toBe('geoapify')
    expect(body.results[0]).toEqual({ label: 'Meijer', address: '5121 S Westnedge Ave, Portage, MI 49002', lat: 42.2, lng: -85.59 })
    expect(body.results[1]).toMatchObject({ label: '6200 Lovers Ln', address: '6200 Lovers Ln, Portage, MI 49002' })
    expect(net.calls.find((c) => c.includes('geoapify'))).toContain('bias=proximity%3A-85.58%2C42.2')
  })
  it('falls back to Photon when Geoapify fails, and keeps US results only', async () => {
    const body = await (await handlePlaces(req('meijer'), env, fakeNet({ geoapify: 'fail' }).fetchFn, null)).json()
    expect(body.provider).toBe('photon')
    expect(body.results).toEqual([{ label: 'Meijer', address: '5121 South Westnedge Avenue, Portage, MI 49002', lat: 42.2, lng: -85.59 }])
  })
  it('uses Photon when there is no key', async () => {
    const body = await (await handlePlaces(req('meijer'), { SUPABASE_URL: env.SUPABASE_URL }, fakeNet().fetchFn, null)).json()
    expect(body.provider).toBe('photon')
  })
  it('says so plainly when neither answers', async () => {
    const r = await handlePlaces(req('meijer'), env, fakeNet({ geoapify: 'fail', photon: 'fail' }).fetchFn, null)
    expect(r.status).toBe(502)
  })
  it('signed-in riders only', async () => {
    expect((await handlePlaces(req('meijer', '', {}), env, fakeNet().fetchFn, null)).status).toBe(401)
    expect((await handlePlaces(req('meijer', '', { authorization: 'Bearer nope', apikey: 'a' }), env, fakeNet({ authOk: false }).fetchFn, null)).status).toBe(401)
  })
  it('needs 3 characters before it asks anyone', async () => {
    const net = fakeNet()
    const body = await (await handlePlaces(req('me'), env, net.fetchFn, null)).json()
    expect(body.results).toEqual([])
    expect(net.calls).toEqual([])
  })
  it('answers a repeat from the cache without asking again', async () => {
    const store = new Map<string, Response>()
    const cache = { match: async (r: Request) => store.get(r.url)?.clone(), put: async (r: Request, res: Response) => { store.set(r.url, res) } }
    const net = fakeNet()
    await handlePlaces(req('Meijer  Westnedge'), env, net.fetchFn, cache)
    const before = net.calls.filter((c) => c.includes('geoapify')).length
    const again = await (await handlePlaces(req('meijer westnedge'), env, net.fetchFn, cache)).json()
    expect(again.results[0].label).toBe('Meijer')
    expect(net.calls.filter((c) => c.includes('geoapify')).length).toBe(before)
  })
})

describe('parsing', () => {
  it('reads the expiry from a sign-in token', () => expect(tokenExpiry(token(1800000000))).toBe(1800000000000))
  it('drops results outside the US', () => {
    expect(fromGeoapify([{ name: 'X', address_line1: 'Y', lat: 1, lon: 2, country_code: 'ca' }])).toEqual([])
    expect(fromPhoton([{ geometry: { coordinates: [0, 0] }, properties: { countrycode: 'MX', name: 'Z' } }])).toEqual([])
  })
})
