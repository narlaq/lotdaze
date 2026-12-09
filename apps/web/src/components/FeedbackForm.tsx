// Tester feedback: what kind, what happened, and (optional) which screen. Saved in the database
// (feedback table, 029) with the app version and the phone's browser, for Lucas to go through on
// the Admin screen. Each tester sees what they sent and any reply on Me → Feedback.
import { useState } from 'react'
import { FEEDBACK_KINDS, useSendFeedback, type FeedbackKind } from '../lib/api'
import { errText } from '../lib/format'

export function FeedbackForm({ page, compact = false }: { page?: string; compact?: boolean }) {
  const send = useSendFeedback()
  const [kind, setKind] = useState<FeedbackKind>('bug')
  const [body, setBody] = useState('')
  const [where, setWhere] = useState(page ?? '')
  const [sent, setSent] = useState(false)

  if (sent) return (
    <div className="stack small" role="status">
      <b style={{ color: 'var(--go)' }}>✓ Got it — thank you.</b>
      <span className="muted">You’ll see a reply here on Me if there is one.</span>
      <button type="button" className="btn sm" style={{ alignSelf: 'flex-start' }} onClick={() => { setSent(false); setBody('') }}>Send another</button>
    </div>
  )
  return (
    <form className="stack" onSubmit={(e) => { e.preventDefault(); send.mutate({ kind, body: body.trim(), page: where.trim() }, { onSuccess: () => setSent(true) }) }}>
      <div className="badges" role="group" aria-label="Kind of feedback">
        {FEEDBACK_KINDS.map((k) => (
          <button key={k.value} type="button" className="chip" aria-pressed={kind === k.value}
            style={{ minHeight: 34, border: 0, cursor: 'pointer', ...(kind === k.value ? { background: 'var(--ink)', color: 'var(--ground)' } : {}) }}
            onClick={() => setKind(k.value)}>{k.label}</button>
        ))}
      </div>
      <textarea className="input" rows={compact ? 3 : 5} maxLength={4000} value={body} onChange={(e) => setBody(e.target.value)}
        placeholder={kind === 'bug' ? 'What did you do, what happened, what did you expect?' : kind === 'confusing' ? 'What was confusing or felt off?' : 'Tell us…'}
        aria-label="Your feedback" />
      <input className="input" value={where} onChange={(e) => setWhere(e.target.value)} maxLength={200} placeholder="Which screen? (optional — e.g. event page, Host)" aria-label="Which screen" />
      {send.error && <p className="error" role="alert">{errText(send.error)}</p>}
      <button className="btn paint" disabled={!body.trim() || send.isPending}>{send.isPending ? 'Sending…' : 'Send feedback'}</button>
      <span className="tiny muted">Sent with the app version and your phone’s browser type — nothing else. Don’t put spots or anyone’s private info in here.</span>
    </form>
  )
}
