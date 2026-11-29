import { Link, useParams, useSearchParams } from 'react-router-dom'
import { BackIcon, ChatIcon, LockIcon, NavIcon, PinIcon } from '../components/Icons'
import { Invites } from '../components/Invites'
import { RsvpControl } from '../components/Rsvp'
import { EmptyState, Title, TypeSticker } from '../components/Street'
import { useAttendees, useEvent } from '../lib/api'
import { errText, fmtDayTime, fmtTime, initials } from '../lib/format'
import { detectPlatform, navigateUrl, wazeUrl } from '../lib/location'

export function EventPage() {
  const { id = '' } = useParams()
  const { data, isLoading, error } = useEvent(id)
  const people = useAttendees(id)
  const [params] = useSearchParams()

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

  const { card, decorum, requiresRsvp } = data
  const target = { lat: card.latitude, lng: card.longitude, label: card.place_name, address: card.address }
  const nav = navigateUrl(target, detectPlatform())
  const waze = wazeUrl(target)
  const revealFuture = card.location_reveal_at && new Date(card.location_reveal_at) > new Date()
  const inChat = card.i_can_manage || card.my_response === 'going' || card.my_response === 'maybe'
  const permission = decorum?.permission_status
  const canInvite = card.i_can_manage || (card.visibility === 'public' && card.my_response === 'going')
  const who = { invite_only: ['Private', 'Invite only', 'ok'], friends: ['Limited', card.host_org_id ? 'Friends + crew' : 'Friends', ''],
                org: ['Limited', 'Crew only', ''], public: ['Public', 'Anyone on LotDaze', 'warn'] }[card.visibility ?? 'invite_only']

  return (
    <main className="page no-tabs">
      <div className="row" style={{ justifyContent: 'space-between' }}>
        <Link to="/" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />Home</Link>
        <TypeSticker code={card.event_type_code} name={card.event_type} />
      </div>

      <div>
        <Title size="lg" spray={110}>{card.title}</Title>
        <p style={{ margin: '2px 0 0', fontVariantNumeric: 'tabular-nums' }}>
          {fmtDayTime(card.starts_at!)}{card.ends_at ? ` – ${fmtTime(card.ends_at)}` : ''}
        </p>
        <p className="small muted" style={{ margin: 0 }}>Hosted by <b style={{ color: 'var(--ink)' }}>{card.host_org_name ?? card.host_handle}</b> · {card.general_area}</p>
        {who && <p className="small" style={{ margin: '6px 0 0' }}><span className={`badge ${who[2]}`}>{who[0]}</span> <span className="muted">{who[1]}</span></p>}
      </div>
      {card.status === 'canceled' && <p className="error">This event was canceled.</p>}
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
          {card.route_url && <a href={card.route_url} className="small" target="_blank" rel="noopener">Ride route</a>}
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

      <section className="card" style={{ padding: '4px 14px' }} aria-label="How this one runs">
        {!['not_applicable', null, undefined].includes(permission) && (
          <div className="row" style={{ padding: '10px 0', borderBottom: '1px solid var(--line)' }}>
            <span className={`badge ${permission === 'confirmed' ? 'ok' : 'warn'}`}>{permission === 'confirmed' ? '✓' : '!'}</span>
            <div className="grow small">
              <b>{permission === 'confirmed' ? 'Lot permission on file' : permission === 'expired' ? 'Lot permission has expired' : 'No lot permission on file'}</b>
              <div className="muted">{permission === 'confirmed' ? 'The host has the owner’s OK for this date.' : 'Hosts: getting the owner’s OK keeps lots open for everyone.'}</div>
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
            {decorum?.i_acknowledged_rules && <div style={{ color: 'var(--go)', fontWeight: 800, marginTop: 4 }}>✓ You acknowledged these</div>}
          </div>
        </div>
      </section>

      {canInvite && <Invites eventId={id} isHost={!!card.i_can_manage} visibility={card.visibility}
        startOpen={!!card.i_can_manage && params.get('invite') === '1'} />}

      <RsvpControl eventId={id} current={card.my_response} houseRules={card.house_rules}
        acknowledged={decorum?.i_acknowledged_rules} disabled={card.status === 'canceled'} />

      <section aria-label="Who's going">
        <div className="row" style={{ justifyContent: 'space-between' }}>
          <h2 className="label">Who’s going</h2>
          <span className="small muted"><b style={{ color: 'var(--go)' }}>{card.going_count ?? 0} going</b> · {card.maybe_count ?? 0} maybe</span>
        </div>
        {(people.data ?? []).filter((p) => p.response !== 'not_going').map((p) => (
          <div key={p.rider_id} className="row" style={{ padding: '7px 2px', borderBottom: '1px solid var(--line)' }}>
            <span className="avatar sm">{initials(p.handle)}</span>
            <div className="grow"><b>{p.handle}</b>{p.bike && <div className="small muted">{p.bike}</div>}</div>
            <span className={`badge ${p.response === 'going' ? 'ok' : 'warn'}`}>{p.response === 'waitlist' ? 'Waitlist' : p.response === 'going' ? 'Going' : 'Maybe'}</span>
          </div>
        ))}
      </section>

      {inChat && <Link to={`/e/${id}/chat`} className="btn ink block"><ChatIcon size={18} />Event chat</Link>}
    </main>
  )
}
