// /admin — platform staff. Moderators: the reports queue (who reported what and why; open the target;
// read a reported chat — every read is logged with the report it was for; close with what was done).
// App admins also get tester feedback (set a status, reply — the tester sees it). Every list comes
// from a function that checks the role first (029); this page can't show more than that.
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { EmptyState, Title } from '../components/Street'
import { FEEDBACK_KINDS, FEEDBACK_STATUS, REPORT_REASONS, useFeedbackList, useModeratorReadChat, useMyStaff, useReports, useReviewFeedback,
         useReviewReport, type ModReport } from '../lib/api'
import { errText, fmtDayTime } from '../lib/format'

export function Admin() {
  const staff = useMyStaff()
  const platform = staff.data?.platform ?? []
  const admin = platform.includes('app_admin')
  const mod = admin || platform.includes('moderator')
  const [tab, setTab] = useState<'reports' | 'feedback'>(admin ? 'feedback' : 'reports')
  if (staff.isLoading) return <main className="page no-tabs"><p className="muted">Loading…</p></main>
  if (!mod) return (
    <main className="page no-tabs">
      <EmptyState scrawl="staff only" title="This is for LotDaze staff"><p className="muted small">Nothing to see here.</p></EmptyState>
      <Link to="/me" className="btn block">Me</Link>
    </main>
  )
  return (
    <main className="page no-tabs">
      <Link to="/me" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />Me</Link>
      <Title size="lg">Staff</Title>
      {admin && (
        <div className="seg" role="tablist">
          <button role="tab" aria-pressed={tab === 'feedback'} aria-selected={tab === 'feedback'} onClick={() => setTab('feedback')}>Tester feedback</button>
          <button role="tab" aria-pressed={tab === 'reports'} aria-selected={tab === 'reports'} onClick={() => setTab('reports')}>Reports</button>
        </div>
      )}
      {tab === 'reports' ? <Reports /> : <FeedbackInbox />}
    </main>
  )
}

const reasonLabel = (r: string) => REPORT_REASONS.find((x) => x.value === r)?.label ?? r

function Reports() {
  const [all, setAll] = useState(false)
  const q = useReports(true, !all)
  return (
    <section className="stack">
      <label className="check"><input type="checkbox" checked={all} onChange={(e) => setAll(e.target.checked)} /><span>Show closed reports too</span></label>
      {q.isLoading && <p className="muted">Loading…</p>}
      {q.error && <p className="error">{errText(q.error)}</p>}
      {(q.data ?? []).length === 0 && !q.isLoading && <p className="small muted" style={{ margin: 0 }}>No open reports.</p>}
      {(q.data ?? []).map((r) => <ReportCard key={r.report_id} r={r} />)}
    </section>
  )
}

function ReportCard({ r }: { r: ModReport }) {
  const review = useReviewReport()
  const read = useModeratorReadChat()
  const [note, setNote] = useState('')
  return (
    <div className="card stack small">
      <div className="row" style={{ alignItems: 'baseline' }}>
        <b className="grow">{reasonLabel(r.reason)}</b>
        <span className={`badge ${r.status === 'open' ? 'warn' : r.status === 'actioned' ? 'ok' : ''}`}>{r.status}</span>
      </div>
      <span>{r.target_kind}: {r.target_path ? <Link to={r.target_path}>{r.target_label}</Link> : <b>{r.target_label ?? '(gone)'}</b>}
        {Number(r.reports_on_target) > 1 && <span className="badge bad" style={{ marginLeft: 6 }}>{r.reports_on_target} reports</span>}</span>
      <span className="muted">From @{r.reporter_handle} · {fmtDayTime(r.created_at)}</span>
      {r.details && <div style={{ whiteSpace: 'pre-wrap' }}>“{r.details}”</div>}

      {r.conversation_id && (read.data ? (
        <div className="stack" style={{ maxHeight: 320, overflow: 'auto', background: 'var(--raised)', borderRadius: 10, padding: 8, gap: 4 }}>
          {read.data.map((m) => (
            <div key={m.message_id}><b>@{m.sender_handle ?? 'system'}</b> <span className="tiny muted">{fmtDayTime(m.created_at)}{m.deleted_at ? ' · deleted' : ''}</span>
              <div style={{ whiteSpace: 'pre-wrap' }}>{m.body}</div></div>
          ))}
        </div>
      ) : (
        <button className="btn sm" disabled={read.isPending} onClick={() => read.mutate({ conversationId: r.conversation_id!, reason: `report ${r.report_id}` })}>
          Read the chat (logged)</button>
      ))}
      {read.error && <p className="error">{errText(read.error)}</p>}

      {r.status === 'open' ? <>
        <textarea className="input" rows={2} value={note} onChange={(e) => setNote(e.target.value)} placeholder="What you did (the reporter sees this)" aria-label="What you did" />
        {review.error && <p className="error" role="alert">{errText(review.error)}</p>}
        <div className="row">
          <button className="btn grow sm" disabled={!note.trim() || review.isPending} onClick={() => review.mutate({ reportId: r.report_id, status: 'dismissed', resolution: note.trim() })}>Dismiss</button>
          <button className="btn ink grow sm" disabled={!note.trim() || review.isPending} onClick={() => review.mutate({ reportId: r.report_id, status: 'actioned', resolution: note.trim() })}>Acted on it</button>
        </div>
        <span className="tiny muted">Blocking, suspending or removing content is done in the SQL Editor for now (README → “Moderation”).</span>
      </> : <span><b>{r.resolution}</b> <span className="muted">— @{r.reviewed_by_handle}{r.reviewed_at ? `, ${fmtDayTime(r.reviewed_at)}` : ''}</span></span>}
    </div>
  )
}

const STATUSES = ['new', 'seen', 'planned', 'fixed', 'wont_fix'] as const

function FeedbackInbox() {
  const [status, setStatus] = useState<string | null>('new')
  const q = useFeedbackList(true, status)
  const review = useReviewFeedback()
  const [reply, setReply] = useState<Record<string, string>>({})
  return (
    <section className="stack">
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
    </section>
  )
}
