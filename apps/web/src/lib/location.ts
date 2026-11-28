// Location helpers. Two rules:
//  1. A rider's device position is rounded to 2 decimals (~1 km) BEFORE it leaves this file, and is
//     never stored — not in the database, not in localStorage.
//  2. Navigate links are only built from a spot the database already decided this rider may see.

export type Point = { lat: number; lng: number }

export const roundCoord = (n: number) => Math.round(n * 100) / 100

export function roundPoint(p: Point): Point {
  return { lat: roundCoord(p.lat), lng: roundCoord(p.lng) }
}

/** Ask the phone for its position (only call this from a tap). Resolves rounded. */
export function getRoundedPosition(): Promise<Point> {
  return new Promise((resolve, reject) => {
    if (!('geolocation' in navigator)) return reject(new Error('This device has no location service'))
    navigator.geolocation.getCurrentPosition(
      (pos) => resolve(roundPoint({ lat: pos.coords.latitude, lng: pos.coords.longitude })),
      (err) => reject(new Error(err.code === err.PERMISSION_DENIED ? 'Location permission was declined' : 'Could not get your location')),
      { enableHighAccuracy: false, timeout: 10000, maximumAge: 10 * 60 * 1000 }
    )
  })
}

export type Platform = 'ios' | 'android' | 'other'

export function detectPlatform(ua = navigator.userAgent, touchPoints = navigator.maxTouchPoints ?? 0): Platform {
  if (/iPad|iPhone|iPod/.test(ua) || (/Macintosh/.test(ua) && touchPoints > 1)) return 'ios'
  if (/Android/.test(ua)) return 'android'
  return 'other'
}

export type NavTarget = { lat?: number | null; lng?: number | null; label?: string | null; address?: string | null }

/** Link that opens the rider's own maps app. Coordinates preferred; address as a fallback. */
export function navigateUrl(t: NavTarget, platform: Platform): string | null {
  const hasPoint = t.lat != null && t.lng != null
  const q = hasPoint ? `${t.lat},${t.lng}` : t.address?.trim()
  if (!q) return null
  const label = encodeURIComponent(t.label ?? 'Spot')
  switch (platform) {
    case 'ios':
      return `https://maps.apple.com/?daddr=${encodeURIComponent(q)}`
    case 'android':
      return hasPoint ? `geo:${q}?q=${q}(${label})` : `geo:0,0?q=${encodeURIComponent(q)}`
    default: // desktop: OpenStreetMap directions (no Google)
      return hasPoint
        ? `https://www.openstreetmap.org/directions?to=${encodeURIComponent(q)}`
        : `https://www.openstreetmap.org/search?query=${encodeURIComponent(q)}`
  }
}

export function wazeUrl(t: NavTarget): string | null {
  if (t.lat != null && t.lng != null) return `https://waze.com/ul?ll=${t.lat},${t.lng}&navigate=yes`
  if (t.address?.trim()) return `https://waze.com/ul?q=${encodeURIComponent(t.address.trim())}&navigate=yes`
  return null
}
