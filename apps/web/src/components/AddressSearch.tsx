// The address box, with suggestions as you type (from LotDaze's Worker → Geoapify / OpenStreetMap).
// Typing stays free-form: plenty of lots have no address, so a suggestion is only ever an offer.
// Picking one fills the address and hands back its point, so Navigate goes to the exact spot.
// Searches start near `near` (the event's town) and only after a short pause in typing.
import { useEffect, useId, useRef, useState } from 'react'
import { useAddressSearch, type AddressSuggestion } from '../lib/api'
import { errText } from '../lib/format'

export function AddressSearch({ value, onChange, onPick, near, placeholder = 'Address (for Navigate)' }: {
  value: string
  onChange: (text: string) => void
  onPick: (s: AddressSuggestion) => void
  near?: { lat: number; lng: number } | null
  placeholder?: string
}) {
  const [typed, setTyped] = useState('')            // what to search: set after a pause, cleared on pick
  const [open, setOpen] = useState(false)
  const [active, setActive] = useState(-1)
  const listId = useId()
  const box = useRef<HTMLDivElement>(null)
  useEffect(() => {
    if (!open) return
    const t = setTimeout(() => setTyped(value), 350)
    return () => clearTimeout(t)
  }, [value, open])
  useEffect(() => {
    const close = (e: MouseEvent) => { if (box.current && !box.current.contains(e.target as Node)) setOpen(false) }
    document.addEventListener('mousedown', close)
    return () => document.removeEventListener('mousedown', close)
  }, [])
  const q = useAddressSearch(open ? typed : '', near)
  const results = open && typed.trim().length >= 3 ? q.data?.results ?? [] : []
  const pick = (s: AddressSuggestion) => { onPick(s); setOpen(false); setTyped(''); setActive(-1) }

  return (
    <div ref={box} style={{ position: 'relative' }}>
      <input className="input" value={value} placeholder={placeholder} autoComplete="off" role="combobox"
        aria-expanded={results.length > 0} aria-controls={listId} aria-autocomplete="list"
        aria-activedescendant={active >= 0 ? `${listId}-${active}` : undefined}
        onChange={(e) => { onChange(e.target.value); setOpen(true); setActive(-1) }}
        onFocus={() => value.trim().length >= 3 && setOpen(true)}
        onKeyDown={(e) => {
          if (!results.length) return
          if (e.key === 'ArrowDown') { e.preventDefault(); setActive((i) => Math.min(i + 1, results.length - 1)) }
          else if (e.key === 'ArrowUp') { e.preventDefault(); setActive((i) => Math.max(i - 1, 0)) }
          else if (e.key === 'Enter' && active >= 0) { e.preventDefault(); pick(results[active]) }
          else if (e.key === 'Escape') setOpen(false)
        }} />
      {open && typed.trim().length >= 3 && (q.isFetching || q.error || q.data) && (
        <div className="suggest" role="listbox" id={listId}>
          {results.map((s, i) => (
            <button key={`${s.lat},${s.lng},${i}`} id={`${listId}-${i}`} type="button" role="option" aria-selected={i === active}
              className={`suggest-row${i === active ? ' on' : ''}`} onMouseDown={(e) => e.preventDefault()} onClick={() => pick(s)}>
              <b>{s.label}</b>
              {s.address && s.address !== s.label && <span className="small muted">{s.address}</span>}
            </button>
          ))}
          {q.isFetching && !results.length && <span className="small muted suggest-note">Looking…</span>}
          {!q.isFetching && q.data && !results.length && <span className="small muted suggest-note">No match — just type it in, or pin your location.</span>}
          {q.error && <span className="small muted suggest-note">{errText(q.error)}</span>}
          {q.data && q.data.provider !== 'none' && (
            <span className="tiny muted suggest-note">
              {q.data.provider === 'geoapify' && <><a href="https://www.geoapify.com/" target="_blank" rel="noreferrer noopener">Powered by Geoapify</a> · </>}
              <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noreferrer noopener">© OpenStreetMap contributors</a>
            </span>
          )}
        </div>
      )}
    </div>
  )
}
