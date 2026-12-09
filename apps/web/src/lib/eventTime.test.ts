import { describe, expect, it } from 'vitest'
import { endTimeProblem } from './eventTime'

describe('endTimeProblem', () => {
  it('is fine with no end, or no start yet', () => {
    expect(endTimeProblem('2026-12-13T13:00', '')).toBeNull()
    expect(endTimeProblem('', '2026-12-13T13:00')).toBeNull()
  })
  it('is fine when the end is after the start, including the next day', () => {
    expect(endTimeProblem('2026-12-13T13:00', '2026-12-13T13:01')).toBeNull()
    expect(endTimeProblem('2026-12-13T22:00', '2026-12-14T01:00')).toBeNull()
  })
  it('flags an end at the same time', () => {
    expect(endTimeProblem('2026-12-13T13:00', '2026-12-13T13:00')).toMatch(/same as the start/)
  })
  it('flags an end before the start — the usual slip is the right time on the wrong day', () => {
    expect(endTimeProblem('2026-12-13T22:00', '2026-12-13T01:00')).toMatch(/before the start/)
    expect(endTimeProblem('2026-12-13T13:00', '2026-12-12T18:00')).toMatch(/before the start/)
  })
})
