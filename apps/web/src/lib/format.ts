// Dates and times in the rider's local time zone.
const day = new Intl.DateTimeFormat(undefined, { weekday: 'short', month: 'short', day: 'numeric' })
const time = new Intl.DateTimeFormat(undefined, { hour: 'numeric', minute: '2-digit' })
const dayTime = new Intl.DateTimeFormat(undefined, { weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' })

export const fmtDay = (iso: string) => day.format(new Date(iso))
export const fmtTime = (iso: string) => time.format(new Date(iso))
export const fmtDayTime = (iso: string) => dayTime.format(new Date(iso))
export const dayKey = (iso: string) => new Date(iso).toDateString()

export function initials(handle?: string | null) {
  if (!handle) return '?'
  const parts = handle.replace(/[^A-Za-z0-9]+/g, ' ').trim().split(' ')
  return ((parts[0]?.[0] ?? '') + (parts[1]?.[0] ?? parts[0]?.[1] ?? '')).toUpperCase()
}

/** Turn a database error into something a rider can read. */
export function errText(e: unknown) {
  if (e && typeof e === 'object' && 'message' in e) return String((e as { message: unknown }).message)
  return 'Something went wrong'
}
