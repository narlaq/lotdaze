// A rider's profile — kept small on purpose: handle, riding styles, garage, the crews they chose to
// show, and their record as a host (events completed, incident-free — fn_track_record, 009).
// What's visible is decided by the database (vw_rider_profile + the rider's privacy circle);
// this page shows whatever comes back and says plainly when something is private.
// A rider you have no connection with yet (found in search, or by exact @handle) isn't in vw_rider_profile;
// then the page shows only what fn_find_rider already gives anyone signed in — handle, name, picture — and Add friend.
import { useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { Avatar } from '../components/Avatar'
import { BackIcon } from '../components/Icons'
import { ReportButton } from '../components/Report'
import { EmptyState, Title } from '../components/Street'
import { TrackRecord } from '../components/TrackRecord'
import { useFindRider, useGaragePhotos, usePeopleAction, useRiderProfile, useStartDm } from '../lib/api'
import { errText } from '../lib/format'

export function RiderProfile() {
  const { handle = '' } = useParams()
  const nav = useNavigate()
  const p = useRiderProfile(handle)
  const found = useFindRider(handle, !p.isLoading && !p.data)
  const act = usePeopleAction()
  const dm = useStartDm()
  const [confirmBlock, setConfirmBlock] = useState(false)
  const r = p.data
  const photos = useGaragePhotos((r?.garage ?? []).flatMap((b) => (b.photo_url ? [b.photo_url] : [])))

  const back = <button className="row link-btn" style={{ textDecoration: 'none', fontWeight: 700, paddingLeft: 0 }} onClick={() => nav(-1)}><BackIcon size={18} />Back</button>
  if (p.isLoading || (!r && found.isFetching && !found.data)) return <main className="page no-tabs">{back}<p className="muted">Loading…</p></main>
  if (!r && found.data) {
    const f = found.data
    return (
      <main className="page no-tabs">{back}
        <section className="row" style={{ gap: 14 }}>
          <Avatar handle={f.handle} path={f.avatar_url} size="lg" />
          <div className="grow"><Title size="lg" spray={false}>{f.handle}</Title>
            {f.display_name && <div className="muted">{f.display_name}</div>}</div>
        </section>
        {f.relation === 'none' && <button className="btn paint block" disabled={act.isPending}
          onClick={() => act.mutate({ action: 'request', riderId: f.rider_id }, { onSuccess: () => { found.refetch(); p.refetch() } })}>Add friend</button>}
        {f.relation === 'incoming' && <button className="btn paint block" disabled={act.isPending}
          onClick={() => act.mutate({ action: 'accept', riderId: f.rider_id }, { onSuccess: () => { found.refetch(); p.refetch() } })}>Accept request</button>}
        {f.relation === 'outgoing' && <span className="badge warn" style={{ alignSelf: 'flex-start' }}>Request sent</span>}
        {act.error && <p className="error" role="alert">{errText(act.error)}</p>}
        <p className="small muted" style={{ margin: 0 }}>The rest of their profile is private until you’re connected — friends, a crew together,
          or an event you both went to.</p>
      </main>
    )
  }
  if (!r) return (
    <main className="page no-tabs">{back}
      <EmptyState scrawl="nobody" title="Rider not found">
        <p className="muted small">They may not exist, or there’s no way for you to see them yet.</p>
        <Link to="/people" className="btn">People</Link>
      </EmptyState>
    </main>
  )

  const isMe = r.relation === 'me'
  const detailsHidden = r.garage === null && r.crews === null && !isMe
  const go = (action: 'request' | 'accept' | 'remove' | 'block') => act.mutate({ action, riderId: r.rider_id! }, { onSuccess: () => p.refetch() })

  return (
    <main className="page no-tabs">
      {back}
      <section className="row" style={{ gap: 14 }}>
        <Avatar handle={r.handle} path={r.avatar_url} size="lg" />
        <div className="grow"><Title size="lg" spray={false}>{r.handle}</Title>
          {r.relation === 'friend' && <span className="badge ok">Friends</span>}
          {r.relation !== 'friend' && r.rode_with && <span className="badge">Rode together</span>}
        </div>
      </section>

      {!isMe && (
        <div className="row">
          {r.relation === 'none' && <button className="btn paint grow" disabled={act.isPending} onClick={() => go('request')}>Add friend</button>}
          {r.relation === 'incoming' && <button className="btn paint grow" disabled={act.isPending} onClick={() => go('accept')}>Accept request</button>}
          {r.relation === 'outgoing' && <span className="badge warn" style={{ alignSelf: 'center' }}>Request sent</span>}
          <button className="btn grow" disabled={dm.isPending}
            onClick={() => dm.mutate(r.rider_id!, { onSuccess: (c) => nav(`/messages/${c.conversation_id}`) })}>Message</button>
        </div>
      )}
      {isMe && <Link to="/me" className="btn">Edit on Me</Link>}
      {(act.error || dm.error) && <p className="error" role="alert">{errText(act.error ?? dm.error)}</p>}

      {detailsHidden ? (
        <p className="small muted">@{r.handle} keeps their garage and crews private.</p>
      ) : (
        <>
          {(r.riding_styles ?? []).length > 0 && (
            <div className="badges" aria-label="Riding styles">{(r.riding_styles ?? []).map((s) => <span key={s} className="badge">{s}</span>)}</div>
          )}
          <section className="stack" aria-label="Garage">
            <h2 className="label">Garage</h2>
            {(r.garage ?? []).length === 0 && <p className="small muted" style={{ margin: 0 }}>Nothing in the garage yet.</p>}
            {(r.garage ?? []).map((b) => (
              <div key={b.bike_id} className="card stack" style={{ transform: 'rotate(-0.5deg)' }}>
                {b.photo_url && photos.data?.get(b.photo_url) && <img className="bike-photo" src={photos.data.get(b.photo_url) ?? undefined} alt={`${b.make} ${b.model}`} />}
                <div className="row">
                  <b className="grow">{b.year ? `’${String(b.year).slice(2)} ` : ''}{b.make} {b.model}</b>
                  {b.nickname && <span className="small muted">{b.nickname}</span>}
                </div>
              </div>
            ))}
          </section>

          {(r.crews ?? []).length > 0 && (
            <section className="stack" aria-label="Crews">
              <h2 className="label">Rides with</h2>
              <div className="badges">
                {(r.crews ?? []).map((c) => <Link key={c.org_id} to={`/c/${c.slug}`} className="badge" style={{ textDecoration: 'none' }}>{c.name}{c.role !== 'member' ? ` · ${c.role}` : ''}</Link>)}
              </div>
            </section>
          )}
        </>
      )}
      <TrackRecord riderId={r.rider_id!} who={isMe ? 'You' : `@${r.handle}`} />

      {!isMe && (
        <div style={{ marginTop: 8 }}>
          {r.relation === 'friend' && <button className="link-btn small" disabled={act.isPending} onClick={() => go('remove')}>Unfriend</button>}
          {!confirmBlock
            ? <button className="link-btn small" onClick={() => setConfirmBlock(true)}>Block…</button>
            : <span className="small">Hide each other everywhere?{' '}
                <button className="link-btn small" style={{ color: 'var(--stop)' }} disabled={act.isPending}
                  onClick={() => act.mutate({ action: 'block', riderId: r.rider_id! }, { onSuccess: () => nav('/people', { replace: true }) })}>Yes, block</button>
                <button className="link-btn small" onClick={() => setConfirmBlock(false)}>No</button></span>}
          {' '}<ReportButton kind="rider" id={r.rider_id!} what={`@${r.handle}`} />
        </div>
      )}
    </main>
  )
}
