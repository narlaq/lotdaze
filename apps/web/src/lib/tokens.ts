// Message tokens. The thread renders them as chips:
//   {{event:<uuid>}}  -> event chip with inline RSVP (only if the reader may see the event)
//   @handle           -> rider chip
// Nothing here grants access: an event chip for an event you can't see renders as "unavailable".
//
// The composer never shows a token. Picking an event puts its name in the box ("#Sunday stoppie session")
// and remembers which event that name means (a LinkedEvent). On send, toSendable() swaps each name that's
// still in the text for its token. Delete or retype the name and it's just text again.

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

/** A message as plain text (chips spelled out), for the quote preview. */
export function plainText(body: string) {
  return parseMessage(body).map((p) => (p.kind === 'text' ? p.text : p.kind === 'rider' ? `@${p.handle}` : '#event')).join('')
}

/** The first line or so of a message, for a quote. */
export function snippet(body: string, max = 90) {
  const t = plainText(body).replace(/\s+/g, ' ').trim()
  return t.length > max ? t.slice(0, max - 1).trimEnd() + '…' : t
}

// ---------- the composer's readable event links ----------
export type LinkedEvent = { label: string; id: string }

/** "#Title" — or "#Title (Sat, Dec 14)" if another linked event already has that name. */
export function eventLabel(title: string, day: string, linked: LinkedEvent[]): string {
  const plain = `#${title.trim()}`
  return linked.some((l) => l.label === plain) ? `${plain} (${day})` : plain
}

/** The linked events whose name is still somewhere in the text (one per event). */
export function stillLinked(text: string, linked: LinkedEvent[]): LinkedEvent[] {
  const seen = new Set<string>()
  return linked.filter((l) => text.includes(l.label) && !seen.has(l.id) && seen.add(l.id))
}

/** The text as it's sent: each linked name becomes its {{event:…}} token. Longest names first,
 *  so "#Lot day" can't eat the start of "#Lot day (Sun, Dec 15)". */
export function toSendable(text: string, linked: LinkedEvent[]): string {
  return [...stillLinked(text, linked)]
    .sort((a, b) => b.label.length - a.label.length)
    .reduce((out, l) => out.split(l.label).join(eventToken(l.id)), text)
}

/** Take a linked name back out of the text (the ✕ on its chip). */
export function unlink(text: string, label: string): string {
  return text.split(label).join('').replace(/ {2,}/g, ' ').replace(/^ /, '')
}
