import { describe, expect, it } from 'vitest'
import { detectPlatform, navigateUrl, roundPoint, wazeUrl } from './location'

describe('device location is rounded before use', () => {
  it('rounds to 2 decimals (~1 km)', () => {
    expect(roundPoint({ lat: 42.2011534, lng: -85.5800987 })).toEqual({ lat: 42.2, lng: -85.58 })
  })
})

describe('navigate links open the rider’s own maps app', () => {
  const spot = { lat: 42.2412, lng: -85.5874, label: 'Old Kmart lot' }
  it('iPhone -> Apple Maps', () => expect(navigateUrl(spot, 'ios')).toBe('https://maps.apple.com/?daddr=42.2412%2C-85.5874'))
  it('Android -> default nav app via geo:', () => expect(navigateUrl(spot, 'android')).toBe('geo:42.2412,-85.5874?q=42.2412,-85.5874(Old%20Kmart%20lot)'))
  it('desktop -> OpenStreetMap, not Google', () => expect(navigateUrl(spot, 'other')).toContain('openstreetmap.org/directions'))
  it('Waze', () => expect(wazeUrl(spot)).toBe('https://waze.com/ul?ll=42.2412,-85.5874&navigate=yes'))
  it('falls back to the address when there are no coordinates', () =>
    expect(navigateUrl({ address: '123 Westnedge Ave, Portage' }, 'ios')).toBe('https://maps.apple.com/?daddr=123%20Westnedge%20Ave%2C%20Portage'))
  it('nothing to open = no link (hidden spot)', () => {
    expect(navigateUrl({ lat: null, lng: null, address: null }, 'ios')).toBeNull()
    expect(wazeUrl({})).toBeNull()
  })
  it('detects platforms', () => {
    expect(detectPlatform('Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)', 5)).toBe('ios')
    expect(detectPlatform('Mozilla/5.0 (Linux; Android 15; Pixel 9)', 5)).toBe('android')
    expect(detectPlatform('Mozilla/5.0 (Windows NT 10.0; Win64; x64)', 0)).toBe('other')
  })
})
