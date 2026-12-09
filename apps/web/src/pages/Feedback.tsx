// /me/feedback — send feedback, and see what you've sent with its status and any reply.
import { Link } from 'react-router-dom'
import { FeedbackForm } from '../components/FeedbackForm'
import { BackIcon } from '../components/Icons'
import { Title } from '../components/Street'
import { FEEDBACK_KINDS, FEEDBACK_STATUS, useMe, useMyFeedback } from '../lib/api'
import { errText, fmtDayTime } from '../lib/format'

export function Feedback() {
  const { data: me } = useMe()
  const mine = useMyFeedback(me?.rider_id)
  return (
    <main className="page no-tabs">
      <Link to="/me" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />Me</Link>
      <Title size="lg">Feedback</Title>
      <p className="small muted" style={{ margin: 0 }}>LotDaze is in beta. Broken buttons, confusing screens, ideas, things that felt right — all of it helps.</p>
      <section className="card"><FeedbackForm /></section>

      <section className="stack" aria-label="What you've sent">
        <h2 className="label">What you’ve sent</h2>
        {mine.error && <p className="error">{errText(mine.error)}</p>}
        {(mine.data ?? []).length === 0 && !mine.isLoading && <p className="small muted" style={{ margin: 0 }}>Nothing yet.</p>}
        {(mine.data ?? []).map((f) => (
          <div key={f.feedback_id} className="card stack small" style={{ gap: 4 }}>
            <div className="row">
              <span className="grow muted">{FEEDBACK_KINDS.find((k) => k.value === f.kind)?.label} · {fmtDayTime(f.created_at)}</span>
              <span className={`badge ${f.status === 'fixed' ? 'ok' : f.status === 'planned' ? 'warn' : f.status === 'wont_fix' ? 'bad' : ''}`}>{FEEDBACK_STATUS[f.status] ?? f.status}</span>
            </div>
            <div style={{ whiteSpace: 'pre-wrap' }}>{f.body}</div>
            {f.admin_note && <div style={{ borderLeft: '3px solid var(--paint)', paddingLeft: 8 }}><b>Reply:</b> {f.admin_note}</div>}
          </div>
        ))}
      </section>
    </main>
  )
}
