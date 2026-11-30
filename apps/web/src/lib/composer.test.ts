import { describe, expect, it } from 'vitest'
import { enterSends } from './composer'
import { snippet } from './tokens'

describe('enterSends', () => {
  const enter = { key: 'Enter', shiftKey: false }
  it('Enter sends on a computer', () => expect(enterSends(enter, false)).toBe(true))
  it('Shift+Enter is a new line', () => expect(enterSends({ ...enter, shiftKey: true }, false)).toBe(false))
  it('a phone keyboard never sends on Enter', () => expect(enterSends(enter, true)).toBe(false))
  it('not while a word is being composed', () => {
    expect(enterSends({ ...enter, isComposing: true }, false)).toBe(false)
    expect(enterSends({ ...enter, keyCode: 229 }, false)).toBe(false)
  })
  it('other keys do nothing', () => expect(enterSends({ key: 'a', shiftKey: false }, false)).toBe(false))
})

describe('snippet', () => {
  it('spells out chips and folds lines', () => {
    expect(snippet('yo @ace_wheelies\nsee {{event:11111111-2222-3333-4444-555555555555}}')).toBe('yo @ace_wheelies see #event')
  })
  it('cuts long messages', () => {
    const s = snippet('x'.repeat(200), 20)
    expect(s.length).toBe(20)
    expect(s.endsWith('…')).toBe(true)
  })
})

import { fmtDateOnly } from './format'
describe('fmtDateOnly', () => {
  it('shows the calendar date as stored, whatever the time zone', () => {
    expect(fmtDateOnly('2026-08-22')).toMatch(/22/)
  })
})
