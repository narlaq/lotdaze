// Every event I host (or manage for a crew): upcoming first, then drafts, then past/canceled (faded: .card.is-past).
import { Link } from 'react-router-dom'
import { BackIcon, PlusIcon } from '../components/Icons'
import { EmptyState, Title, TypeSticker } from '../components/Street'
import { useHostedEvents } from '../lib/api'
import { errText, fmtDayTime, fromNow } from '../lib/format'
import { VIS } from './Manage'

export function Hosting() {
  const q = useHostedEvents()
  const now = Date.now()
  const all = q.data ?? []
  const endOf = (e: (typeof all)[number]) => new Date(e.ends_at ?? new Date(new Date(e.starts_at!).getTime() + 12 * 3600e3)).getTime()
  const upcoming = all.filter((e) => e.status !== 'draft' && e.status !== 'canceled' && endOf(e) > now)
  const drafts = all.filter((e) => e.status === 'draft')
  const past = all.filter((e) => !upcoming.includes(e) && !drafts.includes(e)).reverse()

  const list = (items: typeof all, label: string) => items.length > 0 && (
    <section className="stack" aria-label={label}>
      <h2 className="label">{label}</h2>
      {items.map((e) => {
        const v = VIS[e.visibility ?? 'invite_only']
        const needsInvites = e.visibility === 'invite_only' && Number(e.invite_count) === 0 && label === 'Coming up'
        return (
          <Link key={e.event_id} to={`/e/${e.event_id}/manage`} className={label === 'Done & canceled' ? 'card is-past' : 'card'} style={{ textDecoration: 'none' }}>
            <div className="row" style={{ justifyContent: 'space-between' }}>
              <span className="ev-time">{fmtDayTime(e.starts_at!)} · {fromNow(e.starts_at!)}</span>
              <TypeSticker code={e.event_type_code} name={e.event_type} />
            </div>
            <span className="ev-title">{e.title}</span>
            <p className="ev-meta">
              <span className={`badge ${v[2]}`}>{v[0]}</span> <b className="go">{e.going_count ?? 0} going</b> · {e.maybe_count ?? 0} maybe
              {e.status === 'canceled' && <> · <span className="badge bad">canceled</span></>}
              {e.status === 'completed' && <> · <span className="badge ok">✓ report filed</span></>}
            </p>
            {needsInvites && <p className="small" style={{ margin: '6px 0 0', color: 'var(--paint-text)', fontWeight: 700 }}>No one invited yet — nobody can see it.</p>}
            {!e.place_name && label === 'Coming up' && <p className="small muted" style={{ margin: '4px 0 0' }}>Spot not added yet.</p>}
            {label === 'Done & canceled' && e.status === 'scheduled' && new Date(e.starts_at!).getTime() <= now && (
              <p className="small" style={{ margin: '6px 0 0', color: 'var(--paint-text)', fontWeight: 700 }}>After-event report not filed yet.</p>
            )}
          </Link>
        )
      })}
    </section>
  )

  return (
    <main className="page no-tabs">
      <div className="row" style={{ justifyContent: 'space-between' }}>
        <Link to="/me" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />Me</Link>
        <Link to="/host" className="icon-btn" aria-label="Host an event"><PlusIcon size={20} /></Link>
      </div>
      <Title size="lg">Hosting</Title>
      {q.error && <p className="error">{errText(q.error)}</p>}
      {q.isLoading && <p className="muted">Loading…</p>}
      {!q.isLoading && all.length === 0 && (
        <EmptyState scrawl="your lot, your rules" title="You’re not hosting anything yet">
          <Link to="/host" className="btn paint block">Host something</Link>
        </EmptyState>
      )}
      {list(upcoming, 'Coming up')}
      {list(drafts, 'Drafts')}
      {list(past, 'Done & canceled')}
    </main>
  )
}
