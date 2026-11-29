// City/town search backed by fn_search_places (US places, GeoNames). Type 2+ letters.
import { useId, useState } from 'react'
import { usePlaceSearch, type Place } from '../lib/api'
import { errText } from '../lib/format'

export function PlacePicker({ label, onPick, placeholder = 'Start typing a city or town' }: {
  label: string; onPick: (p: Place) => void; placeholder?: string
}) {
  const [q, setQ] = useState('')
  const id = useId()
  const { data, isFetching, error } = usePlaceSearch(q)
  return (
    <div className="field">
      <label htmlFor={id} className="label" style={{ margin: 0 }}>{label}</label>
      <input id={id} className="input" value={q} onChange={(e) => setQ(e.target.value)} placeholder={placeholder}
        autoComplete="off" enterKeyHint="search" />
      {q.trim().length >= 2 && (
        <div className="card" style={{ padding: 0, overflow: 'hidden' }}>
          {(data ?? []).map((p) => (
            <button key={p.place_id} onClick={() => { onPick(p); setQ('') }}
              style={{ display: 'block', width: '100%', textAlign: 'left', minHeight: 46, padding: '0 14px', border: 0,
                borderBottom: '1px solid var(--line)', background: 'var(--surface)', fontWeight: 700, cursor: 'pointer' }}>
              {p.label}
            </button>
          ))}
          {!isFetching && data?.length === 0 && <p className="small muted" style={{ margin: 12 }}>No matches.</p>}
          {isFetching && !data && <p className="small muted" style={{ margin: 12 }}>Searching…</p>}
          {error && <p className="error" role="alert" style={{ margin: 8 }}>{errText(error)}</p>}
        </div>
      )}
    </div>
  )
}
