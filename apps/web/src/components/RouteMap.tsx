// Shows a route on a map. Map: MapLibre GL (open source) with OpenFreeMap tiles built from
// OpenStreetMap — no API key, no account, no cookies, no Google. Loaded only when a route is on
// screen (see the lazy import in EventPage), so the rest of the app stays light.
// Note: the tile server sees which area is being viewed. If that ever matters more, self-host
// Protomaps tiles on Cloudflare R2 and change STYLE below — nothing else needs to change.
import { useEffect, useRef } from 'react'
import { LngLatBounds, Map as MlMap, Marker } from 'maplibre-gl'
import 'maplibre-gl/dist/maplibre-gl.css'
import type { RouteGeometry } from '../lib/api'
import { linesOf } from '../lib/route'
import { useTheme } from '../lib/theme'

const BLANK = (dark: boolean) => ({
  version: 8 as const, sources: {},
  layers: [{ id: 'bg', type: 'background' as const, paint: { 'background-color': dark ? '#1B1D1F' : '#ECEBE6' } }]
})
const STYLE = { light: 'https://tiles.openfreemap.org/styles/positron', dark: 'https://tiles.openfreemap.org/styles/dark' }

export default function RouteMap({ geometry, height = 260 }: { geometry: RouteGeometry; height?: number }) {
  const box = useRef<HTMLDivElement>(null)
  const { resolved } = useTheme()

  useEffect(() => {
    if (!box.current) return
    const lines = linesOf(geometry)
    const bounds = new LngLatBounds()
    lines.flat().forEach(([lon, lat]) => bounds.extend([lon, lat]))
    const map = new MlMap({
      container: box.current,
      style: STYLE[resolved === 'dark' ? 'dark' : 'light'],
      bounds, fitBoundsOptions: { padding: 28 },
      attributionControl: { compact: true },
      cooperativeGestures: true,                  // one finger scrolls the page, two move the map
      dragRotate: false, pitchWithRotate: false
    })
    // If the map style can't load (offline, tile service down), fall back to the light style, then to a
    // plain background — the route line itself is our data, so it still shows.
    const fallbacks = [...(resolved === 'dark' ? [STYLE.light] : []), BLANK(resolved === 'dark')]
    map.on('error', () => {
      if (!map.isStyleLoaded() && fallbacks.length) map.setStyle(fallbacks.shift()!)
    })
    const ink = resolved === 'dark' ? '#F5C842' : '#1B1C1E'
    map.on('style.load', () => {
      if (map.getSource('route')) return
      map.addSource('route', { type: 'geojson', data: { type: 'Feature', properties: {}, geometry } })
      map.addLayer({ id: 'route-casing', type: 'line', source: 'route',
        paint: { 'line-color': resolved === 'dark' ? '#121314' : '#FFFFFF', 'line-width': 8 }, layout: { 'line-cap': 'round', 'line-join': 'round' } })
      map.addLayer({ id: 'route-line', type: 'line', source: 'route',
        paint: { 'line-color': ink, 'line-width': 4.5 }, layout: { 'line-cap': 'round', 'line-join': 'round' } })
    })
    const start = lines[0][0]
    new Marker({ color: '#F2C230' }).setLngLat([start[0], start[1]]).addTo(map)
    return () => map.remove()
  }, [geometry, resolved])

  return <div ref={box} className="route-map" style={{ height }} role="img" aria-label="Map of the route" />
}
