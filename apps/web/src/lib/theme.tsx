// Light / Dark / System. Stored per device; "system" follows the phone's setting live.
import { createContext, useContext, useEffect, useState, type ReactNode } from 'react'

export type ThemeMode = 'light' | 'dark' | 'system'
const KEY = 'lotdaze.theme'
const media = () => window.matchMedia('(prefers-color-scheme: dark)')

function resolve(mode: ThemeMode): 'light' | 'dark' {
  return mode === 'system' ? (media().matches ? 'dark' : 'light') : mode
}

function apply(mode: ThemeMode) {
  const theme = resolve(mode)
  document.documentElement.dataset.theme = theme
  document.querySelector('meta[name="theme-color"]')?.setAttribute('content', theme === 'dark' ? '#121314' : '#F3F2EE')
}

const Ctx = createContext<{ mode: ThemeMode; resolved: 'light' | 'dark'; setMode: (m: ThemeMode) => void; toggle: () => void } | null>(null)

export function ThemeProvider({ children }: { children: ReactNode }) {
  const [mode, setModeState] = useState<ThemeMode>(() => (localStorage.getItem(KEY) as ThemeMode) || 'system')
  const [resolved, setResolved] = useState(() => resolve(mode))

  useEffect(() => {
    apply(mode)
    setResolved(resolve(mode))
    if (mode !== 'system') return
    const m = media()
    const onChange = () => { apply('system'); setResolved(resolve('system')) }
    m.addEventListener('change', onChange)
    return () => m.removeEventListener('change', onChange)
  }, [mode])

  const setMode = (m: ThemeMode) => { localStorage.setItem(KEY, m); setModeState(m) }
  const toggle = () => setMode(resolved === 'dark' ? 'light' : 'dark')
  return <Ctx.Provider value={{ mode, resolved, setMode, toggle }}>{children}</Ctx.Provider>
}

export function useTheme() {
  const v = useContext(Ctx)
  if (!v) throw new Error('useTheme outside ThemeProvider')
  return v
}
