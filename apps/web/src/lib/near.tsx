// Where "near" is measured from, and how far. Home city / chosen city + range are remembered on this
// device. Device location is kept in memory only for this session — never written anywhere.
import { createContext, useContext, useState, type ReactNode } from 'react'
import type { NearOrigin } from './api'

type Saved = { origin: { kind: 'home' } | { kind: 'place'; placeId: number; label: string }; miles: number }
const KEY = 'lotdaze.near'
const load = (): Saved => {
  try { return JSON.parse(localStorage.getItem(KEY) ?? '') as Saved } catch { return { origin: { kind: 'home' }, miles: 25 } }
}

const Ctx = createContext<{ origin: NearOrigin; miles: number; setOrigin: (o: NearOrigin) => void; setMiles: (m: number) => void } | null>(null)

export function NearProvider({ children }: { children: ReactNode }) {
  const saved = load()
  const [origin, setOriginState] = useState<NearOrigin>(saved.origin)
  const [miles, setMilesState] = useState(saved.miles ?? 25)
  const persist = (o: NearOrigin, m: number) => {
    const keep: Saved['origin'] = o.kind === 'device' ? { kind: 'home' } : o   // never persist a device point
    localStorage.setItem(KEY, JSON.stringify({ origin: keep, miles: m }))
  }
  const setOrigin = (o: NearOrigin) => { setOriginState(o); persist(o, miles) }
  const setMiles = (m: number) => { setMilesState(m); persist(origin, m) }
  return <Ctx.Provider value={{ origin, miles, setOrigin, setMiles }}>{children}</Ctx.Provider>
}

export function useNear() {
  const v = useContext(Ctx)
  if (!v) throw new Error('useNear outside NearProvider')
  return v
}
