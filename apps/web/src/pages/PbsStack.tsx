// Public stack page: /pbs/<holder code>. Works signed out (fn_pbs_holder_stack is open to anyone).
// Shows stamped propers only — partials stay private until we decide otherwise (docs/concept.md).
import { Link, useParams } from 'react-router-dom'
import { EmptyState, Title } from '../components/Street'
import { useHolderStack } from '../lib/api'
import { errText, fmtDay } from '../lib/format'

export function PbsStack() {
  const { code = '' } = useParams()
  const q = useHolderStack(code)
  const rows = q.data ?? []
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
      {rows.map((r) => (
        <div key={r.serial} className="card row">
          <div className="grow"><b>{r.accomplishment}</b><div className="small muted">{r.vibe} · stamped {fmtDay(r.stamped_at)}</div></div>
          <span className="badge ok" style={{ fontVariantNumeric: 'tabular-nums' }}>{r.serial}</span>
        </div>
      ))}
      <Link to="/" className="small">LotDaze</Link>
    </main>
  )
}
