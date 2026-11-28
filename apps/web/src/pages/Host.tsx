// Host an event. The spot is optional and can be hidden until a reveal time. Using "my current
// location" here stores the precise spot — on purpose, because the host is choosing to share it
// under the reveal rules. (Riders' own locations are never stored; see lib/location.ts.)
import { useState } from 'react'
import { useNavigate, Link } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { PlacePicker } from '../components/PlacePicker'
import { Title } from '../components/Street'
import { useCreateEvent, useEventTypes, useMe, useMyOrgs, type Place } from '../lib/api'
import { errText } from '../lib/format'

const DEFAULT_RULES = 'Respect the lot. No street riding on the way in or out. Pack out your trash. Gone by dark.'
const toIso = (local: string) => (local ? new Date(local).toISOString() : undefined)

export function Host() {
  const nav = useNavigate()
  const { data: me } = useMe()
  const types = useEventTypes()
  const orgs = useMyOrgs()
  const create = useCreateEvent()
  const adminOrgs = (orgs.data ?? []).filter((o) => o.membership_status === 'active' && (o.role === 'owner' || o.role === 'admin'))

  const [f, setF] = useState({
    type: 'LOT_DAY', title: '', start: '', end: '', visibility: 'friends' as 'public' | 'friends' | 'org' | 'invite_only',
    hostOrgId: '', description: '', houseRules: DEFAULT_RULES, revealAt: '', requiresRsvp: false, capacity: '',
    placeName: '', address: '', meetNotes: ''
  })
  const [area, setArea] = useState<Place | null>(null)
  const [spot, setSpot] = useState<{ lat: number; lng: number } | null>(null)
  const [locErr, setLocErr] = useState<string | null>(null)
  const set = (k: keyof typeof f) => (e: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement | HTMLSelectElement>) =>
    setF({ ...f, [k]: e.target.type === 'checkbox' ? (e.target as HTMLInputElement).checked : e.target.value })

  const homeLabel = me?.home ? `${me.home.name}, ${me.home.state}` : ''
  const areaLabel = area?.label ?? homeLabel

  const pinHere = () => {
    setLocErr(null)
    navigator.geolocation.getCurrentPosition(
      (p) => setSpot({ lat: +p.coords.latitude.toFixed(5), lng: +p.coords.longitude.toFixed(5) }),
      () => setLocErr('Could not get your location — type the address instead.'),
      { enableHighAccuracy: true, timeout: 15000 }
    )
  }

  const submit = () => create.mutate({
    type: f.type, title: f.title.trim(), startsAt: toIso(f.start)!, endsAt: toIso(f.end), areaLabel, areaPlaceId: area?.place_id,
    visibility: f.hostOrgId ? f.visibility : f.visibility === 'org' ? 'friends' : f.visibility, hostOrgId: f.hostOrgId || undefined,
    description: f.description, houseRules: f.houseRules, revealAt: toIso(f.revealAt), requiresRsvp: f.requiresRsvp,
    capacity: f.capacity ? Number(f.capacity) : undefined, placeName: f.placeName.trim() || (spot ? 'Spot' : undefined),
    address: f.address, meetNotes: f.meetNotes, lat: spot?.lat, lng: spot?.lng
  }, { onSuccess: (e) => nav(`/e/${e.event_id}`, { replace: true }) })

  const canSubmit = f.title.trim().length >= 3 && f.start && areaLabel && !create.isPending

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
          <select className="input" value={f.hostOrgId} onChange={set('hostOrgId')}>
            <option value="">Me ({me?.handle})</option>
            {adminOrgs.map((o) => <option key={o.org_id!} value={o.org_id!}>{o.name}</option>)}
          </select></label>
      )}
      <label className="field"><span className="label" style={{ margin: 0 }}>Who can see it</span>
        <select className="input" value={f.visibility} onChange={set('visibility')}>
          <option value="friends">Friends{f.hostOrgId ? ' + crew' : ''}</option>
          {f.hostOrgId && <option value="org">Crew only</option>}
          <option value="invite_only">Invite only</option>
          <option value="public">Anyone on LotDaze</option>
        </select></label>

      <div className="card stack">
        <b>Area</b>
        <span className="small muted">Shown to everyone who can see the event, and used for distance. Town only.</span>
        {area || homeLabel ? <span>{areaLabel} {area && <button className="link-btn small" onClick={() => setArea(null)}>Use home</button>}</span> : null}
        <PlacePicker label="Different town?" onPick={setArea} />
      </div>

      <div className="card stack">
        <b>The spot</b>
        <span className="small muted">Optional. Only riders allowed by your settings below ever see it.</span>
        <input className="input" value={f.placeName} onChange={set('placeName')} placeholder="Place name (Old Kmart lot)" />
        <input className="input" value={f.address} onChange={set('address')} placeholder="Address (for Navigate)" />
        <input className="input" value={f.meetNotes} onChange={set('meetNotes')} placeholder="Meet notes (back lot by the docks)" />
        <button type="button" className="btn" onClick={pinHere}>{spot ? `Pinned: ${spot.lat}, ${spot.lng}` : 'I’m at the spot — pin my location'}</button>
        {locErr && <p className="error">{locErr}</p>}
        <label className="field"><span className="small muted">Reveal the spot at (optional)</span>
          <input className="input" type="datetime-local" value={f.revealAt} onChange={set('revealAt')} /></label>
        <label className="check"><input type="checkbox" checked={f.requiresRsvp} onChange={set('requiresRsvp')} />
          <span>Only riders who RSVP going or maybe see the spot</span></label>
      </div>

      <label className="field"><span className="label" style={{ margin: 0 }}>House rules</span>
        <textarea className="input" value={f.houseRules} onChange={set('houseRules')} /></label>
      <label className="field"><span className="label" style={{ margin: 0 }}>Details (optional)</span>
        <textarea className="input" value={f.description} onChange={set('description')} placeholder="What to bring, skill level, rain plan…" /></label>
      <label className="field"><span className="small muted">Cap (optional)</span>
        <input className="input" type="number" min={1} value={f.capacity} onChange={set('capacity')} placeholder="No limit" /></label>

      {create.error && <p className="error" role="alert">{errText(create.error)}</p>}
      <button className="btn paint block" disabled={!canSubmit} onClick={submit}>Post it</button>
    </main>
  )
}
