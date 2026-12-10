// /admin — the platform staff panel. A hub, then one page per job:
//   Reports (moderators): who reported what and why; act on it right from the report — warn or suspend the
//     rider behind it, remove a message, take an event down, hide a crew — or dismiss it. Acting closes the
//     report with what was done. Reading a reported chat is a button, and every read is logged (029).
//   Riders, Action log (moderators) — pages/AdminRiders.tsx, pages/AdminLog.tsx
//   Tester feedback, Data editor, Staff (app admins) — here, pages/AdminData.tsx, pages/AdminStaff.tsx
// Every list and action is a database function that checks the role first (029, 034); these pages can't
// show or do more than that.
import { useState, type ReactNode } from 'react'
import { Link } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { EmptyState, Title } from '../components/Street'
import { FEEDBACK_KINDS, FEEDBACK_STATUS, MOD_ACTIONS, REPORT_REASONS, useFeedbackList, useModerate, useModeratorReadChat, useMyStaff,
         usePlatformStaff, useReports, useReviewFeedback, useReviewReport, type ModAction, type ModReport, type ModTarget } from '../lib/api'
import { errText, fmtDayTime } from '../lib/format'

/** Which platform roles I hold. An app admin is a moderator too. */
export function usePlatformRoles() {
  const staff = useMyStaff()
  const platform = staff.data?.platform ?? []
  const admin = platform.includes('app_admin')
  return { loading: staff.isLoading, admin, mod: admin || platform.includes('moderator') }
}

/** The frame for every staff page: the role check, a way back, a title. */
export function StaffPage({ need = 'moderator', back = '/admin', backLabel = 'Staff', title, children }:
  { need?: 'moderator' | 'app_admin'; back?: string; backLabel?: string; title: ReactNode; children: ReactNode }) {
  const roles = usePlatformRoles()
  if (roles.loading) return <main className="page no-tabs"><p className="muted">Loading…</p></main>
  if (need === 'app_admin' ? !roles.admin : !roles.mod) return (
    <main className="page no-tabs">
      <EmptyState scrawl="staff only" title={need === 'app_admin' ? 'This is for app admins' : 'This is for LotDaze staff'}>
        <p className="muted small">Nothing to see here.</p></EmptyState>
      <Link to="/me" className="btn block">Me</Link>
    </main>
  )
  return (
    <main className="page no-tabs">
      <Link to={back} className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />{backLabel}</Link>
      <Title size="lg">{title}</Title>
      {children}
    </main>
  )
}

function HubCard({ to, title, sub, count }: { to: string; title: string; sub: string; count?: number }) {
  return (
    <Link to={to} className="card row" style={{ textDecoration: 'none' }} aria-label={title}>
      <div className="grow"><b>{title}</b><div className="small muted">{sub}</div></div>
      {count ? <span className="badge warn">{count}</span> : null}
      <span aria-hidden>›</span>
    </Link>
  )
}

export function Admin() {
  const roles = usePlatformRoles()
  const reports = useReports(roles.mod, true)
  const feedback = useFeedbackList(roles.admin, 'new')
  const staff = usePlatformStaff(roles.admin)
  return (
    <StaffPage back="/me" backLabel="Me" title="Staff">
      <section className="stack" aria-label="Moderation">
        <h2 className="label">Moderation</h2>
        <HubCard to="/admin/reports" title="Reports" count={reports.data?.length}
          sub={reports.data?.length ? `${reports.data.length} open — act on them or dismiss` : 'Nothing open'} />
        <HubCard to="/admin/riders" title="Riders" sub="Look anyone up: status, reports, warnings, suspensions" />
        <HubCard to="/admin/log" title="Action log" sub="Everything staff did, who did it, and why" />
      </section>
      {roles.admin && (
        <section className="stack" aria-label="App admin">
          <h2 className="label">App admin</h2>
          <HubCard to="/admin/feedback" title="Tester feedback" count={feedback.data?.length}
            sub={feedback.data?.length ? `${feedback.data.length} new` : 'Nothing new'} />
          <HubCard to="/admin/data" title="Data editor" sub="Kinds of event and their fields, riding styles, settings, wording fixes" />
          <HubCard to="/admin/staff" title="Staff" sub={staff.data ? `${staff.data.length} role${staff.data.length === 1 ? '' : 's'} — add or remove moderators and admins` : 'Moderators and app admins'} />
        </section>
      )}
    </StaffPage>
  )
}

// =============================================================================
// Reports
// =============================================================================
const reasonLabel = (r: string) => REPORT_REASONS.find((x) => x.value === r)?.label ?? r

export function AdminReports() {
  const [all, setAll] = useState(false)
  const q = useReports(true, !all)
  return (
    <StaffPage title="Reports">
      <label className="check"><input type="checkbox" checked={all} onChange={(e) => setAll(e.target.checked)} /><span>Show closed reports too</span></label>
      {q.isLoading && <p className="muted">Loading…</p>}
      {q.error && <p className="error">{errText(q.error)}</p>}
      {(q.data ?? []).length === 0 && !q.isLoading && <p className="small muted" style={{ margin: 0 }}>No open reports.</p>}
      {(q.data ?? []).map((r) => <ReportCard key={r.report_id} r={r} />)}
    </StaffPage>
  )
}

/** The actions that fit what was reported, given where it stands now. Actions on the rider behind it come last. */
function actionsFor(r: ModReport): { action: ModAction; kind: ModTarget; id: string; who: string }[] {
  const out: { action: ModAction; kind: ModTarget; id: string; who: string }[] = []
  const thing = r.target_label ?? r.target_kind
  if (r.target_kind === 'message' && r.target_state === 'visible') out.push({ action: 'remove_message', kind: 'message', id: r.target_id, who: thing })
  if (r.target_kind === 'event') out.push(r.target_state === 'taken down'
    ? { action: 'restore_event', kind: 'event', id: r.target_id, who: thing }
    : { action: 'take_down_event', kind: 'event', id: r.target_id, who: thing })
  if (r.target_kind === 'org') {
    if (r.target_state === 'active') out.push({ action: 'hide_crew', kind: 'org', id: r.target_id, who: thing })
    if (r.target_state === 'suspended') out.push({ action: 'restore_crew', kind: 'org', id: r.target_id, who: thing })
  }
  if (r.author_id && r.author_handle) {
    const who = `@${r.author_handle}`
    out.push({ action: 'warn', kind: 'rider', id: r.author_id, who })
    if (r.author_status === 'active') out.push({ action: 'suspend', kind: 'rider', id: r.author_id, who })
    if (r.author_status === 'suspended') out.push({ action: 'unsuspend', kind: 'rider', id: r.author_id, who })
  }
  return out
}

function ReportCard({ r }: { r: ModReport }) {
  const review = useReviewReport()
  const read = useModeratorReadChat()
  const [picked, setPicked] = useState<{ action: ModAction; kind: ModTarget; id: string; who: string } | null>(null)
  const [closing, setClosing] = useState(false)
  const [note, setNote] = useState('')
  const open = r.status === 'open'
  const actions = actionsFor(r)
  return (
    <div className="card stack small">
      <div className="row" style={{ alignItems: 'baseline' }}>
        <b className="grow">{reasonLabel(r.reason)}</b>
        <span className={`badge ${open ? 'warn' : r.status === 'actioned' ? 'ok' : ''}`}>{r.status}</span>
      </div>
      <span>{r.target_kind}: {r.target_path && r.target_state !== 'taken down' ? <Link to={r.target_path}>{r.target_label}</Link> : <b>{r.target_label ?? '(gone)'}</b>}
        {r.target_state && r.target_state !== 'active' && r.target_state !== 'visible' && r.target_state !== 'scheduled' &&
          <span className="badge" style={{ marginLeft: 6 }}>{r.target_state}</span>}
        {Number(r.reports_on_target) > 1 && <span className="badge bad" style={{ marginLeft: 6 }}>{r.reports_on_target} reports</span>}</span>
      {r.author_handle && r.target_kind !== 'rider' && (
        <span>By <Link to={`/admin/riders/${r.author_id}`}>@{r.author_handle}</Link>{r.author_status !== 'active' && <span className="badge bad" style={{ marginLeft: 6 }}>{r.author_status}</span>}</span>
      )}
      {r.target_kind === 'rider' && r.author_id && <Link to={`/admin/riders/${r.author_id}`}>Their history →</Link>}
      <span className="muted">From @{r.reporter_handle} · {fmtDayTime(r.created_at)}</span>
      {r.details && <div style={{ whiteSpace: 'pre-wrap' }}>“{r.details}”</div>}

      {r.conversation_id && (read.data ? (
        <div className="stack" style={{ maxHeight: 360, overflow: 'auto', background: 'var(--raised)', borderRadius: 10, padding: 8, gap: 6 }}>
          {read.data.map((m) => (
            <div key={m.message_id} style={m.message_id === r.target_id ? { outline: '2px solid var(--paint)', borderRadius: 6, padding: 4 } : undefined}>
              <b>@{m.sender_handle ?? 'system'}</b> <span className="tiny muted">{fmtDayTime(m.created_at)}{m.deleted_at ? ' · removed' : ''}</span>
              <div style={{ whiteSpace: 'pre-wrap' }}>{m.body}</div>
              {!m.deleted_at && m.sender_handle && (
                <button className="link-btn tiny" onClick={() => setPicked({ action: 'remove_message', kind: 'message', id: m.message_id, who: `@${m.sender_handle}’s message` })}>
                  Remove this message</button>
              )}
            </div>
          ))}
        </div>
      ) : (
        <button className="btn sm" disabled={read.isPending} onClick={() => read.mutate({ conversationId: r.conversation_id!, reason: `report ${r.report_id}` })}>
          Read the chat (logged)</button>
      ))}
      {read.error && <p className="error">{errText(read.error)}</p>}

      {picked ? (
        <ActionForm {...picked} reportId={open ? r.report_id : undefined} onDone={() => { setPicked(null); if (read.data) read.mutate({ conversationId: r.conversation_id!, reason: `report ${r.report_id}` }) }} />
      ) : (
        <div className="badges" role="group" aria-label="Actions">
          {actions.map((a) => (
            <button key={a.action + a.id} type="button" className={`btn sm ${MOD_ACTIONS[a.action].danger ? 'ink' : ''}`} onClick={() => { setPicked(a); setClosing(false) }}>
              {MOD_ACTIONS[a.action].label}{a.kind === 'rider' ? ` ${a.who}` : ''}</button>
          ))}
          {open && !closing && <button type="button" className="btn sm" onClick={() => setClosing(true)}>Close without action…</button>}
        </div>
      )}

      {open && closing && !picked && <>
        <textarea className="input" rows={2} value={note} onChange={(e) => setNote(e.target.value)} placeholder="Why (the reporter sees this)" aria-label="Why" />
        {review.error && <p className="error" role="alert">{errText(review.error)}</p>}
        <div className="row">
          <button className="btn grow sm" onClick={() => setClosing(false)}>Back</button>
          <button className="btn grow sm" disabled={!note.trim() || review.isPending} onClick={() => review.mutate({ reportId: r.report_id, status: 'dismissed', resolution: note.trim() })}>Dismiss</button>
          <button className="btn grow sm" disabled={!note.trim() || review.isPending} title="Handled outside the app — e.g. talked to them"
            onClick={() => review.mutate({ reportId: r.report_id, status: 'actioned', resolution: note.trim() })}>Handled another way</button>
        </div>
      </>}
      {!open && <span><b>{r.resolution}</b> <span className="muted">— @{r.reviewed_by_handle}{r.reviewed_at ? `, ${fmtDayTime(r.reviewed_at)}` : ''}</span></span>}
    </div>
  )
}

/** Confirm one action with a reason. Used from reports and from a rider's page. */
export function ActionForm({ action, kind, id, who, reportId, onDone }:
  { action: ModAction; kind: ModTarget; id: string; who: string; reportId?: string; onDone: () => void }) {
  const moderate = useModerate()
  const [reason, setReason] = useState('')
  const spec = MOD_ACTIONS[action]
  const riderSees = action === 'warn' || action === 'suspend'
  return (
    <div className="stack" style={{ borderLeft: '3px solid var(--paint)', paddingLeft: 10, gap: 6 }}>
      <b>{spec.label}: {who}</b>
      <span className="muted">{spec.does}{reportId ? ' This closes the report.' : ''}</span>
      <textarea className="input" rows={2} maxLength={1000} value={reason} onChange={(e) => setReason(e.target.value)} autoFocus
        placeholder={riderSees ? 'Your note — they see this, and it’s kept in the log' : 'Why — kept in the log'} aria-label="Reason" />
      {moderate.error && <p className="error" role="alert">{errText(moderate.error)}</p>}
      <div className="row">
        <button className="btn grow sm" onClick={onDone}>Cancel</button>
        <button className={`btn grow sm ${spec.danger ? 'paint' : 'ink'}`} disabled={reason.trim().length < 3 || moderate.isPending}
          onClick={() => moderate.mutate({ action, kind, id, reason: reason.trim(), reportId }, { onSuccess: onDone })}>
          {moderate.isPending ? 'Working…' : spec.label}</button>
      </div>
    </div>
  )
}

// =============================================================================
// Tester feedback (app admins)
// =============================================================================
const STATUSES = ['new', 'seen', 'planned', 'fixed', 'wont_fix'] as const

export function AdminFeedback() {
  const [status, setStatus] = useState<string | null>('new')
  const roles = usePlatformRoles()
  const q = useFeedbackList(roles.admin, status)
  const review = useReviewFeedback()
  const [reply, setReply] = useState<Record<string, string>>({})
  return (
    <StaffPage need="app_admin" title="Tester feedback">
      <div className="badges" role="group" aria-label="Show">
        {[null, ...STATUSES].map((s) => (
          <button key={s ?? 'all'} type="button" className="chip" aria-pressed={status === s}
            style={{ minHeight: 34, border: 0, cursor: 'pointer', ...(status === s ? { background: 'var(--ink)', color: 'var(--ground)' } : {}) }}
            onClick={() => setStatus(s)}>{s ? FEEDBACK_STATUS[s] : 'All'}</button>
        ))}
      </div>
      {q.isLoading && <p className="muted">Loading…</p>}
      {q.error && <p className="error">{errText(q.error)}</p>}
      {review.error && <p className="error" role="alert">{errText(review.error)}</p>}
      {(q.data ?? []).length === 0 && !q.isLoading && <p className="small muted" style={{ margin: 0 }}>Nothing here.</p>}
      {(q.data ?? []).map((f) => (
        <div key={f.feedback_id} className="card stack small" style={{ gap: 6 }}>
          <div className="row" style={{ alignItems: 'baseline' }}>
            <b className="grow">{FEEDBACK_KINDS.find((k) => k.value === f.kind)?.label} · @{f.handle}</b>
            <span className="tiny muted">{fmtDayTime(f.created_at)}</span>
          </div>
          <div style={{ whiteSpace: 'pre-wrap' }}>{f.body}</div>
          <span className="tiny muted">{f.page ? `Screen: ${f.page} · ` : ''}{f.app_version ? `v${f.app_version} · ` : ''}{f.device}</span>
          {f.admin_note && <div style={{ borderLeft: '3px solid var(--paint)', paddingLeft: 8 }}>Your reply: {f.admin_note}</div>}
          <input className="input" value={reply[f.feedback_id] ?? ''} maxLength={2000} placeholder="Reply (they’ll see it)"
            onChange={(e) => setReply({ ...reply, [f.feedback_id]: e.target.value })} aria-label="Reply" />
          <div className="seg" role="group" aria-label="Status">
            {STATUSES.map((s) => (
              <button key={s} type="button" aria-pressed={f.status === s} disabled={review.isPending}
                onClick={() => review.mutate({ id: f.feedback_id, status: s, note: reply[f.feedback_id]?.trim() }, { onSuccess: () => setReply({ ...reply, [f.feedback_id]: '' }) })}>
                {FEEDBACK_STATUS[s]}</button>
            ))}
          </div>
        </div>
      ))}
    </StaffPage>
  )
}
