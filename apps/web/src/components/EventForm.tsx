// The event form, shared by "Host something" (create) and "Edit event".
// It only collects values; the page decides what to do with them (create, or send just the changes).
// What it asks for follows the kind of event (event_type, 031): the start's name ("Roll out"), what the
// place is called, whether there are spot rules, saved spots / lot permission, a cap, and the kind's own
// details (who a memorial ride is for, a track day's fee…). Change those in the database, not here.
import { useEffect, useState } from 'react'
import { AddressSearch } from './AddressSearch'
import { PlacePicker } from './PlacePicker'
import { useEventTypes, useMyOrgs, useMySpots, usePlacePoint, useTypeDetails, type MySpot, type Place } from '../lib/api'
import { detailProblem, switchKind } from '../lib/eventKinds'
import { permissionBadge } from '../lib/permission'
import { endTimeProblem } from '../lib/eventTime'
import { errText, toLocalInput } from '../lib/format'

export type Visibility = 'invite_only' | 'friends' | 'org' | 'public'

export type EventFormValues = {
  type: string; title: string; start: string; end: string; visibility: Visibility; hostOrgId: string
  description: string; houseRules: string; revealAt: string; requiresRsvp: boolean; capacity: string
  placeName: string; address: string; meetNotes: string
  spotId: string                                          // a saved spot ('' = typed in)
  saveSpot: boolean                                       // save what was typed as a new spot
  area: { label: string; placeId?: number } | null       // null = use my home city (create only)
  pin: { lat: number; lng: number } | null
  details: Record<string, string>                         // the kind's own fields (event_type_detail key → value)
}

export const blankEvent = (): EventFormValues => ({
  type: 'LOT_DAY', title: '', start: '', end: '', visibility: 'invite_only', hostOrgId: '',
  description: '', houseRules: '', revealAt: '', requiresRsvp: true, capacity: '',
  placeName: '', address: '', meetNotes: '', spotId: '', saveSpot: false, area: null, pin: null, details: {}
})

// Quick reveal times, worked out from the start time. Null when it would be in the past or after the start.
function revealPreset(start: string, which: 'night_before' | 'morning_of'): string | null {
  if (!start) return null
  const s = new Date(start)
  const r = new Date(s)
  if (which === 'night_before') { r.setDate(r.getDate() - 1); r.setHours(18, 0, 0, 0) } else r.setHours(8, 0, 0, 0)
  return r < new Date() || r >= s ? null : toLocalInput(r)
}

export function EventForm({ mode, initial, homeLabel, homePlaceId, myHandle, hostLabel, pending, error, submitLabel, onSubmit }: {
  mode: 'create' | 'edit'
  initial: EventFormValues
  homeLabel: string            // shown when area is null
  homePlaceId?: number | null  // where address search looks first when area is null
  myHandle?: string
  hostLabel?: string           // edit mode: who hosts it (can't be changed)
  pending: boolean
  error: unknown
  submitLabel: (v: EventFormValues) => string
  onSubmit: (v: EventFormValues) => void
}) {
  const types = useEventTypes()
  const typeDetails = useTypeDetails()
  const orgs = useMyOrgs()
  const adminOrgs = (orgs.data ?? []).filter((o) => o.membership_status === 'active' && (o.role === 'owner' || o.role === 'admin'))
  const [f, setF] = useState<EventFormValues>(initial)
  const [locErr, setLocErr] = useState<string | null>(null)
  const kind = (types.data ?? []).find((t) => t.code === f.type)
  const fields = (typeDetails.data ?? []).filter((d) => d.event_type_id === kind?.event_type_id)
  // A new event starts with its kind's house rules (and spot rules) once the kinds have loaded.
  useEffect(() => {
    if (mode === 'create' && kind && !f.houseRules) setF((cur) => switchKind(cur, undefined, kind, typeDetails.data ?? [], 'create'))
  }, [mode, kind]) // eslint-disable-line react-hooks/exhaustive-deps
  const pickKind = (code: string) => {
    const to = (types.data ?? []).find((t) => t.code === code)
    if (to) setF(switchKind(f, kind, to, typeDetails.data ?? [], mode))
  }
  // Address search looks around the event's town first.
  const town = usePlacePoint(f.area?.placeId ?? homePlaceId).data
  // A pin that came from picking a suggestion goes away if the address is then retyped (so Navigate can't
  // point at the old place). A pin from "I'm at the spot" stays.
  const [pinFromSearch, setPinFromSearch] = useState(false)
  const near = town ? { lat: Number(town.latitude), lng: Number(town.longitude) } : null
  const setDetail = (key: string, v: string) => setF({ ...f, details: { ...f.details, [key]: v } })
  const spots = useMySpots()
  const set = (k: keyof EventFormValues) => (e: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement | HTMLSelectElement>) =>
    setF({ ...f, [k]: e.target.type === 'checkbox' ? (e.target as HTMLInputElement).checked : e.target.value })
  // Typing a different place, address or pin unlinks the saved spot (the database does the same).
  const setPlace = (k: 'placeName' | 'address') => (e: React.ChangeEvent<HTMLInputElement>) =>
    setF({ ...f, [k]: e.target.value, spotId: '' })

  // Saved spots I can host at, as me or as the crew I'm hosting as.
  const usable = !kind?.uses_lot_permission ? [] : (spots.data ?? []).filter((s) => !s.archived_at
    && (s.i_can_host || (!!f.hostOrgId && (s.shared_with_my_crews ?? []).includes(f.hostOrgId)) || s.spot_id === f.spotId))
  const picked = (spots.data ?? []).find((s) => s.spot_id === f.spotId)
  const pickSpot = (id: string) => {
    const s = (spots.data ?? []).find((x) => x.spot_id === id)
    if (!s) return setF({ ...f, spotId: '' })
    setF({ ...f, spotId: s.spot_id!, saveSpot: false, placeName: s.name ?? '', address: s.address ?? '',
      pin: s.latitude != null && s.longitude != null ? { lat: Number(s.latitude), lng: Number(s.longitude) } : null })
  }

  const areaLabel = f.area?.label ?? homeLabel
  const crewName = mode === 'edit' ? (f.hostOrgId ? hostLabel : undefined) : adminOrgs.find((o) => o.org_id === f.hostOrgId)?.name

  // Switching back to hosting as yourself can't keep "Crew only".
  const setHost = (e: React.ChangeEvent<HTMLSelectElement>) =>
    setF({ ...f, hostOrgId: e.target.value, visibility: !e.target.value && f.visibility === 'org' ? 'invite_only' : f.visibility })

  const pinHere = () => {
    setLocErr(null)
    navigator.geolocation.getCurrentPosition(
      (p) => setF((cur) => ({ ...cur, spotId: '', pin: { lat: +p.coords.latitude.toFixed(5), lng: +p.coords.longitude.toFixed(5) } })),
      () => setLocErr('Could not get your location — type the address instead.'),
      { enableHighAccuracy: true, timeout: 15000 }
    )
  }

  const hasSpot = !!(f.placeName.trim() || f.address.trim() || f.pin)
  const spotRules = kind?.spot_rules ?? 'hidden'
  const spotWideOpen = spotRules === 'hidden' && f.visibility === 'public' && hasSpot && !f.requiresRsvp && !f.revealAt
  // Checked live while picking; Post stays off until it's fixed (the database refuses it too).
  const endProblem = endTimeProblem(f.start, f.end)
  const detailsOk = fields.every((d) => !detailProblem(d, f.details[d.key]))
  const canSubmit = f.title.trim().length >= 3 && !!f.start && !endProblem && detailsOk && !!areaLabel && !pending

  const options: { v: Visibility; tag: string; name: string; note: string; off?: string }[] = [
    { v: 'invite_only', tag: 'Private', name: 'Invite only',
      note: mode === 'create' ? 'Only the riders and crews you invite. You add them right after posting. Guests can’t pass it along.'
                              : 'Only the riders and crews you invite. Anyone already going or maybe keeps their spot (they get invited).' },
    { v: 'friends', tag: 'Limited', name: crewName ? 'Your friends + the crew' : 'Your friends',
      note: crewName ? `Your accepted friends and members of ${crewName}.` : 'Your accepted friends only. Guests can’t pass it along.' },
    { v: 'org', tag: 'Limited', name: crewName ? `${crewName} only` : 'Crew only',
      note: crewName ? `Members of ${crewName}, nobody else.` : '',
      off: crewName ? undefined : mode === 'edit' ? 'Only for events hosted as a crew.'
        : adminOrgs.length ? 'Pick a crew under “Host as” first.' : 'For crew admins — host as your crew.' },
    { v: 'public', tag: 'Public', name: 'Anyone on LotDaze',
      note: 'Shows up in near-me search for everyone. The spot still follows your spot rules below.' }
  ]

  return (
    <>
      <label className="field"><span className="label" style={{ margin: 0 }}>What</span>
        <select className="input" value={f.type} onChange={(e) => pickKind(e.target.value)}>
          {(types.data ?? []).map((t) => <option key={t.code} value={t.code}>{t.name}</option>)}
        </select>
        {kind?.blurb && <span className="tiny muted">{kind.blurb}</span>}</label>
      <label className="field"><span className="label" style={{ margin: 0 }}>Name it</span>
        <input className="input" value={f.title} onChange={set('title')} placeholder="Sunday Lot Day" maxLength={120} /></label>
      <div className="row">
        <label className="field grow"><span className="small muted">{kind?.start_label ?? 'Starts'}</span><input className="input" type="datetime-local" value={f.start} onChange={set('start')} /></label>
        <label className="field grow"><span className="small muted">{kind?.end_label ?? 'Ends'} (optional)</span><input className="input" type="datetime-local" value={f.end} onChange={set('end')}
          min={f.start || undefined} aria-invalid={!!endProblem} aria-describedby={endProblem ? 'end-problem' : undefined} /></label>
      </div>
      {endProblem && <p id="end-problem" className="error" role="alert" style={{ margin: 0 }}>{endProblem}</p>}

      {fields.length > 0 && (
        <div className="card stack" aria-label={`${kind?.name} details`}>
          <b>{kind?.name}</b>
          {fields.map((d) => {
            const problem = f.details[d.key]?.trim() ? detailProblem(d, f.details[d.key]) : null
            return (
              <label key={d.key} className="field">
                <span className="small muted">{d.label}{d.is_required ? '' : ' (optional)'}{d.follows_spot ? ' — shown with the spot' : ''}</span>
                <span className="row" style={{ gap: 6 }}>
                  {d.kind === 'money' && <b aria-hidden>$</b>}
                  <input className="input grow" value={f.details[d.key] ?? ''} onChange={(e) => setDetail(d.key, e.target.value)}
                    type={d.kind === 'url' ? 'url' : 'text'} inputMode={d.kind === 'money' ? 'decimal' : undefined}
                    maxLength={d.kind === 'url' ? 500 : 300} placeholder={d.hint ?? undefined} aria-invalid={!!problem} />
                </span>
                {problem && <span className="tiny error" style={{ padding: '4px 8px' }}>{problem}</span>}
              </label>
            )
          })}
        </div>
      )}

      {mode === 'create' && adminOrgs.length > 0 && (
        <label className="field"><span className="label" style={{ margin: 0 }}>Host as</span>
          <select className="input" value={f.hostOrgId} onChange={setHost}>
            <option value="">Me ({myHandle})</option>
            {adminOrgs.map((o) => <option key={o.org_id!} value={o.org_id!}>{o.name}</option>)}
          </select></label>
      )}
      {mode === 'edit' && hostLabel && <p className="small muted" style={{ margin: 0 }}>Hosted as <b>{hostLabel}</b> (can’t be changed)</p>}

      <fieldset className="choices" role="radiogroup" aria-label="Who can see it">
        <legend className="label" style={{ margin: '0 0 6px' }}>Who can see it</legend>
        {options.map((o) => (
          <label key={o.v} className={`choice${f.visibility === o.v ? ' on' : ''}${o.off ? ' off' : ''}`}>
            <input type="radio" name="visibility" value={o.v} checked={f.visibility === o.v} disabled={!!o.off}
              onChange={() => setF({ ...f, visibility: o.v })} />
            <span className="grow">
              <span className="row" style={{ gap: 8 }}>
                <span className={`badge ${o.tag === 'Public' ? 'warn' : o.tag === 'Private' ? 'ok' : ''}`}>{o.tag}</span>
                <b>{o.name}</b>
              </span>
              <span className="small muted" style={{ display: 'block', marginTop: 2 }}>{o.off ?? o.note}</span>
            </span>
          </label>
        ))}
      </fieldset>

      <div className="card stack">
        <b>Area</b>
        <span className="small muted">Shown to everyone who can see the event, and used for distance. Town only.</span>
        {areaLabel ? <span>{areaLabel} {mode === 'create' && f.area && <button className="link-btn small" onClick={() => setF({ ...f, area: null })}>Use home</button>}</span> : null}
        <PlacePicker label="Different town?" onPick={(p: Place) => setF({ ...f, area: { label: p.label, placeId: p.place_id } })} />
      </div>

      <div className="card stack">
        <b>{kind?.place_label ?? 'The spot'}</b>
        <span className="small muted">Optional — you can add it later.{spotRules === 'none' ? ' Everyone who can see the event sees it.' : ' Only riders your spot rules allow ever see it.'}</span>
        {usable.length > 0 && (
          <label className="field"><span className="small muted">Saved spot</span>
            <select className="input" value={f.spotId} onChange={(e) => pickSpot(e.target.value)}>
              <option value="">— Type a place instead —</option>
              {usable.map((s) => <option key={s.spot_id!} value={s.spot_id!}>{s.name}{s.owner_org_name ? ` (${s.owner_org_name})` : ''}</option>)}
            </select></label>
        )}
        {picked && <SpotStatus spot={picked} />}
        <input className="input" value={f.placeName} onChange={setPlace('placeName')} placeholder={`Place name (${kind?.place_hint ?? 'Old Kmart lot'})`} />
        <AddressSearch value={f.address} near={near}
          onChange={(address) => { setF({ ...f, address, spotId: '', pin: pinFromSearch ? null : f.pin }); setPinFromSearch(false) }}
          onPick={(s) => { setPinFromSearch(true); setF({ ...f, spotId: '', address: s.address, placeName: f.placeName.trim() ? f.placeName : s.label,
                                 pin: { lat: +s.lat.toFixed(5), lng: +s.lng.toFixed(5) } }) }} />
        <input className="input" value={f.meetNotes} onChange={set('meetNotes')} placeholder="Meet notes (back lot by the docks)" />
        <div className="row">
          <button type="button" className="btn grow" onClick={pinHere}>{f.pin ? `Pinned: ${f.pin.lat}, ${f.pin.lng}` : 'I’m at the spot — pin my location'}</button>
          {f.pin && <button type="button" className="link-btn small" onClick={() => setF({ ...f, pin: null, spotId: '' })}>Clear pin</button>}
        </div>
        {locErr && <p className="error">{locErr}</p>}
        {kind?.uses_lot_permission && !f.spotId && f.placeName.trim() && (
          <label className="check"><input type="checkbox" checked={f.saveSpot} onChange={set('saveSpot')} />
            <span>Save this spot to <b>My spots</b> <span className="muted">— reuse it, keep the owner’s OK on file, share it</span></span></label>
        )}

        {spotRules !== 'none' && <>
        <b style={{ marginTop: 6 }}>Spot rules</b>
        {spotRules === 'open' && <span className="small muted">Usually out in the open for this kind of event — hold it back if you need to.</span>}
        <label className="check"><input type="checkbox" checked={f.requiresRsvp} onChange={set('requiresRsvp')} />
          <span>Only riders who RSVP <b>going</b> or <b>maybe</b> see the spot {spotRules === 'hidden' && <span className="muted">(recommended)</span>}</span></label>
        <span className="small muted">Hold it back until…</span>
        <div className="seg" role="group" aria-label="Reveal the spot">
          {([['', 'No wait'], ['night_before', 'Night before'], ['morning_of', 'Morning of']] as const).map(([k, label]) => {
            const value = k ? revealPreset(f.start, k) : ''
            const pressed = k ? !!value && f.revealAt === value : !f.revealAt
            return <button key={k || 'now'} type="button" aria-pressed={pressed} disabled={value === null}
              onClick={() => setF({ ...f, revealAt: value ?? '' })}>{label}</button>
          })}
        </div>
        <label className="field"><span className="small muted">…or pick a time</span>
          <input className="input" type="datetime-local" value={f.revealAt} onChange={set('revealAt')} /></label>
        </>}
        {spotWideOpen && (
          <p className="error" role="alert" style={{ margin: 0 }}>
            Heads up: this is public with no spot rules, so anyone on LotDaze sees the exact spot{mode === 'create' ? ' the moment you post' : ''}.
          </p>
        )}
      </div>

      <label className="field"><span className="label" style={{ margin: 0 }}>House rules</span>
        <textarea className="input" value={f.houseRules} onChange={set('houseRules')} /></label>
      <label className="field"><span className="label" style={{ margin: 0 }}>Details (optional)</span>
        <textarea className="input" value={f.description} onChange={set('description')} placeholder="What to bring, rain plan, anything else…" /></label>
      {kind?.uses_capacity !== false && (
        <label className="field"><span className="small muted">Cap (optional)</span>
          <input className="input" type="number" min={1} value={f.capacity} onChange={set('capacity')} placeholder="No limit" /></label>
      )}

      {!!error && <p className="error" role="alert">{errText(error)}</p>}
      <button className="btn paint block" disabled={!canSubmit} onClick={() => onSubmit({ ...f, area: f.area ?? (homeLabel ? { label: homeLabel } : null) })}>
        {submitLabel(f)}
      </button>
    </>
  )
}

/** The saved spot's permission today, for the host while they pick it. */
function SpotStatus({ spot }: { spot: MySpot }) {
  const b = permissionBadge(spot.permission_status)
  if (!b) return null
  return (
    <div className="row small">
      <span className={`badge ${b.cls}`}>{b.short}</span>
      <span className="muted grow">{spot.expires_on ? `through ${spot.expires_on}` : spot.permission_status?.startsWith('confirmed') ? 'no end date' : ''}
        {spot.permission_status?.startsWith('confirmed') ? '' : ' — record the owner’s OK in My spots'}</span>
    </div>
  )
}
