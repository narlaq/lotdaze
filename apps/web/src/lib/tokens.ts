// Message tokens. The composer inserts these; the thread renders them as chips:
//   {{event:<uuid>}}  -> event chip with inline RSVP (only if the reader may see the event)
//   @handle           -> rider chip
// Nothing here grants access: an event chip for an event you can't see renders as "unavailable".

export type Part =
  | { kind: 'text'; text: string }
  | { kind: 'event'; id: string }
  | { kind: 'rider'; handle: string }

const RE = /\{\{event:([0-9a-f-]{36})\}\}|@([A-Za-z0-9_.]{3,30})/g

export function parseMessage(body: string): Part[] {
  const parts: Part[] = []
  let last = 0
  for (const m of body.matchAll(RE)) {
    const i = m.index ?? 0
    if (i > last) parts.push({ kind: 'text', text: body.slice(last, i) })
    if (m[1]) parts.push({ kind: 'event', id: m[1] })
    else parts.push({ kind: 'rider', handle: m[2] })
    last = i + m[0].length
  }
  if (last < body.length) parts.push({ kind: 'text', text: body.slice(last) })
  return parts
}

export const eventToken = (id: string) => `{{event:${id}}}`
