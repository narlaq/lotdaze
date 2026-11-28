// The street details: spray underline, stickers, tagged empty states. Decoration only — never
// put information a rider needs to read only in here.
import type { ReactNode } from 'react'

export function Spray({ width = 120 }: { width?: number }) {
  const w = width
  const d = `M3 6 C ${w * 0.25} 3, ${w * 0.6} 9, ${w - 4} 4`
  return (
    <svg className="spray" width={w} height={18} viewBox={`0 0 ${w} 18`} aria-hidden="true">
      <path d={d} style={{ stroke: 'var(--paint)', strokeWidth: 6, fill: 'none', strokeLinecap: 'round' }} />
      <path d={d} style={{ stroke: 'var(--paint)', strokeWidth: 11, fill: 'none', strokeLinecap: 'round', opacity: 0.18 }} />
      <path d={`M${w * 0.7} 7 v8`} style={{ stroke: 'var(--paint)', strokeWidth: 2.2, strokeLinecap: 'round' }} />
      <circle cx={w * 0.7} cy={16} r={1.8} style={{ fill: 'var(--paint)' }} />
    </svg>
  )
}

export function Title({ children, size = 'lg', spray = 120 }: { children: ReactNode; size?: 'xl' | 'lg' | 'md'; spray?: number | false }) {
  return (
    <div>
      <h1 className={`tag ${size}`}>{children}</h1>
      {spray !== false && <Spray width={spray} />}
    </div>
  )
}

const PLATE: Record<string, string> = { LOT_DAY: 'lot', SHOW: 'lot', BIKE_NIGHT: 'lot', RIDE_OUT: 'ride', CHARITY: 'ride' }
export function TypeSticker({ code, name }: { code?: string | null; name?: string | null }) {
  return <span className={`sticker ${PLATE[code ?? ''] ?? 'other'}`}>{name ?? 'Event'}</span>
}

export function EmptyState({ scrawl, title, children }: { scrawl: string; title: string; children?: ReactNode }) {
  return (
    <div className="empty">
      <p className="scrawl" aria-hidden="true">{scrawl}</p>
      <h2 style={{ margin: '10px 0 4px', fontSize: 18 }}>{title}</h2>
      {children}
    </div>
  )
}
