// Public stack page: /pbs/<holder code>. Works signed out (fn_pbs_holder_stack is open to anyone).
// Stamped propers only — partials stay private until decided (docs/boltstack-public.md).
// Each card: the washer in its vibe's color, the list number, the accomplishment, the date with the
// year, and the serial (→ the washer page). Tap a card for the details.
import { useState } from 'react'
import { Link, useParams } from 'react-router-dom'
import { EmptyState, Title } from '../components/Street'
import { WasherIcon, listNo } from '../components/Washer'
import { useHolderStack, type StackWasher } from '../lib/api'
import { errText, fmtDateOnly } from '../lib/format'

export function PbsStack() {
  const { code = '' } = useParams()
  const q = useHolderStack(code)
  const rows = q.data ?? []
  const [open, setOpen] = useState<string | null>(null)
  return (
    <main className="page no-tabs">
      <Title size="lg">{rows[0]?.holder_name ?? 'Proper BoltStack'}</Title>
      <p className="small muted" style={{ margin: 0 }}>{code.toUpperCase()} · {rows.length} {rows.length === 1 ? 'proper' : 'propers'}</p>
      {q.error && <p className="error">{errText(q.error)}</p>}
      {!q.isLoading && rows.length === 0 && (
        <EmptyState scrawl="fresh stack" title="No propers yet">
          <p className="muted small">Either nothing’s been stamped on this stack yet, or the code is off.</p>
        </EmptyState>
      )}
      {rows.map((r) => <WasherCard key={r.serial} r={r} open={open === r.serial} onToggle={() => setOpen(open === r.serial ? null : r.serial)} />)}
      <Link to="/" className="small">LotDaze</Link>
    </main>
  )
}

function WasherCard({ r, open, onToggle }: { r: StackWasher; open: boolean; onToggle: () => void }) {
  return (
    <div className="card washer-card" style={{ ['--vibe' as string]: r.vibe_color ?? 'var(--line)' }}>
      <div className="row" style={{ alignItems: 'flex-start' }}>
        <button type="button" className="washer-toggle grow" onClick={onToggle} aria-expanded={open}>
          <WasherIcon color={r.vibe_color} title={r.vibe} />
          <span className="grow" style={{ minWidth: 0 }}>
            <span className="washer-kicker">{listNo(r.accomplishment_number)}{r.accomplishment_number ? ' · ' : ''}{r.vibe}{r.is_capstone ? ' · capstone' : ''}</span>
            <b className="washer-name">{r.accomplishment}</b>
            <span className="small muted">Stamped {fmtDateOnly(r.stamped_on)}</span>
          </span>
        </button>
        <Link to={`/pbs/w/${r.serial}`} className="badge ok serial-chip" aria-label={`Washer ${r.serial}`}>{r.serial}</Link>
      </div>
      {open && (
        <div className="washer-details small">
          {r.accomplishment_description && <p>{r.accomplishment_description}</p>}
          {r.evidence_guidance && <p className="muted">Proof: {r.evidence_guidance}</p>}
          <p>
            Done {fmtDateOnly(r.performed_on)}{r.area ? ` · ${r.area}` : ''}<br />
            Witnessed by {r.witness_count} {Number(r.witness_count) === 1 ? 'rider' : 'riders'} · stamped {fmtDateOnly(r.stamped_on)}
            {r.stamper_initials ? ` by ${r.stamper_initials}` : ''}
          </p>
          <Link to={`/pbs/w/${r.serial}`} className="btn" style={{ minHeight: 40 }}>Washer page →</Link>
        </div>
      )}
    </div>
  )
}
