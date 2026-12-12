import { describe, expect, it, vi } from 'vitest'
import { deviceLabel, explainSubscribeError } from './push'

// These helpers never touch the database; a stand-in client keeps the real one (which needs env vars) out.
vi.mock('./supabase', () => ({ supabase: {} }))

describe('turning notifications on', () => {
  it('turns Brave’s refusal into the setting to change', () => {
    const e = new DOMException('Registration failed - push service error', 'AbortError')
    expect(explainSubscribeError(e, true)).toMatch(/brave:\/\/settings\/privacy/)
    expect(explainSubscribeError(e, false)).toMatch(/hosts file/)
    expect(explainSubscribeError(new Error('something else'), true)).toBe('something else')
  })
  it('names the device', () => {
    expect(deviceLabel('Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36')).toBe('Windows · Chrome')
    expect(deviceLabel('Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1')).toBe('iPhone · Safari')
  })
})
