import { useState } from 'react'
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { BackIcon, ChatIcon, LockIcon, NavIcon, PinIcon } from '../components/Icons'
import { Avatar } from '../components/Avatar'
import { Invites } from '../components/Invites'
import { RouteCard } from '../components/Route'
import { RsvpControl } from '../components/Rsvp'
import { EmptyState, Title, TypeSticker } from '../components/Street'
import { ReportButton } from '../components/Report'
import { TwoTap } from '../components/Pbs'
import { jobLabel, useDeleteEvent, useMyStaff, useAttendees, useCheckIn, useEvent, useEventDetails, useEventTypes, useEventUpdates, useMe, useMyCheckIn, useViewAs, type Audience } from '../lib/api'
import { showDetail } from '../lib/eventKinds'
import { errText, fmtDayTime, fmtTime, fromNow } from '../lib/format'
import { detectPlatform, navigateUrl, wazeUrl } from '../lib/location'
import { permissionBadge } from '../lib/permission'

export function EventPage() {
  const { id = '' } = useParams()
  const { data, isLoading, error } = useEvent(id)
  const people = useAttendees(id)
  const updates = useEventUpdates(id)
  const details = useEventDetails(id)
  const types = useEventTypes()
  const [params, setParams] = useSearchParams()

  // Host preview ("view as"): ?as=stranger|friend|crew|invited|going & at=now|reveal|start
  const isHost = !!data?.card.i_can_manage
  const as = isHost ? (params.get('as') as Audience | null) : null
  const atKey = params.get('at') ?? 'now'
  const atIso = atKey === 'reveal' ? data?.card.location_reveal_at ?? undefined
    : atKey === 'start' ? data?.card.starts_at ?? undefined : undefined
  const view = useViewAs(id, as, atIso)
  const setView = (k: 'as' | 'at', v: string | null) => {
    const next = new URLSearchParams(params)
    if (v) next.set(k, v); else { next.delete('as'); next.delete('at') }
    setParams(next, { replace: true })
  }

  if (isLoading) return <main className="page no-tabs"><p className="muted">Loading…</p></main>
  if (error) return <main className="page no-tabs"><p className="error">{errText(error)}</p></main>
  if (!data) return (
    <main className="page no-tabs">
      <EmptyState scrawl="nope" title="Event not found">
        <p className="muted small">It may be private, or the host may have removed you.</p>
        <Link to="/" className="btn">Back home</Link>
      </EmptyState>
    </main>
  )

  const { decorum, requiresRsvp } = data
  const kind = (types.data ?? []).find((t) => t.code === data.card.event_type_code)
  // In preview, show what that made-up rider would get: the database decided (fn_event_view_as).
  const v = as ? view.data : undefined
  const card = !v ? data.card : {
    ...data.card, i_can_manage: false, my_response: v.rsvp,
    location_visible: v.sees_spot,
    ...(v.sees_spot ? {} : { place_name: null, address: null, latitude: null, longitude: null, meet_notes: null, route_url: null })
  }
  const banner = as && (
    <section className="card stack" aria-label="View as" style={{ borderColor: 'var(--paint)', borderWidth: 2 }}>
      <div className="row" style={{ justifyContent: 'space-between' }}>
        <b>Viewing as…</b>
        <button className="link-btn small" onClick={() => setView('as', null)}>Exit preview</button>
      </div>
      <div className="badges">
        {([['stranger', 'Anyone'], ['friend', 'A friend'], ...(data.card.host_org_id ? [['crew', 'Crew member']] : []),
           ['invited', 'Invited'], ['going', 'Going']] as [Audience, string][]).map(([k, l]) => (
          <button key={k} className="chip" style={{ minHeight: 34, border: 0, cursor: 'pointer', ...(as === k ? { background: 'var(--ink)', color: 'var(--ground)' } : {}) }}
            aria-pressed={as === k} onClick={() => setView('as', k)}>{l}</button>
        ))}
      </div>
      <div className="seg" role="group" aria-label="When">
        <button aria-pressed={atKey === 'now'} onClick={() => setView('at', 'now')}>Right now</button>
        <button aria-pressed={atKey === 'reveal'} disabled={!data.card.location_reveal_at} onClick={() => setView('at', 'reveal')}>At spot drop</button>
        <button aria-pressed={atKey === 'start'} onClick={() => setView('at', 'start')}>{kind?.start_label ?? 'Starts'}</button>
      </div>
      {v && <span className="small row" style={{ gap: 8 }}>
        <span className={`badge ${v.sees_spot ? 'ok' : v.sees_event ? 'warn' : 'bad'}`}>{v.sees_spot ? 'Event + spot' : v.sees_event ? 'Event only' : 'Nothing'}</span>
        <span className="grow">{v.reason}</span></span>}
      {view.error && <p className="error" style={{ margin: 0 }}>{errText(view.error)}</p>}
    </section>
  )
  if (v && !v.sees_event) return (
    <main className="page no-tabs">
      {banner}
      <EmptyState scrawl="nope" title="Event not found">
        <p className="muted small">This is all they’d get — the event doesn’t exist for them.</p>
      </EmptyState>
    </main>
  )
  const target = { lat: card.latitude, lng: card.longitude, label: card.place_name, address: card.address }
  const nav = navigateUrl(target, detectPlatform())
  const waze = wazeUrl(target)
  const revealFuture = card.location_reveal_at && new Date(card.location_reveal_at) > new Date()
  const inChat = card.i_can_manage || card.my_response === 'going' || card.my_response === 'maybe'
  const permit = permissionBadge(decorum?.permission_status)
  const canInvite = !as && !card.i_can_manage && card.visibility === 'public' && card.my_response === 'going'
  const who = { invite_only: ['Private', 'Invite only', 'ok'], friends: ['Limited', card.host_org_id ? 'Friends + crew' : 'Friends', ''],
                org: ['Limited', 'Crew only', ''], public: ['Public', 'Anyone on LotDaze', 'warn'] }[card.visibility ?? 'invite_only']

  return (
    <main className="page no-tabs">
      {banner}
      {isHost && !as && (
        <div className="row">
          <Link to={`/e/${id}/manage`} className="btn ink grow">Manage</Link>
          <Link to={`/e/${id}?as=stranger`} className="btn grow">View as…</Link>
        </div>
      )}
      <div className="row" style={{ justifyContent: 'space-between' }}>
        <Link to="/" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />Home</Link>
        <TypeSticker code={card.event_type_code} name={card.event_type} />
      </div>

      <div>
        <Title size="lg" spray={110}>{card.title}</Title>
        <p style={{ margin: '2px 0 0', fontVariantNumeric: 'tabular-nums' }}>
          {kind && kind.start_label !== 'Starts' ? `${kind.start_label} ` : ''}{fmtDayTime(card.starts_at!)}
          {card.ends_at ? (kind && kind.end_label !== 'Ends' ? ` · ${kind.end_label.toLowerCase()} ${fmtTime(card.ends_at)}` : ` – ${fmtTime(card.ends_at)}`) : ''}
        </p>
        <p className="small muted" style={{ margin: 0 }}>Hosted by <b style={{ color: 'var(--ink)' }}>{card.host_org_name ?? card.host_handle}</b> · {card.general_area}</p>
        {who && <p className="small" style={{ margin: '6px 0 0' }}><span className={`badge ${who[2]}`}>{who[0]}</span> <span className="muted">{who[1]}</span></p>}
      </div>
      {card.status === 'canceled' && <p className="error">This event was canceled.</p>}
      {(details.data ?? []).length > 0 && !as && (
        <section className="card stack small" aria-label="Details" style={{ gap: 6 }}>
          {(details.data ?? []).map((d) => (
            <div key={d.key} className="row" style={{ alignItems: 'baseline', gap: 10 }}>
              <span className="muted" style={{ minWidth: 110 }}>{d.label}</span>
              {d.kind === 'url'
                ? <a href={d.value} target="_blank" rel="noreferrer noopener" className="grow" style={{ fontWeight: 700, wordBreak: 'break-all' }}>{d.value.replace(/^https?:\/\//, '')}</a>
                : <b className="grow">{showDetail(d.kind, d.value)}</b>}
            </div>
          ))}
        </section>
      )}
      {card.description && <p style={{ margin: 0, whiteSpace: 'pre-wrap' }}>{card.description}</p>}

      {card.location_visible ? (
        <section className="stack" aria-label="Spot">
          <div className="card row">
            <span className="icon-btn" style={{ background: 'var(--paint)', color: 'var(--paint-ink)', border: 0 }}><PinIcon size={20} /></span>
            <div className="grow">
              <b>{card.place_name}</b>
              {card.address && <div className="small muted">{card.address}</div>}
              {card.meet_notes && <div className="small muted">{card.meet_notes}</div>}
            </div>
          </div>
          {(nav || waze) && (
            <div className="row">
              {nav && <a href={nav} className="btn paint" style={{ flex: 2 }}><NavIcon size={18} />Navigate</a>}
              {waze && <a href={waze} className="btn" style={{ flex: 1 }} target="_blank" rel="noopener">Waze</a>}
            </div>
          )}
        </section>
      ) : (
        <section className="card locked row" aria-label="Spot">
          <span className="icon-btn" style={{ background: 'var(--raised)', border: 0 }}><LockIcon size={20} /></span>
          <div className="grow">
            <b>{revealFuture ? `Spot drops ${fmtDayTime(card.location_reveal_at!)}` : requiresRsvp ? 'RSVP to see the spot' : 'Spot not posted yet'}</b>
            <div className="small muted">Shared with riders who are going{requiresRsvp ? ' or maybe' : ''}. Keep it off socials.</div>
          </div>
        </section>
      )}

      <RouteCard eventId={id} title={card.title ?? 'Route'} routeUrl={card.location_visible ? card.route_url : null} hidden={!card.location_visible} />

      <section className="card" style={{ padding: '4px 14px' }} aria-label="How this one runs">
        {permit && (
          <div className="row" style={{ padding: '10px 0', borderBottom: '1px solid var(--line)' }}>
            <span className={`badge ${permit.cls}`}>{permit.icon}</span>
            <div className="grow small">
              <b>{permit.title}</b>
              <div className="muted">{permit.note}</div>
            </div>
          </div>
        )}
        {decorum?.officials_coordinated && (
          <div className="row" style={{ padding: '10px 0', borderBottom: '1px solid var(--line)' }}>
            <span className="badge ok">✓</span>
            <div className="grow small"><b>Officials coordinated</b><div className="muted">The host has been in touch with local officials.</div></div>
          </div>
        )}
        <div className="row" style={{ padding: '10px 0', alignItems: 'flex-start' }}>
          <span className="badge warn">!</span>
          <div className="grow small">
            <b>House rules</b>
            <div className="muted" style={{ whiteSpace: 'pre-wrap' }}>{card.house_rules?.trim() || 'Respect the spot, the people, and the neighbors.'}</div>
            {decorum?.i_acknowledged_rules && !as && <div style={{ color: 'var(--go)', fontWeight: 800, marginTop: 4 }}>✓ You acknowledged these</div>}
          </div>
        </div>
      </section>

      {canInvite && <Invites eventId={id} isHost={false} visibility={card.visibility} />}

      {(updates.data ?? []).length > 0 && (
        <section className="card stack" aria-label="Updates from the host">
          <b>From the host</b>
          {(updates.data ?? []).slice(0, 3).map((u) => (
            <div key={u.event_update_id} className="small">
              <span className={`badge ${u.update_kind === 'canceled' ? 'bad' : u.update_kind === 'info' ? '' : 'warn'}`}>{u.update_kind.replace('_', ' ')}</span>
              <span className="muted"> {fromNow(u.created_at)}</span>
              <div style={{ whiteSpace: 'pre-wrap', marginTop: 2 }}>{u.body}</div>
            </div>
          ))}
        </section>
      )}

      <RsvpControl eventId={id} current={card.my_response} houseRules={card.house_rules}
        acknowledged={decorum?.i_acknowledged_rules} disabled={card.status === 'canceled' || !!as} />
      {!as && card.status !== 'canceled' && <CheckIn eventId={id} startsAt={card.starts_at!} endsAt={card.ends_at} />}

      {Array.isArray(decorum?.roles) && decorum.roles.length > 0 && (
        <section className="card stack small" aria-label="Who's doing what">
          <b>Who’s doing what</b>
          {(decorum.roles as { role: string; handle: string }[]).map((r) => (
            <div key={`${r.role}-${r.handle}`} className="row" style={{ gap: 8 }}>
              <span className="badge">{jobLabel(r.role)}</span><Link to={`/r/${r.handle}`} style={{ fontWeight: 800 }}>@{r.handle}</Link>
            </div>
          ))}
        </section>
      )}

      <section aria-label="Who's going">
        <div className="row" style={{ justifyContent: 'space-between' }}>
          <h2 className="label">Who’s going</h2>
          <span className="small muted"><b style={{ color: 'var(--go)' }}>{card.going_count ?? 0} going</b> · {card.maybe_count ?? 0} maybe</span>
        </div>
        {(people.data ?? []).filter((p) => p.response !== 'not_going').map((p) => (
          <div key={p.rider_id} className="row" style={{ padding: '7px 2px', borderBottom: '1px solid var(--line)' }}>
            <Avatar handle={p.handle} path={p.avatar_url} />
            <div className="grow"><Link to={`/r/${p.handle}`} style={{ fontWeight: 800 }}>{p.handle}</Link>{p.bike && <div className="small muted">{p.bike}</div>}</div>
            <span className={`badge ${p.response === 'going' ? 'ok' : 'warn'}`}>{p.response === 'waitlist' ? 'Waitlist' : p.response === 'going' ? 'Going' : 'Maybe'}</span>
          </div>
        ))}
      </section>

      {inChat && !as && <Link to={`/e/${id}/chat`} className="btn ink block"><ChatIcon size={18} />Event chat</Link>}
      {!isHost && !as && <ReportButton kind="event" id={id} what="this event" />}
      {!isHost && !as && card.status === 'canceled' && <AdminDeleteEvent eventId={id} />}
    </main>
  )
}

/** "I'm here" — opens 2 hours before the start, closes 12 hours after the end. Counts toward the event's
 *  turnout (hosts see going / checked in / walk-ins / no-shows) and the public proving-ground totals. */
function CheckIn({ eventId, startsAt, endsAt }: { eventId: string; startsAt: string; endsAt?: string | null }) {
  const { data: me } = useMe()
  const mine = useMyCheckIn(eventId, me?.rider_id)
  const check = useCheckIn()
  const now = Date.now()
  const opens = new Date(startsAt).getTime() - 2 * 3600_000
  const closes = new Date(endsAt ?? startsAt).getTime() + 12 * 3600_000
  if (mine.data) return <p className="small" style={{ margin: 0, color: 'var(--go)', fontWeight: 800 }}>✓ You checked in {fmtTime(mine.data.checked_in_at)}</p>
  if (now < opens || now > closes) return null
  return (
    <div className="stack" style={{ gap: 4 }}>
      <button className="btn ink block" disabled={check.isPending} onClick={() => check.mutate(eventId)}>I’m here — check in</button>
      <span className="tiny muted">It goes into the host’s turnout count — part of the record that shows lot days are done right.</span>
      {check.error && <p className="error" role="alert">{errText(check.error)}</p>}
    </div>
  )
}

/** App admins: delete someone else's canceled event (spam, a mess left behind). Needs a reason; logged. */
function AdminDeleteEvent({ eventId }: { eventId: string }) {
  const staff = useMyStaff().data
  const del = useDeleteEvent()
  const nav = useNavigate()
  const [why, setWhy] = useState('')
  if (!staff?.platform.includes('app_admin')) return null
  return (
    <section className="card stack" aria-label="Admin" style={{ borderStyle: 'dashed', borderColor: 'var(--stop)' }}>
      <b>Admin: delete this canceled event</b>
      <input className="input" value={why} onChange={(e) => setWhy(e.target.value)} maxLength={500} placeholder="Why (required — e.g. report, spam)" aria-label="Reason" />
      {del.error && <p className="error" role="alert" style={{ margin: 0 }}>{errText(del.error)}</p>}
      <TwoTap className="btn stop" label="Delete for everyone" armed="Tap again to delete it" disabled={!why.trim() || del.isPending}
        onConfirm={() => del.mutate({ eventId, reason: why.trim() }, { onSuccess: () => nav('/', { replace: true }) })} />
    </section>
  )
}
