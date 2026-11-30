import { Link } from 'react-router-dom'
import { ChevronIcon, PinIcon, PlusIcon } from '../components/Icons'
import { RsvpControl } from '../components/Rsvp'
import { EmptyState, Title, TypeSticker } from '../components/Street'
import { ThemeToggle } from '../components/ThemeToggle'
import { useDecorum, useEventsNear, useHostedEvents, useMe, type NearEvent } from '../lib/api'
import { dayKey, errText, fmtDay, fmtDayTime, fmtTime, fromNow, initials } from '../lib/format'
import { useNear } from '../lib/near'
import { hasPermission, permissionBadge } from '../lib/permission'

const RANGES = [10, 25, 50, 100]

export function Home() {
  const { data: me } = useMe()
  const { origin, miles, setMiles } = useNear()
  const near = useEventsNear(origin, miles)
  const events = near.data ?? []
  const decorum = useDecorum(events.map((e) => e.event_id))
  const hosted = useHostedEvents()
  const nextHosted = (hosted.data ?? []).filter((e) => e.status === 'scheduled' && new Date(e.starts_at!) > new Date())

  const where = origin.kind === 'device' ? 'Near you' : origin.kind === 'place' ? origin.label : me?.home ? `${me.home.name}, ${me.home.state}` : 'Home'
  const groups: { day: string; items: NearEvent[] }[] = []
  for (const e of events) {
    const k = dayKey(e.card.starts_at!)
    const g = groups.find((x) => x.day === k)
    if (g) g.items.push(e); else groups.push({ day: k, items: [e] })
  }

  return (
    <main className="page">
      <header className="row">
        <div className="grow"><Title size="lg" spray={130}>Coming up</Title></div>
        <Link to="/host" className="icon-btn" aria-label="Host an event"><PlusIcon size={20} /></Link>
        <ThemeToggle />
        <Link to="/me" className="avatar" aria-label="Your profile">{initials(me?.handle)}</Link>
      </header>

      <div className="row" style={{ gap: 8 }}>
        <Link to="/near" className="btn" style={{ minHeight: 40, borderRadius: 999, border: '1px solid var(--line)', fontSize: 13, padding: '0 12px', whiteSpace: 'nowrap' }}>
          <PinIcon size={14} />{where}<ChevronIcon size={12} />
        </Link>
        <div className="seg pill grow" role="group" aria-label="Distance">
          {RANGES.map((m) => (
            <button key={m} aria-pressed={miles === m} onClick={() => setMiles(m)} style={{ minHeight: 40, fontSize: 12.5 }}>{m} mi</button>
          ))}
        </div>
      </div>

      {nextHosted.length > 0 && (
        <Link to={nextHosted.length === 1 ? `/e/${nextHosted[0].event_id}/manage` : '/hosting'} className="card row" style={{ textDecoration: 'none', borderColor: 'var(--paint)' }}>
          <span className="sticker host">Host</span>
          <span className="grow small"><b>{nextHosted.length === 1 ? nextHosted[0].title : `You’re hosting ${nextHosted.length}`}</b>
            <span className="muted"> · {fromNow(nextHosted[0].starts_at!)}</span></span>
          <span className="small" style={{ fontWeight: 700 }}>Manage ›</span>
        </Link>
      )}

      {near.error && <p className="error" role="alert">{errText(near.error)}</p>}
      {near.isLoading && <p className="muted">Loading…</p>}

      {!near.isLoading && events.length === 0 && !near.error && (
        <EmptyState scrawl="no lot days yet" title={`Nothing within ${miles} mi`}>
          <p className="muted small" style={{ margin: '0 0 18px', maxWidth: 300 }}>Start one, find a crew that's already riding, or look farther out.</p>
          <div className="stack" style={{ width: '100%' }}>
            <Link to="/host" className="btn paint block">Host a lot day</Link>
            <div className="row">
              <Link to="/people?tab=crews" className="btn grow">Find a crew</Link>
              <Link to="/near" className="btn grow">Search farther</Link>
            </div>
          </div>
        </EmptyState>
      )}

      {groups.map((g) => (
        <section key={g.day} className="stack">
          <h2 className="label">{fmtDay(g.items[0].card.starts_at!)}</h2>
          {g.items.map(({ card, distance_miles, event_id }) => {
            const d = decorum.data?.get(event_id)
            return (
              <article key={event_id} className="card stack" style={{ gap: 6 }}>
                <div className="row" style={{ justifyContent: 'space-between' }}>
                  <span className="ev-time">{fmtTime(card.starts_at!)}</span>
                  <TypeSticker code={card.event_type_code} name={card.event_type} />
                </div>
                <Link to={`/e/${event_id}`} className="ev-title" style={{ margin: 0 }}>{card.title}</Link>
                <p className="ev-meta">
                  {card.host_org_name ?? card.host_handle} · {distance_miles} mi · <b className="go">{card.going_count ?? 0} going</b>
                  {card.maybe_count ? ` · ${card.maybe_count} maybe` : ''}
                </p>
                <div className="badges">
                  {card.status === 'canceled' && <span className="badge bad">Canceled</span>}
                  {hasPermission(d?.permission_status) && <span className={`badge ${permissionBadge(d?.permission_status)!.cls}`}>{permissionBadge(d?.permission_status)!.short}</span>}
                  {d?.officials_coordinated && <span className="badge ok">✓ Officials coordinated</span>}
                  {!card.location_visible && card.location_reveal_at && new Date(card.location_reveal_at) > new Date() &&
                    <span className="badge">Spot drops {fmtDayTime(card.location_reveal_at)}</span>}
                  {d?.has_house_rules && <span className="badge">House rules</span>}
                </div>
                <RsvpControl eventId={event_id} current={card.my_response} houseRules={card.house_rules}
                  acknowledged={d?.i_acknowledged_rules} disabled={card.status === 'canceled'} />
              </article>
            )
          })}
        </section>
      ))}
    </main>
  )
}
