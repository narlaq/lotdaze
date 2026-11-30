// What the Enter key does in the chat box.
//  - Keyboard with a Shift key (computer): Enter sends, Shift+Enter starts a new line.
//  - Touch keyboard (phone): Enter starts a new line; the Send button sends. Phone keyboards have no
//    Shift+Enter, and their Enter also fires while a word is still being composed.
//  - Never while a word is still being composed (keyboards for accents, Chinese/Japanese, swipe typing).
export type EnterKey = { key: string; shiftKey: boolean; altKey?: boolean; ctrlKey?: boolean; metaKey?: boolean; isComposing?: boolean; keyCode?: number }

export function enterSends(e: EnterKey, touchKeyboard: boolean) {
  if (e.key !== 'Enter') return false
  if (e.isComposing || e.keyCode === 229) return false
  if (touchKeyboard) return false
  return !e.shiftKey && !e.altKey
}

/** Phones and tablets: the main pointer is a finger. */
export const hasTouchKeyboard = () =>
  typeof window !== 'undefined' && !!window.matchMedia?.('(pointer: coarse)').matches
