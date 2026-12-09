// "Report" — a small link that opens a form: why (a fixed list), and optional details. Goes to the
// moderators' queue (fn_report, 029). Reporting the same thing again while it's open doesn't make a
// second report. Used on rider profiles, events, crews and chat messages.
import { useState } from 'react'
import { REPORT_REASONS, useReport, type ReportReason, type ReportTarget } from '../lib/api'
import { errText } from '../lib/format'

export function ReportButton({ kind, id, what, onDone }: { kind: ReportTarget; id: string; what: string; onDone?: () => void }) {
  const [open, setOpen] = useState(false)
  if (!open) return <button type="button" className="link-btn small" onClick={() => setOpen(true)}>Report {what}</button>
  return <ReportForm kind={kind} id={id} what={what} onClose={() => { setOpen(false); onDone?.() }} />
}

export function ReportForm({ kind, id, what, onClose }: { kind: ReportTarget; id: string; what: string; onClose: () => void }) {
  const report = useReport()
  const [reason, setReason] = useState<ReportReason | null>(null)
  const [details, setDetails] = useState('')
  if (report.isSuccess) return (
    <div className="card stack small" role="status">
      <b>Thanks — a moderator will look at it.</b>
      <span className="muted">They don’t tell the other person who reported. If someone’s in danger right now, call 911 first.</span>
      <button type="button" className="btn sm" onClick={onClose}>Done</button>
    </div>
  )
  return (
    <form className="card stack" onSubmit={(e) => { e.preventDefault(); if (reason) report.mutate({ kind, id, reason, details: details.trim() }) }}>
      <b>Report {what}</b>
      <fieldset className="choices" aria-label="Why">
        {REPORT_REASONS.map((r) => (
          <label key={r.value} className={`choice${reason === r.value ? ' on' : ''}`} style={{ padding: '8px 12px' }}>
            <input type="radio" name={`report-${id}`} checked={reason === r.value} onChange={() => setReason(r.value)} />
            <span className="small">{r.label}</span>
          </label>
        ))}
      </fieldset>
      <textarea className="input" rows={2} maxLength={2000} value={details} onChange={(e) => setDetails(e.target.value)}
        placeholder="Anything a moderator should know (optional)" aria-label="Details" />
      {report.error && <p className="error" role="alert">{errText(report.error)}</p>}
      <div className="row">
        <button type="button" className="btn grow" onClick={onClose}>Cancel</button>
        <button className="btn ink grow" disabled={!reason || report.isPending}>Send report</button>
      </div>
    </form>
  )
}
