// Host an event. Private by default: a new event is invite-only and its spot stays locked until a
// rider is invited AND RSVPs. The host opens it up on purpose (Limited or Public).
// Using "my current location" here stores the precise spot — on purpose, because the host is choosing
// to share it under the reveal rules. (Riders' own locations are never stored; see lib/location.ts.)
import { useState } from 'react'
import { useNavigate, Link } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { PlacePicker } from '../components/PlacePicker'
import { Title } from '../components/Street'
import { useCreateEvent, useEventTypes, useMe, useMyOrgs, type Place } from '../lib/api'
import { errText } from '../lib/format'

const DEFAULT_RULES = 'Respect the lot. No street riding on the way in or out. Pack out your trash. Gone by dark.'
const toIso = (local: string) => (local ? new Date(local).toISOString() : undefined)

type Visibility = 'invite_only' | 'friends' | 'org' | 'public'

// "2026-12-06T13:00" style string for <input type="datetime-local">, in the phone's own time zone.
const toLocalInput = (d: Date) => {
  const p = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`
}
// Quick reveal times, worked out from the start time. Null when it would be in the past or after the start.
function revealPreset(start: string, which: 'night_before' | 'morning_of'): string | null {
  if (!start) return null
  const s = new Date(start)
  const r = new Date(s)
  if (which === 'night_before') { r.setDate(r.getDate() - 1); r.setHours(18, 0, 0, 0) } else r.setHours(8, 0, 0, 0)
  return r < new Date() || r >= s ? null : toLocalInput(r)
}

export function Host() {
  const nav = useNavigate()
  const { data: me } = useMe()
  const types = useEventTypes()
  const orgs = useMyOrgs()
  const create = useCreateEvent()
  const adminOrgs = (orgs.data ?? []).filter((o) => o.membership_status === 'active' && (o.role === 'owner' || o.role === 'admin'))

  const [f, setF] = useState({
    type: 'LOT_DAY', title: '', start: '', end: '', visibility: 'invite_only' as Visibility,
    hostOrgId: '', description: '', houseRules: DEFAULT_RULES, revealAt: '', requiresRsvp: true, capacity: '',
    placeName: '', address: '', meetNotes: ''
  })
  const [area, setArea] = useState<Place | null>(null)
  const [spot, setSpot] = useState<{ lat: number; lng: number } | null>(null)
  const [locErr, setLocErr] = useState<string | null>(null)
  const set = (k: keyof typeof f) => (e: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement | HTMLSelectElement>) =>
    setF({ ...f, [k]: e.target.type === 'checkbox' ? (e.target as HTMLInputElement).checked : e.target.value })

  const homeLabel = me?.home ? `${me.home.name}, ${me.home.state}` : ''
  const areaLabel = area?.label ?? homeLabel
  const crew = adminOrgs.find((o) => o.org_id === f.hostOrgId)

  // Switching back to hosting as yourself can't keep "Crew only".
  const setHost = (e: React.ChangeEvent<HTMLSelectElement>) =>
    setF({ ...f, hostOrgId: e.target.value, visibility: !e.target.value && f.visibility === 'org' ? 'invite_only' : f.visibility })

  const pinHere = () => {
    setLocErr(null)
    navigator.geolocation.getCurrentPosition(
      (p) => setSpot({ lat: +p.coords.latitude.toFixed(5), lng: +p.coords.longitude.toFixed(5) }),
      () => setLocErr('Could not get your location — type the address instead.'),
      { enableHighAccuracy: true, timeout: 15000 }
    )
  }

  const hasSpot = !!(f.placeName.trim() || f.address.trim() || spot)
  const spotWideOpen = f.visibility === 'public' && hasSpot && !f.requiresRsvp && !f.revealAt

  const submit = () => create.mutate({
    type: f.type, title: f.title.trim(), startsAt: toIso(f.start)!, endsAt: toIso(f.end), areaLabel, areaPlaceId: area?.place_id,
    visibility: f.visibility, hostOrgId: f.hostOrgId || undefined,
    description: f.description, houseRules: f.houseRules, revealAt: toIso(f.revealAt), requiresRsvp: f.requiresRsvp,
    capacity: f.capacity ? Number(f.capacity) : undefined, placeName: f.placeName.trim() || (spot ? 'Spot' : undefined),
    address: f.address, meetNotes: f.meetNotes, lat: spot?.lat, lng: spot?.lng
  }, {
    // Invite-only events open straight onto the invite box — nobody can see it until you add people.
    onSuccess: (e) => nav(`/e/${e.event_id}${f.visibility === 'invite_only' ? '?invite=1' : ''}`, { replace: true })
  })

  const canSubmit = f.title.trim().length >= 3 && f.start && areaLabel && !create.isPending

  const options: { v: Visibility; tag: string; name: string; note: string; off?: string }[] = [
    { v: 'invite_only', tag: 'Private', name: 'Invite only',
      note: 'Only the riders and crews you invite. You add them right after posting. Guests can’t pass it along.' },
    { v: 'friends', tag: 'Limited', name: crew ? 'Your friends + the crew' : 'Your friends',
      note: crew ? `Your accepted friends and members of ${crew.name}.` : 'Your accepted friends only. Guests can’t pass it along.' },
    { v: 'org', tag: 'Limited', name: crew ? `${crew.name} only` : 'Crew only',
      note: crew ? `Members of ${crew.name}, nobody else.` : '',
      off: crew ? undefined : adminOrgs.length ? 'Pick a crew under “Host as” first.' : 'For crew admins — host as your crew.' },
    { v: 'public', tag: 'Public', name: 'Anyone on LotDaze',
      note: 'Shows up in near-me search for everyone. The spot still follows your spot rules below.' }
  ]

  return (
    <main className="page no-tabs">
      <Link to="/" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />Home</Link>
      <Title size="lg">Host something</Title>

      <label className="field"><span className="label" style={{ margin: 0 }}>What</span>
        <select className="input" value={f.type} onChange={set('type')}>
          {(types.data ?? []).map((t) => <option key={t.code} value={t.code}>{t.name}</option>)}
        </select></label>
      <label className="field"><span className="label" style={{ margin: 0 }}>Name it</span>
        <input className="input" value={f.title} onChange={set('title')} placeholder="Sunday Lot Day" maxLength={120} /></label>
      <div className="row">
        <label className="field grow"><span className="small muted">Starts</span><input className="input" type="datetime-local" value={f.start} onChange={set('start')} /></label>
        <label className="field grow"><span className="small muted">Ends (optional)</span><input className="input" type="datetime-local" value={f.end} onChange={set('end')} /></label>
      </div>

      {adminOrgs.length > 0 && (
        <label className="field"><span className="label" style={{ margin: 0 }}>Host as</span>
          <select className="input" value={f.hostOrgId} onChange={setHost}>
            <option value="">Me ({me?.handle})</option>
            {adminOrgs.map((o) => <option key={o.org_id!} value={o.org_id!}>{o.name}</option>)}
          </select></label>
      )}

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
        {area || homeLabel ? <span>{areaLabel} {area && <button className="link-btn small" onClick={() => setArea(null)}>Use home</button>}</span> : null}
        <PlacePicker label="Different town?" onPick={setArea} />
      </div>

      <div className="card stack">
        <b>The spot</b>
        <span className="small muted">Optional — you can add it later. Only riders your spot rules allow ever see it.</span>
        <input className="input" value={f.placeName} onChange={set('placeName')} placeholder="Place name (Old Kmart lot)" />
        <input className="input" value={f.address} onChange={set('address')} placeholder="Address (for Navigate)" />
        <input className="input" value={f.meetNotes} onChange={set('meetNotes')} placeholder="Meet notes (back lot by the docks)" />
        <button type="button" className="btn" onClick={pinHere}>{spot ? `Pinned: ${spot.lat}, ${spot.lng}` : 'I’m at the spot — pin my location'}</button>
        {locErr && <p className="error">{locErr}</p>}

        <b style={{ marginTop: 6 }}>Spot rules</b>
        <label className="check"><input type="checkbox" checked={f.requiresRsvp} onChange={set('requiresRsvp')} />
          <span>Only riders who RSVP <b>going</b> or <b>maybe</b> see the spot <span className="muted">(recommended)</span></span></label>
        <span className="small muted">Hold it back until…</span>
        <div className="seg" role="group" aria-label="Reveal the spot">
          {([['', 'Post time'], ['night_before', 'Night before'], ['morning_of', 'Morning of']] as const).map(([k, label]) => {
            const value = k ? revealPreset(f.start, k) : ''
            const pressed = k ? !!value && f.revealAt === value : !f.revealAt
            return <button key={k || 'now'} type="button" aria-pressed={pressed} disabled={value === null}
              onClick={() => setF({ ...f, revealAt: value ?? '' })}>{label}</button>
          })}
        </div>
        <label className="field"><span className="small muted">…or pick a time</span>
          <input className="input" type="datetime-local" value={f.revealAt} onChange={set('revealAt')} /></label>
        {spotWideOpen && (
          <p className="error" role="alert" style={{ margin: 0 }}>
            Heads up: this is public with no spot rules, so anyone on LotDaze sees the exact spot the moment you post.
          </p>
        )}
      </div>

      <label className="field"><span className="label" style={{ margin: 0 }}>House rules</span>
        <textarea className="input" value={f.houseRules} onChange={set('houseRules')} /></label>
      <label className="field"><span className="label" style={{ margin: 0 }}>Details (optional)</span>
        <textarea className="input" value={f.description} onChange={set('description')} placeholder="What to bring, skill level, rain plan…" /></label>
      <label className="field"><span className="small muted">Cap (optional)</span>
        <input className="input" type="number" min={1} value={f.capacity} onChange={set('capacity')} placeholder="No limit" /></label>

      {create.error && <p className="error" role="alert">{errText(create.error)}</p>}
      <button className="btn paint block" disabled={!canSubmit} onClick={submit}>
        {f.visibility === 'invite_only' ? 'Post it, then invite' : 'Post it'}
      </button>
    </main>
  )
}
