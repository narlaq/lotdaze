import { useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import { PlacePicker } from '../components/PlacePicker'
import { Title } from '../components/Street'
import { useAddBike, useGaragePhotos, useHostedEvents, useMe, useMyAwards, useMyBikes, useSetAvatar, useSetBikePhoto, useUpdateMe } from '../lib/api'
import { Avatar } from '../components/Avatar'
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
  const { mode, setMode } = useTheme()
  const [editCity, setEditCity] = useState(false)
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

  return (
    <main className="page">
      <section className="row" style={{ gap: 14 }}>
        <button type="button" onClick={() => avatarInput.current?.click()} aria-label="Change profile picture"
          style={{ border: 0, background: 'none', padding: 0, cursor: 'pointer', position: 'relative' }} disabled={setAvatar.isPending}>
          <Avatar handle={me.handle} path={me.avatar_url} size="lg" />
          <span className="sticker host" style={{ position: 'absolute', bottom: -4, right: -6 }}>{setAvatar.isPending ? '…' : me.avatar_url ? 'Edit' : '+ Pic'}</span>
        </button>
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
          <div className="small muted">Link your stack, check your code, verify</div></div>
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

      <div className="row" style={{ justifyContent: 'space-between' }}>
        <button className="link-btn small" onClick={() => supabase.auth.signOut()}>Sign out</button>
        <Link to="/about" className="tiny muted">About</Link>
      </div>
    </main>
  )
}
