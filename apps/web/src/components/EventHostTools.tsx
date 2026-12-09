// Host tools on the Manage screen:
//  * Check-ins — going / checked in / walk-ins / no-shows (vw_event_turnout; hosts only).
//  * Jobs — give riders who are going a job (road captain, sweep, marshal…). Shown on the event page.
//  * Officials — who you talked to (police, parks, the city). Riders only see an "Officials coordinated"
//    badge; the contact details stay with the hosts (event_coordination, 006).
import { useEffect, useState } from 'react'
import { EVENT_JOBS, jobLabel, useAttendees, useCoordination, useEvent, useSaveCoordination, useSetEventRole, useTurnout, type Coordination } from '../lib/api'
import { errText, fmtDayTime } from '../lib/format'
import { todayLocal } from './Pbs'

export function TurnoutCard({ eventId }: { eventId: string }) {
  const t = useTurnout(eventId).data
  if (!t) return null
  return (
    <section className="card stack" aria-label="Check-ins">
      <b>Check-ins</b>
      <div className="row" style={{ gap: 8 }}>
        {([['Said going', t.said_going], ['Checked in', t.checked_in], ['Walk-ins', t.walk_ins], ['No-shows', t.no_shows]] as const).map(([l, n]) => (
          <div key={l} className="grow center"><div style={{ fontSize: 22, fontWeight: 800 }}>{n ?? 0}</div><span className="tiny muted">{l}</span></div>
        ))}
      </div>
      <span className="tiny muted">Riders tap “I’m here” on the event page from 2 hours before the start. Walk-ins checked in without an RSVP.</span>
    </section>
  )
}

export function JobsCard({ eventId, jobs }: { eventId: string; jobs: string[] }) {
  const ev = useEvent(eventId)
  const people = useAttendees(eventId)
  const set = useSetEventRole()
  const [handle, setHandle] = useState('')
  const [role, setRole] = useState<string>(jobs[0] ?? '')
  const roles = (ev.data?.decorum?.roles ?? []) as { role: string; handle: string }[]
  const going = (people.data ?? []).filter((p) => p.response === 'going')
  return (
    <section className="card stack" aria-label="Jobs">
      <b>Jobs</b>
      <span className="small muted">{jobs.map(jobLabel).join(', ')}. Riders who are going can get a job; it shows on the event page.</span>
      {roles.map((r) => (
        <div key={`${r.role}-${r.handle}`} className="row small">
          <span className="badge">{jobLabel(r.role)}</span><b className="grow">@{r.handle}</b>
          <button className="link-btn small" disabled={set.isPending} onClick={() => set.mutate({ eventId, handle: r.handle, role: r.role, assign: false })}>Take back</button>
        </div>
      ))}
      <form className="stack" onSubmit={(e) => { e.preventDefault(); set.mutate({ eventId, handle, role, assign: true }, { onSuccess: () => setHandle('') }) }}>
        <div className="row">
          <select className="input grow" value={handle} onChange={(e) => setHandle(e.target.value)} aria-label="Rider">
            <option value="">Pick a rider who’s going…</option>
            {going.map((p) => <option key={p.rider_id} value={p.handle ?? ''}>@{p.handle}</option>)}
          </select>
          <select className="input" value={role} onChange={(e) => setRole(e.target.value)} aria-label="Job" style={{ width: 150 }}>
            {EVENT_JOBS.filter((j) => jobs.includes(j.value)).map((j) => <option key={j.value} value={j.value}>{j.label}</option>)}
          </select>
        </div>
        {set.error && <p className="error" role="alert">{errText(set.error)}</p>}
        <button className="btn" disabled={!handle || set.isPending}>Give the job</button>
      </form>
    </section>
  )
}

const AGENCIES = [['police', 'Police'], ['sheriff', 'Sheriff'], ['state_police', 'State police'], ['municipality', 'City / township'], ['parks', 'Parks'], ['other', 'Other']] as const
const METHODS = [['in_person', 'In person'], ['phone', 'Phone'], ['email', 'Email'], ['permit_application', 'Permit application'], ['other', 'Other']] as const
type Form = Omit<Coordination, 'event_id' | 'recorded_by' | 'created_at' | 'updated_at'>
const EMPTY: Form = { agency_name: '', agency_kind: 'police', contact_name: null, contact_info: null, contacted_on: '', method: 'in_person',
                      permit_number: null, escort_provided: false, outcome_notes: null }

/** mode comes from the kind of event: shown (rides, shows) = the card; optional (lot days) = a link
 *  until there's a record; off = nothing unless a record already exists. */
export function OfficialsCard({ eventId, mode }: { eventId: string; mode: 'off' | 'optional' | 'shown' }) {
  const q = useCoordination(eventId)
  const save = useSaveCoordination()
  const [edit, setEdit] = useState(false)
  const [opened, setOpened] = useState(false)
  const [f, setF] = useState<Form>({ ...EMPTY, contacted_on: todayLocal() })
  const row = q.data
  useEffect(() => {
    if (row) setF({ agency_name: row.agency_name, agency_kind: row.agency_kind, contact_name: row.contact_name, contact_info: row.contact_info,
      contacted_on: row.contacted_on, method: row.method, permit_number: row.permit_number, escort_provided: row.escort_provided, outcome_notes: row.outcome_notes })
  }, [row])
  const put = (k: keyof Form, v: string | boolean | null) => setF({ ...f, [k]: v })

  if (!row && !edit && (mode === 'off' || (mode === 'optional' && !opened))) {
    if (mode === 'off' || q.isLoading) return null
    return <button type="button" className="link-btn small" style={{ alignSelf: 'flex-start' }} onClick={() => { setOpened(true); setEdit(true) }}>
      Talked to the police or the city about this one? Record it</button>
  }

  if (!edit) return (
    <section className="card stack" aria-label="Officials">
      <b>Officials</b>
      {row ? <>
        <span className="small"><span className="badge ok">✓ Officials coordinated</span> {AGENCIES.find((a) => a[0] === row.agency_kind)?.[1]}: {row.agency_name}
          {row.escort_provided ? ' · escort' : ''}{row.permit_number ? ` · permit ${row.permit_number}` : ''}</span>
        <span className="tiny muted">Recorded {row.updated_at ? fmtDayTime(row.updated_at) : ''}. Riders see the badge only — not names or contact info.</span>
      </> : <span className="small muted">Talked to the police, parks or the city about this one? Record it. Riders see an “Officials coordinated” badge;
        the details stay with the hosts. Most useful for ride outs.</span>}
      <button className="btn" onClick={() => setEdit(true)}>{row ? 'Edit' : 'Record it'}</button>
    </section>
  )
  return (
    <form className="card stack" aria-label="Officials" onSubmit={(e) => { e.preventDefault()
        save.mutate({ eventId, row: { ...f, contact_name: f.contact_name || null, contact_info: f.contact_info || null, permit_number: f.permit_number || null,
          outcome_notes: f.outcome_notes || null } }, { onSuccess: () => setEdit(false) }) }}>
      <b>Officials</b>
      <div className="row">
        <select className="input" value={f.agency_kind} onChange={(e) => put('agency_kind', e.target.value)} aria-label="Who" style={{ width: 150 }}>
          {AGENCIES.map(([k, l]) => <option key={k} value={k}>{l}</option>)}
        </select>
        <input className="input grow" value={f.agency_name} onChange={(e) => put('agency_name', e.target.value)} placeholder="Portage PD" aria-label="Agency name" />
      </div>
      <div className="row">
        <label className="field grow"><span className="small muted">When</span>
          <input className="input" type="date" value={f.contacted_on} onChange={(e) => put('contacted_on', e.target.value)} /></label>
        <label className="field grow"><span className="small muted">How</span>
          <select className="input" value={f.method ?? ''} onChange={(e) => put('method', e.target.value)}>
            {METHODS.map(([k, l]) => <option key={k} value={k}>{l}</option>)}
          </select></label>
      </div>
      <input className="input" value={f.contact_name ?? ''} onChange={(e) => put('contact_name', e.target.value)} placeholder="Who you talked to (optional)" aria-label="Contact name" />
      <input className="input" value={f.contact_info ?? ''} onChange={(e) => put('contact_info', e.target.value)} placeholder="Their phone or email (hosts only)" aria-label="Contact info" />
      <input className="input" value={f.permit_number ?? ''} onChange={(e) => put('permit_number', e.target.value)} placeholder="Permit number (if any)" aria-label="Permit number" />
      <label className="check"><input type="checkbox" checked={f.escort_provided} onChange={(e) => put('escort_provided', e.target.checked)} /><span>They’re providing an escort</span></label>
      <textarea className="input" rows={2} value={f.outcome_notes ?? ''} onChange={(e) => put('outcome_notes', e.target.value)} placeholder="What they said (hosts only)" aria-label="Notes" />
      {save.error && <p className="error" role="alert">{errText(save.error)}</p>}
      <div className="row">
        <button type="button" className="btn grow" onClick={() => setEdit(false)}>Cancel</button>
        <button className="btn ink grow" disabled={!f.agency_name.trim() || !f.contacted_on || save.isPending}>Save</button>
      </div>
      {row && <button type="button" className="link-btn small" style={{ color: 'var(--stop)' }} disabled={save.isPending}
        onClick={() => save.mutate({ eventId, remove: true }, { onSuccess: () => { setEdit(false); setF({ ...EMPTY, contacted_on: todayLocal() }) } })}>Remove the record</button>}
    </form>
  )
}
