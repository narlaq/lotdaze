import { describe, expect, it } from 'vitest'
import { detailProblem, showDetail, switchKind } from './eventKinds'
import type { EventType, TypeDetail } from './api'

const kind = (over: Partial<EventType>): EventType => ({
  event_type_id: 1, code: 'LOT_DAY', name: 'Lot Day', is_moving: false, sort_order: 10, start_label: 'Starts', end_label: 'Ends',
  place_label: 'The lot', place_hint: null, spot_rules: 'hidden', uses_lot_permission: true, uses_route: false, uses_capacity: true,
  officials: 'optional', jobs: [], default_house_rules: 'Lot rules', blurb: null, ...over
})
const lot = kind({})
const charity = kind({ event_type_id: 8, code: 'CHARITY', spot_rules: 'open', uses_lot_permission: false, uses_capacity: false, default_house_rules: 'Ride rules' })
const track = kind({ event_type_id: 6, code: 'TRACK_DAY', spot_rules: 'none', uses_lot_permission: false, default_house_rules: 'Track rules' })
const field = (over: Partial<TypeDetail>): TypeDetail => ({ event_type_id: 8, key: 'riding_for', label: 'Riding for', kind: 'text', hint: null,
  is_required: false, follows_spot: false, sort_order: 10, ...over })
const fields = [field({ is_required: true }), field({ key: 'skill_level', event_type_id: 1 })]
const form = { type: 'LOT_DAY', houseRules: 'Lot rules', requiresRsvp: true, revealAt: '2026-12-12T18:00', spotId: 's1', saveSpot: true,
  capacity: '30', details: { skill_level: 'All levels' } }

describe('detailProblem', () => {
  it('needs required ones', () => expect(detailProblem(field({ is_required: true }), ' ')).toMatch(/Fill in/))
  it('checks links and amounts like the database does', () => {
    expect(detailProblem(field({ kind: 'url' }), 'gofundme')).toMatch(/https/)
    expect(detailProblem(field({ kind: 'url' }), 'https://gofund.me/x')).toBeNull()
    expect(detailProblem(field({ kind: 'money' }), '$1,150.50')).toBeNull()
    expect(detailProblem(field({ kind: 'money' }), 'a lot')).toMatch(/amount/)
  })
})

describe('showDetail', () => {
  it('reads amounts as money, 0 as free', () => {
    expect(showDetail('money', '0')).toBe('Free')
    expect(showDetail('money', '150')).toBe('$150')
    expect(showDetail('money', '12.5')).toBe('$12.50')
  })
})

describe('switchKind', () => {
  it('lot day → charity ride: rules follow, spot opens, no saved spot or cap, lot-day details go', () => {
    const f = switchKind(form, lot, charity, fields, 'create')
    expect(f).toMatchObject({ type: 'CHARITY', houseRules: 'Ride rules', requiresRsvp: false, spotId: '', saveSpot: false, capacity: '', details: {} })
  })
  it('keeps house rules the host wrote', () => {
    expect(switchKind({ ...form, houseRules: 'My own rules' }, lot, charity, fields, 'create').houseRules).toBe('My own rules')
  })
  it('editing keeps the event\'s own spot rules, unless the new kind has none', () => {
    expect(switchKind(form, lot, charity, fields, 'edit').requiresRsvp).toBe(true)
    expect(switchKind(form, lot, track, fields, 'edit')).toMatchObject({ requiresRsvp: false, revealAt: '' })
  })
})
