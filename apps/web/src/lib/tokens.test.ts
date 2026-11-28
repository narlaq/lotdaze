import { describe, expect, it } from 'vitest'
import { parseMessage } from './tokens'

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
