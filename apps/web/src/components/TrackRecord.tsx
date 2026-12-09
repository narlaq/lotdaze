// A host's (or crew's) record from their after-event reports: events completed, how many had no
// incidents, how often the lot was left clean and permission confirmed, total headcount (fn_track_record,
// 009). Shows nothing until they've completed an event with a report.
import { useTrackRecord } from '../lib/api'

export function TrackRecord({ riderId, orgId, who }: { riderId?: string; orgId?: string; who: string }) {
  const t = useTrackRecord({ riderId, orgId }).data
  if (!t || !Number(t.events_completed)) return null
  const n = Number(t.events_completed)
  return (
    <section className="card stack small" aria-label="Track record">
      <b>Track record as a host</b>
      <div className="row" style={{ gap: 8 }}>
        <div className="grow center"><div style={{ fontSize: 22, fontWeight: 800 }}>{n}</div><span className="tiny muted">events done</span></div>
        <div className="grow center"><div style={{ fontSize: 22, fontWeight: 800 }}>{Number(t.incident_free)}</div><span className="tiny muted">incident-free</span></div>
        {t.left_clean_pct !== null && <div className="grow center"><div style={{ fontSize: 22, fontWeight: 800 }}>{Math.round(Number(t.left_clean_pct))}%</div><span className="tiny muted">left clean</span></div>}
        {t.permission_confirmed_pct !== null && <div className="grow center"><div style={{ fontSize: 22, fontWeight: 800 }}>{Math.round(Number(t.permission_confirmed_pct))}%</div><span className="tiny muted">with permission</span></div>}
      </div>
      <span className="tiny muted">From {who === 'You' ? 'your' : `${who}’s`} after-event reports{Number(t.total_headcount) ? ` · ${Number(t.total_headcount).toLocaleString()} riders hosted` : ''}.</span>
    </section>
  )
}
