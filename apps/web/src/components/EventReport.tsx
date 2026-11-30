// The after-event report on the Manage page: a short form once the event has started, then a summary
// with Edit. Writes go through fn_file_event_report (006, 024), which also marks the event completed.
// Only the event's hosts and moderators can read a report; the public proving-ground stats use
// totals only (headcount, left clean, incident-free, police contact outcomes), never the text.
import { useState } from 'react'
import { useEventReport, useFileEventReport, type EventReport } from '../lib/api'
import { errText, fmtDayTime } from '../lib/format'

export const POLICE: { v: string; label: string; moving?: boolean }[] = [
  { v: 'none', label: 'None' },
  { v: 'friendly_check', label: 'Friendly check-in' },
  { v: 'escort', label: 'Police escort', moving: true },
  { v: 'asked_to_leave', label: 'Asked to leave' },
  { v: 'warning', label: 'Warning' },
  { v: 'citation', label: 'Ticket / citation' },
  { v: 'shutdown', label: 'Shut down' }
]
export const policeLabel = (v?: string | null) => POLICE.find((p) => p.v === v)?.label ?? v ?? ''

export function EventReportCard({ eventId, moving, goingCount }: { eventId: string; moving: boolean; goingCount: number }) {
  const q = useEventReport(eventId)
  const [editing, setEditing] = useState(false)
  if (q.isLoading) return null
  const r = q.data
  if (!r || editing) {
    return <ReportForm eventId={eventId} moving={moving} initial={r ?? null} goingCount={goingCount}
      onDone={() => setEditing(false)} onCancel={r ? () => setEditing(false) : undefined} />
  }
  return (
    <section className="card stack" aria-label="After-event report">
      <div className="row"><b className="grow">After-event report</b><span className="badge ok">✓ Filed</span></div>
      <div className="small">
        <div><b>{r.attendance_estimate ?? '?'}</b> showed up</div>
        {!moving && r.lot_left_clean !== null && <div>Lot left clean: <b>{r.lot_left_clean ? 'Yes' : 'No'}</b></div>}
        <div>Incidents: <b>{r.incident_count}</b>{r.incident_summary && <span className="muted"> — {r.incident_summary}</span>}</div>
        <div>Police: <b>{policeLabel(r.police_contact)}</b></div>
        {r.notes && <div className="muted" style={{ whiteSpace: 'pre-wrap', marginTop: 4 }}>{r.notes}</div>}
      </div>
      <span className="tiny muted">Filed {fmtDayTime(r.filed_at)}{r.updated_at !== r.filed_at ? ` · edited ${fmtDayTime(r.updated_at)}` : ''}. Only hosts and moderators see this.</span>
      <button className="btn" onClick={() => setEditing(true)}>Edit report</button>
    </section>
  )
}

function ReportForm({ eventId, moving, initial, goingCount, onDone, onCancel }: {
  eventId: string; moving: boolean; initial: EventReport | null; goingCount: number; onDone: () => void; onCancel?: () => void
}) {
  const file = useFileEventReport()
  const [f, setF] = useState({
    attendance: initial?.attendance_estimate != null ? String(initial.attendance_estimate) : String(goingCount || ''),
    clean: initial?.lot_left_clean ?? null as boolean | null,
    incidents: initial?.incident_count ?? 0,
    summary: initial?.incident_summary ?? '',
    police: initial?.police_contact ?? 'none',
    notes: initial?.notes ?? ''
  })
  const needsSummary = f.incidents > 0 && !f.summary.trim()
  const save = () => file.mutate({
    eventId, attendance: f.attendance.trim() === '' ? null : Math.max(0, Math.round(Number(f.attendance))),
    lotLeftClean: moving ? null : f.clean, incidentCount: f.incidents, incidentSummary: f.summary.trim(),
    policeContact: f.police, notes: f.notes.trim()
  }, { onSuccess: onDone })

  return (
    <section className="card stack" aria-label="After-event report">
      <b>After-event report</b>
      <span className="small muted">
        Two minutes. It marks the event done, and the totals (never the details) feed the public stats that show
        lot days can be done right. Only hosts and moderators see this report.
      </span>

      <label className="field"><span className="small muted">How many showed up? (everyone, not just RSVPs)</span>
        <input className="input" type="number" inputMode="numeric" min={0} max={100000} value={f.attendance}
          onChange={(e) => setF({ ...f, attendance: e.target.value })} placeholder="Best guess" /></label>

      {!moving && (
        <div className="field"><span className="small muted">Lot left clean?</span>
          <div className="seg" role="group" aria-label="Lot left clean">
            <button type="button" aria-pressed={f.clean === true} onClick={() => setF({ ...f, clean: true })}>Yes</button>
            <button type="button" aria-pressed={f.clean === false} onClick={() => setF({ ...f, clean: false })}>No</button>
            <button type="button" aria-pressed={f.clean === null} onClick={() => setF({ ...f, clean: null })}>Not sure</button>
          </div></div>
      )}

      <div className="field"><span className="small muted">Incidents (crashes, injuries, damage, conflicts)</span>
        <div className="row">
          <button type="button" className="icon-btn" aria-label="One fewer" disabled={f.incidents === 0}
            onClick={() => setF({ ...f, incidents: Math.max(0, f.incidents - 1) })}>−</button>
          <b style={{ minWidth: 28, textAlign: 'center', fontSize: 20 }} aria-live="polite">{f.incidents}</b>
          <button type="button" className="icon-btn" aria-label="One more" onClick={() => setF({ ...f, incidents: Math.min(99, f.incidents + 1) })}>+</button>
          <span className="small muted grow">{f.incidents === 0 ? 'Incident-free' : ''}</span>
        </div></div>
      {f.incidents > 0 && (
        <textarea className="input" value={f.summary} maxLength={2000} onChange={(e) => setF({ ...f, summary: e.target.value })}
          placeholder="What happened? No names or plates — e.g. lowside at the exit, rider walked away." aria-label="What happened" />
      )}

      <label className="field"><span className="small muted">Police contact</span>
        <select className="input" value={f.police} onChange={(e) => setF({ ...f, police: e.target.value })}>
          {POLICE.filter((p) => moving || !p.moving || p.v === f.police).map((p) => <option key={p.v} value={p.v}>{p.label}</option>)}
        </select></label>

      <textarea className="input" value={f.notes} maxLength={2000} onChange={(e) => setF({ ...f, notes: e.target.value })}
        placeholder="Anything else for next time (optional)" aria-label="Notes" />

      {needsSummary && <p className="small" style={{ margin: 0, color: 'var(--paint-text)', fontWeight: 700 }}>Say briefly what happened.</p>}
      {file.error && <p className="error" role="alert" style={{ margin: 0 }}>{errText(file.error)}</p>}
      <div className="row">
        {onCancel && <button className="btn grow" onClick={onCancel}>Cancel</button>}
        <button className="btn paint grow" disabled={file.isPending || needsSummary} onClick={save}>{initial ? 'Save changes' : 'File report'}</button>
      </div>
    </section>
  )
}
