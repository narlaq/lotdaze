import { describe, expect, it } from 'vitest'
import { eventLabel, eventToken, parseMessage, stillLinked, toSendable, unlink, type LinkedEvent } from './tokens'

describe('message tokens', () => {
  it('splits text, rider mentions and event chips', () => {
    const id = '0b3a7c2e-1d2f-4a5b-8c9d-0e1f2a3b4c5d'
    expect(parseMessage(`yo @cole.12oclock see {{event:${id}}} ok`)).toEqual([
      { kind: 'text', text: 'yo ' },
      { kind: 'rider', handle: 'cole.12oclock' },
      { kind: 'text', text: ' see ' },
      { kind: 'event', id },
      { kind: 'text', text: ' ok' }
    ])
  })
  it('plain text stays plain', () => expect(parseMessage('just text')).toEqual([{ kind: 'text', text: 'just text' }]))
})

describe('readable event links in the composer', () => {
  const a = '0b3a7c2e-1d2f-4a5b-8c9d-0e1f2a3b4c5d'
  const b = '1c4b8d3f-2e3a-4b6c-9d0e-1f2a3b4c5d6e'
  const linked: LinkedEvent[] = [{ label: '#Lot day', id: a }, { label: '#Lot day (Sun, Dec 15)', id: b }]

  it('names a second event with the same title by its day', () => {
    expect(eventLabel('Lot day', 'Sat, Dec 14', [])).toBe('#Lot day')
    expect(eventLabel('Lot day', 'Sun, Dec 15', [{ label: '#Lot day', id: a }])).toBe('#Lot day (Sun, Dec 15)')
  })

  it('sends tokens in place of the names, longest name first', () => {
    expect(toSendable('who is in for #Lot day and #Lot day (Sun, Dec 15)?', linked))
      .toBe(`who is in for ${eventToken(a)} and ${eventToken(b)}?`)
  })

  it('a name that was edited is just text', () => {
    expect(toSendable('who is in for #Lot dayz', [{ label: '#Lot day', id: a }])).toBe(`who is in for ${eventToken(a)}z`)
    expect(toSendable('who is in for #Lot da', [{ label: '#Lot day', id: a }])).toBe('who is in for #Lot da')
    expect(stillLinked('nothing linked here', linked)).toEqual([])
  })

  it('a sent message renders the event chip again', () => {
    expect(parseMessage(toSendable('see #Lot day', linked))).toEqual([{ kind: 'text', text: 'see ' }, { kind: 'event', id: a }])
  })

  it('the chip ✕ takes the name back out', () => {
    expect(unlink('see #Lot day there', '#Lot day')).toBe('see there')
  })
})
