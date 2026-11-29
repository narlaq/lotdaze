import { describe, expect, it } from 'vitest'
import { collectLines, douglasPeucker, fmtDistance, simplifyLines, toGeometry, toGpx } from './route'

describe('collectLines', () => {
  it('takes lines from a FeatureCollection and drops points / bad coordinates', () => {
    const { lines, name } = collectLines({
      type: 'FeatureCollection',
      features: [
        { type: 'Feature', properties: { name: 'Sunday loop', time: 'x' },
          geometry: { type: 'LineString', coordinates: [[-85.123456789, 42.1, 250], [-85.2, 42.2], ['bad', 1]] } },
        { type: 'Feature', properties: {}, geometry: { type: 'Point', coordinates: [-85, 42] } }
      ]
    })
    expect(name).toBe('Sunday loop')
    expect(lines).toEqual([[[-85.12346, 42.1], [-85.2, 42.2]]])     // elevation dropped, rounded to ~1 m
  })
  it('accepts a bare geometry and multi-lines', () => {
    expect(collectLines({ type: 'MultiLineString', coordinates: [[[0, 0], [1, 1]], [[2, 2], [3, 3]]] }).lines).toHaveLength(2)
  })
})

describe('simplify', () => {
  it('keeps the ends and drops points on a straight line', () => {
    expect(douglasPeucker([[0, 0], [1, 1], [2, 2], [3, 3]], 0.01)).toEqual([[0, 0], [3, 3]])
  })
  it('keeps a real corner', () => {
    expect(douglasPeucker([[0, 0], [1, 0], [1, 1]], 0.01)).toEqual([[0, 0], [1, 0], [1, 1]])
  })
  it('fits a long wiggly route under the cap', () => {
    const line = Array.from({ length: 10000 }, (_, i) => [i * 0.0001, Math.sin(i / 10) * 0.001] as [number, number])
    const out = simplifyLines([line], 3000)
    expect(out[0].length).toBeLessThanOrEqual(3000)
    expect(out[0][0]).toEqual(line[0])
    expect(out[0].at(-1)).toEqual(line.at(-1))
  })
})

describe('toGpx', () => {
  it('writes a GPX track with lat/lon in the right order and escapes the name', () => {
    const gpx = toGpx(toGeometry([[[-85.6, 42.29], [-85.59, 42.3]]]), 'Lot <day> & loop')
    expect(gpx).toContain('<trkpt lat="42.29" lon="-85.6"/>')
    expect(gpx).toContain('<name>Lot &lt;day&gt; &amp; loop</name>')
  })
})

it('formats distance in miles', () => {
  expect(fmtDistance(3218.688)).toBe('2.0 mi')
  expect(fmtDistance(96560.64)).toBe('60 mi')
})
