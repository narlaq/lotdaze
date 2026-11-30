// How a lot-permission status reads in the app (see 022_lot_permissions.sql).
//   confirmed         written OK, a permit, a rental or a public venue covers the event's day
//   confirmed_verbal  only a verbal OK covers it: it counts, but riders should know it can be pulled fast
//   expired           records exist but none covers the day (lapsed or revoked)
//   unconfirmed       nothing on file (we warn, never block)
//   not_applicable    moving events (ride-outs) — no badge
export type PermissionStatus = 'confirmed' | 'confirmed_verbal' | 'expired' | 'unconfirmed' | 'not_applicable'

export type PermissionBadge = { cls: 'ok' | 'warn'; icon: string; title: string; short: string; note: string }

export function permissionBadge(status: string | null | undefined): PermissionBadge | null {
  switch (status) {
    case 'confirmed':
      return { cls: 'ok', icon: '✓', title: 'Lot permission on file', short: '✓ Lot permission',
        note: 'The host has the owner’s OK for this date.' }
    case 'confirmed_verbal':
      return { cls: 'warn', icon: '✓', title: 'Verbal OK on file', short: '✓ Verbal OK',
        note: 'The owner said yes, but not in writing. It can be pulled quickly — respect the lot.' }
    case 'expired':
      return { cls: 'warn', icon: '!', title: 'Lot permission has expired', short: '! Permission expired',
        note: 'Hosts: getting the owner’s OK keeps lots open for everyone.' }
    case 'unconfirmed':
      return { cls: 'warn', icon: '!', title: 'No lot permission on file', short: '! No permission on file',
        note: 'Hosts: getting the owner’s OK keeps lots open for everyone.' }
    default:
      return null
  }
}

/** Both kinds of confirmed count as "on file" (host checklist, stats). */
export const hasPermission = (status: string | null | undefined) => status === 'confirmed' || status === 'confirmed_verbal'

export const PERMISSION_TYPES: { v: string; label: string; verbal?: boolean }[] = [
  { v: 'owner_written', label: 'Owner, in writing' },
  { v: 'manager_written', label: 'Manager, in writing' },
  { v: 'owner_verbal', label: 'Owner, verbal', verbal: true },
  { v: 'manager_verbal', label: 'Manager, verbal', verbal: true },
  { v: 'permit', label: 'City / park permit' },
  { v: 'rented', label: 'Rented it' },
  { v: 'public_venue', label: 'Public venue' }
]
export const permissionTypeLabel = (v?: string | null) => PERMISSION_TYPES.find((t) => t.v === v)?.label ?? v ?? ''

export const SPOT_KINDS = ['lot', 'shop', 'track', 'venue', 'meet_point', 'other'] as const
export const spotKindLabel = (v?: string | null) => (v === 'meet_point' ? 'Meet point' : v ? v[0].toUpperCase() + v.slice(1) : '')

/** Days from today (local) until a YYYY-MM-DD date; negative once past. */
export function daysUntil(date: string, today = new Date()) {
  const [y, m, d] = date.split('-').map(Number)
  const t = new Date(today.getFullYear(), today.getMonth(), today.getDate())
  return Math.round((new Date(y, m - 1, d).getTime() - t.getTime()) / 86400000)
}
