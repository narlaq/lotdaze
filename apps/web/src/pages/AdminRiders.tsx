// /admin/riders — moderators look riders up by handle or name (fn_admin_rider_search), then open one
// (/admin/riders/:id, fn_admin_rider): status, staff roles, reports about them and what was done, and
// warn / suspend / lift a suspension. Staff can't be suspended (remove the role first, on /admin/staff).
import { useState } from 'react'
import { Link, useParams } from 'react-router-dom'
import { MOD_ACTIONS, REPORT_REASONS, useAdminRider, useRiderSearch, type ModAction } from '../lib/api'
import { errText, fmtDate, fmtDayTime } from '../lib/format'
import { ActionForm, StaffPage } from './Admin'

export function AdminRiders() {
  const [q, setQ] = useState('')
  const [search, setSearch] = useState('')
  const riders = useRiderSearch(search)
  return (
    <StaffPage title="Riders">
      <form className="row" onSubmit={(e) => { e.preventDefault(); setSearch(q.trim()) }}>
        <input className="input grow" value={q} onChange={(e) => setQ(e.target.value)} placeholder="Handle or name" aria-label="Handle or name" />
        <button className="btn ink">Find</button>
      </form>
      <span className="tiny muted">{search ? `Matches for “${search}”` : 'Suspended riders first, then everyone A–Z.'}</span>
      {riders.isLoading && <p className="muted">Loading…</p>}
      {riders.error && <p className="error">{errText(riders.error)}</p>}
      {(riders.data ?? []).length === 0 && !riders.isLoading && <p className="small muted" style={{ margin: 0 }}>No riders match.</p>}
      {(riders.data ?? []).map((r) => (
        <Link key={r.rider_id} to={`/admin/riders/${r.rider_id}`} className="card row" style={{ textDecoration: 'none' }}>
          <div className="grow"><b>@{r.handle}</b>{r.display_name && <span className="muted"> · {r.display_name}</span>}
            <div className="tiny muted">Joined {fmtDate(r.created_at)}</div></div>
          {Number(r.open_reports) > 0 && <span className="badge warn">{r.open_reports} open</span>}
          {r.status !== 'active' && <span className="badge bad">{r.status}</span>}
          <span aria-hidden>›</span>
        </Link>
      ))}
    </StaffPage>
  )
}

const reasonLabel = (r: string) => REPORT_REASONS.find((x) => x.value === r)?.label ?? r
const actionLabel = (a: string) => (MOD_ACTIONS as Record<string, { label: string }>)[a]?.label
  ?? ({ grant_role: 'Staff role added', revoke_role: 'Staff role removed', edit: 'Profile edited' } as Record<string, string>)[a] ?? a

export function AdminRider() {
  const { id = '' } = useParams()
  const q = useAdminRider(id)
  const [picked, setPicked] = useState<ModAction | null>(null)
  const r = q.data
  const isStaff = (r?.staff.length ?? 0) > 0
  const choices: ModAction[] = !r ? [] : r.status === 'suspended' ? ['unsuspend'] : r.status === 'active' ? (isStaff ? ['warn'] : ['warn', 'suspend']) : []
  return (
    <StaffPage title={r ? `@${r.handle}` : 'Rider'} back="/admin/riders" backLabel="Riders">
      {q.isLoading && <p className="muted">Loading…</p>}
      {q.error && <p className="error">{errText(q.error)}</p>}
      {r && <>
        <section className="card stack small">
          <div className="row" style={{ alignItems: 'baseline' }}>
            <b className="grow">{r.display_name ?? `@${r.handle}`}</b>
            <span className={`badge ${r.status === 'active' ? 'ok' : 'bad'}`}>{r.status}</span>
          </div>
          <span className="muted">{r.home_area ?? 'No home area'} · joined {fmtDate(r.created_at)}</span>
          <span>{r.events_hosted} event{r.events_hosted === 1 ? '' : 's'} hosted · {r.reports_filed} report{r.reports_filed === 1 ? '' : 's'} filed</span>
          {isStaff && <span>Staff: <b>{r.staff.join(', ')}</b> — can’t be suspended while they hold a role.</span>}
          {r.status === 'active' && <Link to={`/r/${r.handle}`}>Their profile →</Link>}
        </section>

        {picked ? (
          <ActionForm action={picked} kind="rider" id={r.rider_id} who={`@${r.handle}`} onDone={() => setPicked(null)} />
        ) : choices.length > 0 && (
          <div className="row">
            {choices.map((a) => (
              <button key={a} className={`btn grow ${MOD_ACTIONS[a].danger ? 'ink' : ''}`} onClick={() => setPicked(a)}>{MOD_ACTIONS[a].label}</button>
            ))}
          </div>
        )}

        <section className="stack" aria-label="Reports about them">
          <h2 className="label">Reports about them or their posts</h2>
          {r.reports_about.length === 0 && <p className="small muted" style={{ margin: 0 }}>None.</p>}
          {r.reports_about.map((rep) => (
            <div key={rep.report_id} className="card stack small" style={{ gap: 4 }}>
              <div className="row" style={{ alignItems: 'baseline' }}>
                <b className="grow">{reasonLabel(rep.reason)} <span className="muted">({rep.target_kind})</span></b>
                <span className={`badge ${rep.status === 'open' ? 'warn' : rep.status === 'actioned' ? 'ok' : ''}`}>{rep.status}</span>
              </div>
              {rep.details && <div style={{ whiteSpace: 'pre-wrap' }}>“{rep.details}”</div>}
              {rep.resolution && <span><b>{rep.resolution}</b></span>}
              <span className="tiny muted">{fmtDayTime(rep.created_at)}</span>
            </div>
          ))}
          {r.reports_about.some((rep) => rep.status === 'open') && <Link to="/admin/reports">Open reports →</Link>}
        </section>

        <section className="stack" aria-label="What staff did">
          <h2 className="label">What staff did</h2>
          {r.actions.length === 0 && <p className="small muted" style={{ margin: 0 }}>Nothing yet.</p>}
          {r.actions.map((a, i) => (
            <div key={i} className="small" style={{ borderLeft: '3px solid var(--line)', paddingLeft: 8 }}>
              <b>{actionLabel(a.action)}</b>{a.reason ? <>: {a.reason}</> : null}
              <div className="tiny muted">@{a.by ?? 'unknown'} · {fmtDayTime(a.at)}</div>
            </div>
          ))}
        </section>
      </>}
    </StaffPage>
  )
}
