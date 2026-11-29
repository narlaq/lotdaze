// Route files → one clean line for the database, and back out to GPX for riders' nav apps.
// Plan the loop in Kurviger (or GraphHopper Maps, openrouteservice, openstreetmap.org…), export it,
// upload it here. We keep only the line: no timestamps, speeds, names of places, or device info.
import { gpx as gpxToGeo, kml as kmlToGeo } from '@tmcw/togeojson'
import type { RouteGeometry } from './api'

type Pt = [number, number]                 // [longitude, latitude] — GeoJSON order
export const MAX_POINTS = 3000             // plenty for a ride; the database allows up to 5000

/** Read a .gpx / .kml / .geojson / .json file into a single line geometry. */
export async function parseRouteFile(file: File): Promise<{ geometry: RouteGeometry; name: string | null; source: string }> {
  const text = await file.text()
  const ext = file.name.toLowerCase().split('.').pop() ?? ''
  let gj: unknown
  let source = ext
  if (ext === 'gpx' || ext === 'kml' || text.trimStart().startsWith('<')) {
    const doc = new DOMParser().parseFromString(text, 'application/xml')
    if (doc.getElementsByTagName('parsererror').length) throw new Error('That file isn’t valid GPX/KML')
    const isKml = ext === 'kml' || doc.documentElement.nodeName.toLowerCase() === 'kml'
    gj = isKml ? kmlToGeo(doc) : gpxToGeo(doc)
    source = isKml ? 'kml' : 'gpx'
  } else {
    try { gj = JSON.parse(text) } catch { throw new Error('That file isn’t GPX, KML or GeoJSON') }
    source = 'geojson'
  }
  const { lines, name } = collectLines(gj)
  if (!lines.length) throw new Error('No route line found in that file (waypoints alone aren’t a route)')
  return { geometry: toGeometry(simplifyLines(lines, MAX_POINTS)), name, source }
}

/** Pull every line out of any GeoJSON object (tracks preferred over planned routes in GPX). */
export function collectLines(gj: unknown): { lines: Pt[][]; name: string | null } {
  const lines: Pt[][] = []
  let name: string | null = null
  const clean = (cs: unknown): Pt[] =>
    Array.isArray(cs) ? cs.filter((c) => Array.isArray(c) && Number.isFinite(c[0]) && Number.isFinite(c[1]))
      .map((c) => [round(c[0]), round(c[1])] as Pt) : []
  const visitGeom = (g: { type?: string; coordinates?: unknown; geometries?: unknown[] } | null | undefined) => {
    if (!g) return
    if (g.type === 'LineString') lines.push(clean(g.coordinates))
    else if (g.type === 'MultiLineString' && Array.isArray(g.coordinates)) g.coordinates.forEach((c) => lines.push(clean(c)))
    else if (g.type === 'GeometryCollection') g.geometries?.forEach((x) => visitGeom(x as never))
  }
  const visit = (o: { type?: string; features?: unknown[]; geometry?: unknown; properties?: { name?: unknown } }) => {
    if (o?.type === 'FeatureCollection') o.features?.forEach((f) => visit(f as never))
    else if (o?.type === 'Feature') {
      if (!name && typeof o.properties?.name === 'string') name = o.properties.name.slice(0, 120)
      visitGeom(o.geometry as never)
    } else visitGeom(o as never)
  }
  visit(gj as never)
  return { lines: lines.filter((l) => l.length >= 2), name }
}

const round = (n: number) => Math.round(n * 1e5) / 1e5      // ~1 m; GPS isn't better than that

/** Thin out points (Douglas–Peucker) until the whole route fits in `max` points. */
export function simplifyLines(lines: Pt[][], max: number): Pt[][] {
  const total = () => out.reduce((n, l) => n + l.length, 0)
  let out = lines
  let tol = 0.00001                                               // ~1 m in degrees
  while (total() > max && tol < 1) {
    out = lines.map((l) => douglasPeucker(l, tol))
    tol *= 2
  }
  return out
}

export function douglasPeucker(pts: Pt[], tol: number): Pt[] {
  if (pts.length <= 2) return pts
  const keep = new Uint8Array(pts.length)
  keep[0] = keep[pts.length - 1] = 1
  const stack: [number, number][] = [[0, pts.length - 1]]
  while (stack.length) {
    const [a, b] = stack.pop()!
    let maxD = 0, idx = -1
    for (let i = a + 1; i < b; i++) {
      const d = segDist(pts[i], pts[a], pts[b])
      if (d > maxD) { maxD = d; idx = i }
    }
    if (idx > 0 && maxD > tol) { keep[idx] = 1; stack.push([a, idx], [idx, b]) }
  }
  return pts.filter((_, i) => keep[i])
}

function segDist(p: Pt, a: Pt, b: Pt) {
  const dx = b[0] - a[0], dy = b[1] - a[1]
  const len = dx * dx + dy * dy
  const t = len ? Math.max(0, Math.min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / len)) : 0
  return Math.hypot(p[0] - (a[0] + t * dx), p[1] - (a[1] + t * dy))
}

export const toGeometry = (lines: Pt[][]): RouteGeometry =>
  lines.length === 1 ? { type: 'LineString', coordinates: lines[0] } : { type: 'MultiLineString', coordinates: lines }

export const linesOf = (g: RouteGeometry): number[][][] => (g.type === 'LineString' ? [g.coordinates] : g.coordinates)

/** GPX 1.1 track — opens in Kurviger, OsmAnd, Garmin, Calimoto, Organic Maps… */
export function toGpx(g: RouteGeometry, name: string): string {
  const esc = (s: string) => s.replace(/[<>&'"]/g, (c) => ({ '<': '&lt;', '>': '&gt;', '&': '&amp;', "'": '&apos;', '"': '&quot;' })[c]!)
  const segs = linesOf(g).map((l) =>
    `    <trkseg>\n${l.map(([lon, lat]) => `      <trkpt lat="${lat}" lon="${lon}"/>`).join('\n')}\n    </trkseg>`).join('\n')
  return `<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="LotDaze" xmlns="http://www.topografix.com/GPX/1/1">
  <trk>
    <name>${esc(name)}</name>
${segs}
  </trk>
</gpx>
`
}

export function downloadGpx(g: RouteGeometry, name: string) {
  const blob = new Blob([toGpx(g, name)], { type: 'application/gpx+xml' })
  const a = document.createElement('a')
  a.href = URL.createObjectURL(blob)
  a.download = `${name.replace(/[^\w\- ]+/g, '').trim().replace(/\s+/g, '-') || 'route'}.gpx`
  document.body.appendChild(a)
  a.click()
  a.remove()
  setTimeout(() => URL.revokeObjectURL(a.href), 5000)
}

export const fmtDistance = (m: number) => `${(m / 1609.344).toFixed(m < 16093 ? 1 : 0)} mi`
