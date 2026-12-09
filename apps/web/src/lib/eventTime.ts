// Live checks on an event's times, as the host picks them (EventForm). The database has the same
// rule (event: ends_at > starts_at, migration 003); this catches it while typing instead of on Post.

/** What's wrong with the end time, or null when it's fine (or not set yet). Inputs are datetime-local strings. */
export function endTimeProblem(start: string, end: string): string | null {
  if (!start || !end) return null
  const s = new Date(start).getTime()
  const e = new Date(end).getTime()
  if (Number.isNaN(s) || Number.isNaN(e)) return null
  if (e === s) return 'The end is the same as the start — pick a later end time.'
  if (e < s) return 'The end is before the start — pick a later end time.'
  return null
}
