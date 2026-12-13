import { useRef, useState, type ReactNode } from 'react'
import { Link } from 'react-router-dom'
import { PlacePicker } from '../components/PlacePicker'
import { Title } from '../components/Street'
import { FEEDBACK_STATUS, jobLabel, useMyRidingStyles, useMyStaff, useRidingStyles, useToggleRidingStyle, avatarSrc, useAddBike, useGaragePhotos, useHostedEvents, useMarkNoticeRead, useMe, useMyAwards, useMyBikes, useMySpots, useNotifications, useSetAvatar, useSetBikePhoto, useUpdateMe, type Notice } from '../lib/api'
import { daysUntil } from '../lib/permission'
import { Avatar } from '../components/Avatar'
import { PhotoViewer } from '../components/PhotoViewer'
import { FeedbackForm } from '../components/FeedbackForm'
import { errText } from '../lib/format'
import { supabase } from '../lib/supabase'
import { useTheme, type ThemeMode } from '../lib/theme'

export function Me() {
  const { data: me } = useMe()
  const update = useUpdateMe()
  const bikes = useMyBikes(me?.rider_id)
  const addBike = useAddBike()
  const awards = useMyAwards()
  const hosted = useHostedEvents()
  const spots = useMySpots()
  const notices = useNotifications()
  const markRead = useMarkNoticeRead()
  const { mode, setMode } = useTheme()
  const [editCity, setEditCity] = useState(false)
  const [viewPic, setViewPic] = useState(false)
  const [bike, setBike] = useState({ make: '', model: '', year: '' })
  const setAvatar = useSetAvatar()
  const setBikePhoto = useSetBikePhoto()
  const photos = useGaragePhotos((bikes.data ?? []).flatMap((b) => (b.photo_url ? [b.photo_url] : [])))
  const avatarInput = useRef<HTMLInputElement>(null)
  const bikeInput = useRef<HTMLInputElement>(null)
  const [photoFor, setPhotoFor] = useState<{ bikeId: string; oldPath: string | null } | null>(null)
  if (!me) return null

  const upcomingHosted = (hosted.data ?? []).filter((e) => e.status === 'scheduled' && new Date(e.starts_at!) > new Date()).length
  const propers = (awards.data ?? []).filter((a) => a.stage === 'proper').length
  const pending = (awards.data ?? []).filter((a) => a.stage === 'witnessed' || a.stage === 'logged').length
  const spotCount = (spots.data ?? []).filter((s) => !s.archived_at).length
  const endingSoon = (spots.data ?? []).filter((s) => s.i_manage && !s.archived_at && s.expires_on
    && daysUntil(s.expires_on) >= 0 && daysUntil(s.expires_on) <= 14).length

  return (
    <main className="page">
      <section className="row" style={{ gap: 14 }}>
        <button type="button" onClick={() => (me.avatar_url ? setViewPic(true) : avatarInput.current?.click())}
          aria-label={me.avatar_url ? 'See or change profile picture' : 'Add a profile picture'}
          style={{ border: 0, background: 'none', padding: 0, cursor: 'pointer', position: 'relative' }} disabled={setAvatar.isPending}>
          <Avatar handle={me.handle} path={me.avatar_url} size="lg" viewable={false} />
          <span className="sticker host" style={{ position: 'absolute', bottom: -4, right: -6 }}>{setAvatar.isPending ? '…' : me.avatar_url ? 'Edit' : '+ Pic'}</span>
        </button>
        {me.avatar_url && (
          <PhotoViewer src={avatarSrc(me.avatar_url)!} caption={`@${me.handle}`} open={viewPic} onClose={() => setViewPic(false)}>
            <button className="btn paint" style={{ minHeight: 40 }} onClick={() => { setViewPic(false); avatarInput.current?.click() }}>Change</button>
          </PhotoViewer>
        )}
        <input ref={avatarInput} type="file" accept="image/*" hidden
          onChange={(e) => { const f = e.target.files?.[0]; if (f) setAvatar.mutate({ file: f, oldPath: me.avatar_url }); e.target.value = '' }} />
        <div className="grow">
          <Title size="lg" spray={false}>{me.handle}</Title>
          <div className="small muted">{me.home ? `${me.home.name}, ${me.home.state}` : 'No home city'}
            {' '}<button className="link-btn small" onClick={() => setEditCity(!editCity)}>{editCity ? 'Cancel' : 'Change'}</button></div>
          <Link to={`/r/${me.handle}`} className="small">View my profile</Link>
        </div>
      </section>
      {setAvatar.error && <p className="error" role="alert">{errText(setAvatar.error)}</p>}
      {me.avatar_url && <button className="link-btn small" style={{ alignSelf: 'flex-start' }} disabled={setAvatar.isPending}
        onClick={() => setAvatar.mutate({ file: null, oldPath: me.avatar_url })}>Remove profile picture</button>}
      {editCity && <PlacePicker label="Home city" onPick={(p) => { update.mutate({ home_place_id: p.place_id, home_area: p.label }); setEditCity(false) }} />}

      {(notices.data ?? []).length > 0 && (
        <section className="stack" aria-label="Alerts">
          {(notices.data ?? []).map((n) => <NoticeRow key={n.notification_id} n={n} onDone={() => markRead.mutate(n.notification_id)} />)}
        </section>
      )}

      <section className="card stack" aria-label="Beta feedback" style={{ borderColor: 'var(--paint)', borderWidth: 2 }}>
        <div className="row" style={{ alignItems: 'baseline' }}>
          <b className="grow">Beta feedback</b>
          <Link to="/me/feedback" className="small">What you’ve sent</Link>
        </div>
        <span className="small muted">Something broke, confused you, or felt off? Tell us here.</span>
        <FeedbackForm compact />
      </section>

      <StaffLinks />

      <Link to="/me/notifications" className="card row" style={{ textDecoration: 'none' }} aria-label="Notifications">
        <div className="grow"><b>Notifications</b>
          <div className="small muted">Get notified about messages · what your lock screen shows</div></div>
        <span aria-hidden>›</span>
      </Link>
      <Link to="/me/privacy" className="card row" style={{ textDecoration: 'none' }} aria-label="Privacy">
        <div className="grow"><b>Privacy</b>
          <div className="small muted">Who can find you, see your details, message you · blocked riders</div></div>
        <span aria-hidden>›</span>
      </Link>
      <Link to="/hosting" className="card row" style={{ textDecoration: 'none' }} aria-label="Events you host">
        <div className="grow"><b>Hosting</b>
          <div className="small muted">{upcomingHosted ? `${upcomingHosted} coming up — edit, invite, post updates` : 'Events you host live here'}</div></div>
        <span aria-hidden>›</span>
      </Link>
      <Link to="/me/spots" className="card row" style={{ textDecoration: 'none' }} aria-label="My spots">
        <div className="grow"><b>My spots</b>
          <div className="small muted">{spotCount ? `${spotCount} saved` : 'Save your lots and keep the owner’s OK on file'}
            {endingSoon ? <> · <span style={{ color: 'var(--paint-text)', fontWeight: 700 }}>{endingSoon} permission{endingSoon === 1 ? '' : 's'} ending soon</span></> : null}</div></div>
        <span aria-hidden>›</span>
      </Link>

      <RidingStyles riderId={me.rider_id} />

      <section className="stack" aria-label="Garage">
        <div className="row" style={{ justifyContent: 'space-between' }}><h2 className="label">Garage</h2><span className="tiny muted">Optional</span></div>
        {(bikes.data ?? []).map((b) => (
          <div key={b.bike_id} className="card stack" style={{ transform: 'rotate(-0.5deg)' }}>
            {b.photo_url && photos.data?.get(b.photo_url) && <img className="bike-photo" src={photos.data.get(b.photo_url) ?? undefined} alt={`${b.make} ${b.model}`} />}
            <div className="row">
              <b className="grow">{b.model_year ? `’${String(b.model_year).slice(2)} ` : ''}{b.make} {b.model}</b>
              {b.nickname && <span className="small muted">{b.nickname}</span>}
            </div>
            <div className="row">
              <button className="btn grow" style={{ minHeight: 40 }} disabled={setBikePhoto.isPending}
                onClick={() => { setPhotoFor({ bikeId: b.bike_id, oldPath: b.photo_url }); bikeInput.current?.click() }}>
                {setBikePhoto.isPending && photoFor?.bikeId === b.bike_id ? 'Uploading…' : b.photo_url ? 'Change photo' : 'Add photo'}</button>
              {b.photo_url && <button className="btn" style={{ minHeight: 40 }} disabled={setBikePhoto.isPending}
                onClick={() => setBikePhoto.mutate({ bikeId: b.bike_id, file: null, oldPath: b.photo_url })}>Remove</button>}
            </div>
          </div>
        ))}
        <div className="card stack">
          <div className="row">
            <input className="input" placeholder="Make" value={bike.make} onChange={(e) => setBike({ ...bike, make: e.target.value })} />
            <input className="input" placeholder="Model" value={bike.model} onChange={(e) => setBike({ ...bike, model: e.target.value })} />
            <input className="input" placeholder="Year" inputMode="numeric" style={{ width: 90 }} value={bike.year} onChange={(e) => setBike({ ...bike, year: e.target.value.replace(/\D/g, '').slice(0, 4) })} />
          </div>
          {addBike.error && <p className="error">{errText(addBike.error)}</p>}
          <button className="btn" disabled={!bike.make || !bike.model || addBike.isPending}
            onClick={() => addBike.mutate({ riderId: me.rider_id, make: bike.make, model: bike.model, year: bike.year ? Number(bike.year) : undefined },
              { onSuccess: () => setBike({ make: '', model: '', year: '' }) })}>Add to garage</button>
          <span className="tiny muted">One photo per bike. Photos are shrunk on your phone and the location data inside them is removed before upload.
            Who sees your garage: Me → Privacy.</span>
        </div>
      </section>

      <input ref={bikeInput} type="file" accept="image/*" hidden
        onChange={(e) => { const f = e.target.files?.[0]; if (f && photoFor) setBikePhoto.mutate({ ...photoFor, file: f }); e.target.value = '' }} />
      {setBikePhoto.error && <p className="error" role="alert">{errText(setBikePhoto.error)}</p>}

      <Link to="/me/boltstack" className="card row" style={{ textDecoration: 'none' }} aria-label="Proper BoltStack">
        <div className="grow"><h2 className="label" style={{ margin: 0 }}>Proper BoltStack</h2>
          <span><b>{propers} {propers === 1 ? 'proper' : 'propers'}</b>{pending > 0 && <span className="muted"> · {pending} waiting on witnesses or a stamp</span>}</span>
          <div className="small muted">Log accomplishments, get witnessed, verify</div></div>
        <span aria-hidden>›</span>
      </Link>

      <section aria-label="Appearance">
        <h2 className="label" style={{ marginBottom: 8 }}>Appearance</h2>
        <div className="seg" role="group" aria-label="Theme">
          {(['light', 'dark', 'system'] as ThemeMode[]).map((m) => (
            <button key={m} aria-pressed={mode === m} onClick={() => setMode(m)}>{m[0].toUpperCase() + m.slice(1)}</button>
          ))}
        </div>
      </section>

      <section className="card row">
        <div className="grow"><b>Count my events in public totals</b>
          <div className="small muted">Headcounts only. Helps make the case for lot days.</div></div>
        <input type="checkbox" role="switch" aria-label="Count my events in public totals" checked={me.share_stats}
          onChange={(e) => update.mutate({ share_stats: e.target.checked })} style={{ width: 26, height: 26, accentColor: 'var(--go)' }} />
      </section>

      <Link to="/stats" className="small">The numbers: how lot days are going, everywhere →</Link>
      <div className="row" style={{ justifyContent: 'space-between' }}>
        <button className="link-btn small" onClick={() => supabase.auth.signOut()}>Sign out</button>
        <Link to="/about" className="tiny muted">About</Link>
      </div>
    </main>
  )
}

/** What kind of riding I'm into — shows on my profile (to whoever can see it). Tap to toggle; saves right away. */
function RidingStyles({ riderId }: { riderId: string }) {
  const all = useRidingStyles()
  const mine = useMyRidingStyles(riderId)
  const toggle = useToggleRidingStyle()
  const on = new Set(mine.data ?? [])
  return (
    <section className="stack" aria-label="Riding styles" style={{ gap: 6 }}>
      <div className="row" style={{ justifyContent: 'space-between' }}><h2 className="label">I ride</h2><span className="tiny muted">Optional · on your profile</span></div>
      <div className="badges">
        {(all.data ?? []).map((s) => (
          <button key={s.riding_style_id} type="button" className="chip" aria-pressed={on.has(s.riding_style_id)} disabled={toggle.isPending}
            style={{ minHeight: 34, border: 0, cursor: 'pointer', ...(on.has(s.riding_style_id) ? { background: 'var(--ink)', color: 'var(--ground)' } : {}) }}
            onClick={() => toggle.mutate({ riderId, styleId: s.riding_style_id, on: !on.has(s.riding_style_id) })}>{s.name}</button>
        ))}
      </div>
      {toggle.error && <p className="error" role="alert">{errText(toggle.error)}</p>}
    </section>
  )
}

/** Staff only: the way into the staff screens. Shows nothing for everyone else. */
function StaffLinks() {
  const s = useMyStaff().data
  if (!s || (s.platform.length === 0 && s.pbs.length === 0)) return null
  return (
    <section className="card stack" aria-label="Staff" style={{ borderStyle: 'dashed' }}>
      <b>Staff</b>
      {s.platform.length > 0 && <Link to="/admin">{s.platform.includes('app_admin') ? 'Admin panel: reports, riders, feedback, data, staff' : 'Moderation: reports, riders, log'} →</Link>}
      {s.pbs.length > 0 && <Link to="/pbs/staff">Proper BoltStack: {s.pbs.includes('pbs_admin') ? 'stamp queue, challenges, moves, staff' : 'stamp queue'} →</Link>}
    </section>
  )
}

/** One alert — a spot shared with me, a permission running out, a report due, a job at an event, a reply to my
 *  feedback, or news about my Proper BoltStack. Tap through, or dismiss. */
function NoticeRow({ n, onDone }: { n: Notice; onDone: () => void }) {
  const p = (n.payload ?? {}) as { spot_id?: string; spot_name?: string; days?: number; expires_on?: string; event_id?: string; title?: string
    role?: string; status?: string; note?: string; excerpt?: string; award_id?: string; accomplishment?: string; serial?: string
    witness_count?: number; witnesses_required?: number; stage?: string; outcome?: string; ruling?: string; side?: string; direction?: string
    handle?: string; name?: string; slug?: string }
  const what = <b>{p.accomplishment}</b>
  let text: ReactNode
  let to = '/me/boltstack'
  switch (n.kind) {
    case 'event_report_due': text = <>How did <b>{p.title}</b> go? File the after-event report.</>; to = `/e/${p.event_id}/manage`; break
    case 'spot_shared': text = <>A spot was shared with you: <b>{p.spot_name}</b></>; to = `/spots/${p.spot_id}`; break
    case 'spot_permission_expiring': text = <>Lot permission for <b>{p.spot_name}</b> ends in {p.days} days ({p.expires_on}). Renew it or record a new one.</>
      to = p.spot_id ? `/spots/${p.spot_id}` : '/me/spots'; break
    case 'event_role': text = <>You’re <b>{jobLabel(p.role ?? '')}</b> at <b>{p.title}</b>.</>; to = `/e/${p.event_id}`; break
    case 'feedback_update': text = <>Your feedback (“{p.excerpt}”) is now <b>{FEEDBACK_STATUS[p.status ?? ''] ?? p.status}</b>{p.note ? <>: {p.note}</> : '.'}</>
      to = '/me/feedback'; break
    case 'org_join_request': text = <><b>@{p.handle}</b> asked to join <b>{p.name}</b>. Approve or decline on the crew page.</>; to = `/c/${p.slug}`; break
    case 'org_join_approved': text = <>You’re in — <b>{p.name}</b> approved your request.</>; to = `/c/${p.slug}`; break
    case 'org_invite': text = <><b>{p.name}</b> invited you to join.</>; to = `/c/${p.slug}`; break
    case 'privacy_update': text = <>Riders can now find you by searching your handle on the People tab. Rather not? Turn off <b>Let riders find me</b> in Privacy.</>
      to = '/me/privacy'; break
    case 'moderator_note': text = <>A note from the LotDaze moderators: <b>{p.note}</b></>; to = '/me'; break
    case 'pbs_witnessed': text = p.stage === 'witnessed'
        ? <>{what} is witnessed ✓ — find a stamper to make it a proper.</>
        : <>Someone vouched for {what} ({p.witness_count} of {p.witnesses_required}).</>
      to = `/pbs/a/${p.award_id}`; break
    case 'pbs_stamped': text = <>{what} is a proper — washer <b>{p.serial}</b>.</>; to = p.serial ? `/pbs/w/${p.serial}` : '/me/boltstack'; break
    case 'pbs_challenged': text = <>Someone challenged {what}. A Proper BoltStack admin will rule on it.</>; to = `/pbs/a/${p.award_id}`; break
    case 'pbs_challenge_ruled': text = <>The challenge {p.side === 'raised' ? 'you raised' : 'on'} {what} was <b>{p.outcome === 'upheld' ? 'upheld — it’s voided' : 'dismissed'}</b>{p.ruling ? <>: {p.ruling}</> : '.'}</>
      to = `/pbs/a/${p.award_id}`; break
    case 'pbs_migration_requested': text = <>Someone asked to move your BoltStack to their account. Answer it on your BoltStack page.</>; break
    case 'pbs_migration_completed': text = p.direction === 'moved_here' ? <>Your BoltStack moved to this account ✓</> : <>Your BoltStack moved to your other account.</>; break
    case 'pbs_migration_rejected': text = <>Your request to move a BoltStack was turned down.</>; break
    default: text = <>{n.kind}</>
  }
  return (
    <div className="card row" style={{ borderColor: 'var(--paint)' }}>
      <Link to={to} className="grow small" style={{ textDecoration: 'none' }} onClick={onDone}>{text}</Link>
      <button className="link-btn small" onClick={onDone} aria-label="Dismiss">Got it</button>
    </div>
  )
}
