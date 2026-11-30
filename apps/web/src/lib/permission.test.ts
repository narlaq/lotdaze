import { describe, expect, it } from 'vitest'
import { daysUntil, hasPermission, permissionBadge } from './permission'

describe('permissionBadge', () => {
  it('written permission is the strong badge', () => {
    expect(permissionBadge('confirmed')).toMatchObject({ cls: 'ok', title: 'Lot permission on file' })
  })
  it('verbal permission is the weaker Verbal OK', () => {
    expect(permissionBadge('confirmed_verbal')).toMatchObject({ cls: 'warn', title: 'Verbal OK on file' })
  })
  it('keeps the warning when nothing is on file', () => {
    expect(permissionBadge('unconfirmed')?.title).toBe('No lot permission on file')
    expect(permissionBadge('expired')?.title).toBe('Lot permission has expired')
  })
  it('no badge for ride-outs or unknown', () => {
    expect(permissionBadge('not_applicable')).toBeNull()
    expect(permissionBadge(null)).toBeNull()
  })
  it('both confirmed kinds count as on file', () => {
    expect(hasPermission('confirmed')).toBe(true)
    expect(hasPermission('confirmed_verbal')).toBe(true)
    expect(hasPermission('expired')).toBe(false)
  })
})

describe('daysUntil', () => {
  const today = new Date(2026, 10, 29, 22, 30)
  it('counts calendar days, not hours', () => {
    expect(daysUntil('2026-11-30', today)).toBe(1)
    expect(daysUntil('2026-12-13', today)).toBe(14)
    expect(daysUntil('2026-11-29', today)).toBe(0)
    expect(daysUntil('2026-11-28', today)).toBe(-1)
  })
})
