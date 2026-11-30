// Dates and times in the rider's local time zone.
const day = new Intl.DateTimeFormat(undefined, { weekday: 'short', month: 'short', day: 'numeric' })
const date = new Intl.DateTimeFormat(undefined, { month: 'short', day: 'numeric', year: 'numeric' })
const time = new Intl.DateTimeFormat(undefined, { hour: 'numeric', minute: '2-digit' })
const dayTime = new Intl.DateTimeFormat(undefined, { weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' })

export const fmtDay = (iso: string) => day.format(new Date(iso))
/** "May 2, 2026" — for records that span years (Proper BoltStack). */
export const fmtDate = (iso: string) => date.format(new Date(iso))
/** A calendar date from the database ("2026-08-22") — no time zone shift. */
export const fmtDateOnly = (ymd: string) => {
  const [y, m, d] = ymd.split('-').map(Number)
  return date.format(new Date(y, m - 1, d))
}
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
  if (e && typeof e === 'object' && 'message' in e) {
    const m = String((e as { message: unknown }).message)
    // The browser's words when a request never reached the server (Chrome / Safari / Firefox).
    if (/^(TypeError: )?(Failed to fetch|Load failed|NetworkError)/i.test(m)) return 'Couldn’t reach LotDaze. Check your signal and try again.'
    return m
  }
  return 'Something went wrong'
}

const rel = new Intl.RelativeTimeFormat(undefined, { numeric: 'auto' })
/** "in 3 days", "tomorrow", "2 hours ago" — for countdowns on the host page. */
export function fromNow(iso: string, now = new Date()) {
  const mins = Math.round((new Date(iso).getTime() - now.getTime()) / 60000)
  const abs = Math.abs(mins)
  if (abs < 60) return rel.format(mins, 'minute')
  if (abs < 60 * 36) return rel.format(Math.round(mins / 60), 'hour')
  return rel.format(Math.round(mins / 1440), 'day')
}

/** ISO time → "2026-12-06T13:00" for <input type="datetime-local">, in the phone's own time zone. */
export function toLocalInput(iso: string | Date | null | undefined) {
  if (!iso) return ''
  const d = new Date(iso)
  const p = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`
}
/** The other way: datetime-local string → ISO (undefined when empty). */
export const fromLocalInput = (local: string) => (local ? new Date(local).toISOString() : undefined)
