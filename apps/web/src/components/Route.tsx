// Route pieces: what riders see on the event page, and the host's import box on the manage page.
import { lazy, Suspense, useRef, useState } from 'react'
import { useEventRoute, useSetRoute, type RouteGeometry } from '../lib/api'
import { errText } from '../lib/format'
import { detectPlatform, navigateUrl } from '../lib/location'
import { downloadGpx, fmtDistance, linesOf, parseRouteFile } from '../lib/route'

const RouteMap = lazy(() => import('./RouteMap'))
const MapBox = ({ geometry }: { geometry: RouteGeometry }) => (
  <Suspense fallback={<div className="route-map" style={{ height: 260 }} />}><RouteMap geometry={geometry} /></Suspense>
)

/** Rider view. Renders nothing unless the database lets this rider see the route (same rule as the spot). */
export function RouteCard({ eventId, title, routeUrl, hidden }: { eventId: string; title: string; routeUrl?: string | null; hidden?: boolean }) {
  const route = useEventRoute(eventId)
  const r = route.data
  if (hidden || !r) return routeUrl && !hidden ? <a href={routeUrl} className="small" target="_blank" rel="noopener">Ride route (link)</a> : null
  const [lon, lat] = linesOf(r.geometry)[0][0]
  const toStart = navigateUrl({ lat, lng: lon, label: 'Route start', address: null }, detectPlatform())
  return (
    <section className="stack" aria-label="Route">
      <div className="row" style={{ justifyContent: 'space-between' }}>
        <h2 className="label">Route</h2>
        <span className="small"><b>{fmtDistance(r.distance_m)}</b>{r.name ? <span className="muted"> · {r.name}</span> : null}</span>
      </div>
      <MapBox geometry={r.geometry} />
      <div className="row">
        <button className="btn grow" onClick={() => downloadGpx(r.geometry, r.name ?? title)}>Download GPX</button>
        {toStart && <a href={toStart} className="btn grow">To the start</a>}
      </div>
      <span className="tiny muted">Open the GPX in your nav app (Kurviger, OsmAnd, Garmin…) for turn-by-turn.
        {routeUrl && <> Host’s link: <a href={routeUrl} target="_blank" rel="noopener">open</a>.</>}</span>
    </section>
  )
}

/** Host view: import a GPX / KML / GeoJSON, preview it, save, replace or remove. */
export function RouteEditor({ eventId }: { eventId: string }) {
  const route = useEventRoute(eventId)
  const save = useSetRoute()
  const input = useRef<HTMLInputElement>(null)
  const [draft, setDraft] = useState<{ geometry: RouteGeometry; name: string; source: string } | null>(null)
  const [err, setErr] = useState<string | null>(null)
  const current = route.data

  const pick = async (f?: File) => {
    setErr(null)
    if (!f) return
    if (f.size > 15 * 1024 * 1024) return setErr('That file is too big (15 MB max)')
    try {
      const p = await parseRouteFile(f)
      setDraft({ geometry: p.geometry, name: p.name ?? f.name.replace(/\.[^.]+$/, ''), source: p.source })
    } catch (e) { setErr(errText(e)) }
    if (input.current) input.current.value = ''
  }
  const shown = draft?.geometry ?? current?.geometry

  return (
    <section className="card stack" aria-label="Route">
      <div className="row" style={{ justifyContent: 'space-between' }}>
        <b>Ride route</b>
        {current && !draft && <span className="small">{fmtDistance(current.distance_m)}</span>}
      </div>
      {!current && !draft && (
        <span className="small muted">Optional. Plan the loop in <a href="https://kurviger.com" target="_blank" rel="noopener">Kurviger</a> (or any
          map app) → Export → GPX → upload it here. Riders see it only when they can see the spot, and can download it for their nav app.</span>
      )}
      {shown && <Suspense fallback={null}><MapBox geometry={shown} /></Suspense>}
      {draft && (
        <>
          <label className="field"><span className="small muted">Name</span>
            <input className="input" value={draft.name} maxLength={120} onChange={(e) => setDraft({ ...draft, name: e.target.value })} /></label>
          <div className="row">
            <button className="btn grow" onClick={() => setDraft(null)}>Cancel</button>
            <button className="btn ink grow" disabled={save.isPending}
              onClick={() => save.mutate({ eventId, ...draft }, { onSuccess: () => setDraft(null) })}>Save route</button>
          </div>
        </>
      )}
      {!draft && (
        <div className="row">
          <button className="btn grow" onClick={() => input.current?.click()}>{current ? 'Replace' : 'Import GPX / KML / GeoJSON'}</button>
          {current && <button className="btn grow" disabled={save.isPending} onClick={() => save.mutate({ eventId, geometry: null })}>Remove</button>}
        </div>
      )}
      <input ref={input} type="file" accept=".gpx,.kml,.geojson,.json,application/gpx+xml,application/geo+json" hidden
        onChange={(e) => pick(e.target.files?.[0])} />
      {(err || save.error) && <p className="error" role="alert" style={{ margin: 0 }}>{err ?? errText(save.error)}</p>}
    </section>
  )
}
