// The host's home base for one event: countdown, checklist, invites, jobs, officials, updates, edit,
// view-as, cancel, check-ins and the after-event report once the event has started.
// Everything here is read from views the host is allowed to see; every change goes through a fn_*.
import { useState } from 'react'
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { BackIcon, ChatIcon } from '../components/Icons'
import { EventReportCard } from '../components/EventReport'
import { JobsCard, OfficialsCard, TurnoutCard } from '../components/EventHostTools'
import { Invites } from '../components/Invites'
import { TwoTap } from '../components/Pbs'
import { RouteEditor } from '../components/Route'
import { Title, TypeSticker } from '../components/Street'
import { useDeleteEvent, useEvent, useEventTypes, useEventUpdates, useHostedEvent, usePostEventUpdate } from '../lib/api'
import { errText, fmtDayTime, fromNow } from '../lib/format'
import { hasPermission } from '../lib/permission'

export const VIS: Record<string, [tag: string, name: string, badge: string]> = {
  invite_only: ['Private', 'Invite only', 'ok'], friends: ['Limited', 'Friends', ''],
  org: ['Limited', 'Crew only', ''], public: ['Public', 'Anyone on LotDaze', 'warn']
}

export function Manage() {
  const { id = '' } = useParams()
  const [params] = useSearchParams()
  const ev = useEvent(id)
  const hosted = useHostedEvent(id)
  const updates = useEventUpdates(id)
  const types = useEventTypes()
  const post = usePostEventUpdate()
  const [note, setNote] = useState('')
  const [kind, setKind] = useState<'info' | 'heads_up'>('info')
  const [cancelOpen, setCancelOpen] = useState(false)
  const [cancelWhy, setCancelWhy] = useState('')

  if (ev.isLoading || hosted.isLoading) return <main className="page no-tabs"><p className="muted">Loading…</p></main>
  const h = hosted.data
  if (!ev.data || !h) return <main className="page no-tabs"><p className="error">{ev.error ? errText(ev.error) : 'Only the host can manage this event.'}</p></main>

  const { card, decorum } = ev.data
  const now = new Date()
  const ends = h.ends_at ?? new Date(new Date(h.starts_at!).getTime() + 12 * 3600e3).toISOString()
  const over = new Date(ends) < now
  const canceled = h.status === 'canceled'
  const editable = !over && !canceled && h.status !== 'completed'
  const vis = VIS[h.visibility ?? 'invite_only']
  const started = new Date(h.starts_at!) <= now
  const canReport = started && !['canceled', 'postponed', 'draft'].includes(h.status ?? '')
  const evType = types.data?.find((t) => t.code === h.event_type_code)
  const moving = !!evType?.is_moving

  // The countdown. Each step: when, and whether it's behind us.
  const spotWhen = !h.place_name ? null
    : h.location_reveal_at ? h.location_reveal_at
    : null
  const steps: { label: string; at: string | null; note?: string }[] = [
    { label: 'Posted', at: h.created_at },
    { label: h.place_name ? 'Spot drops' : 'Spot not added yet', at: spotWhen,
      note: !h.place_name ? 'Add it any time — Edit details.'
        : h.location_requires_rsvp ? (spotWhen ? '…to riders who RSVP’d going or maybe' : 'Shown to riders once they RSVP going or maybe')
        : spotWhen ? '…to everyone who can see the event' : 'Visible to everyone who can see the event' },
    { label: evType?.start_label ?? 'Starts', at: h.starts_at },
    { label: evType?.end_label ?? 'Ends', at: ends }
  ]

  // What a good host checks before the day.
  const checks: { ok: boolean; text: string; hint: string }[] = [
    { ok: !!h.place_name, text: 'Spot added', hint: 'Riders can’t Navigate without it.' },
    { ok: h.visibility !== 'invite_only' || Number(h.invite_count) > 0, text: h.visibility === 'invite_only' ? `${h.invite_count ?? 0} invited` : 'People can find it',
      hint: 'Invite-only: nobody sees it until you invite them.' },
    { ok: !!h.house_rules?.trim(), text: 'House rules set', hint: 'Everyone acknowledges them when they RSVP.' },
    ...(evType?.uses_lot_permission === false ? [] : [{ ok: hasPermission(decorum?.permission_status),
      text: decorum?.permission_status === 'confirmed_verbal' ? 'Verbal OK on file (get it in writing if you can)' : 'Lot permission on file',
      hint: 'Optional, but the owner’s OK keeps lots open for everyone. Pick a saved spot with permission on file (Me → My spots).' }])
  ]

  const sendNote = () => post.mutate({ eventId: id, body: note.trim(), kind }, { onSuccess: () => setNote('') })
  const cancelEvent = () => post.mutate({ eventId: id, kind: 'canceled', body: cancelWhy.trim() || 'Canceled by the host.' },
    { onSuccess: () => setCancelOpen(false) })

  return (
    <main className="page no-tabs">
      <div className="row" style={{ justifyContent: 'space-between' }}>
        <Link to="/hosting" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />Hosting</Link>
        <TypeSticker code={h.event_type_code} name={h.event_type} />
      </div>
      <div>
        <Title size="lg" spray={110}>{h.title}</Title>
        <p className="small" style={{ margin: '6px 0 0' }}>
          <span className={`badge ${vis[2]}`}>{vis[0]}</span> <span className="muted">{vis[1]}</span>
          {h.status !== 'scheduled' && <> · <span className={`badge ${canceled ? 'bad' : ''}`}>{h.status}</span></>}
        </p>
      </div>

      {canReport && <EventReportCard eventId={id} moving={moving} goingCount={Number(card.going_count ?? 0)} />}

      {editable && <Link to={`/e/${id}/edit`} className="btn ink block">Edit details</Link>}
      <div className="row">
        <Link to={`/e/${id}`} className="btn grow">Event page</Link>
        <Link to={`/e/${id}?as=stranger`} className="btn grow">View as…</Link>
      </div>

      <section className="card" aria-label="Countdown">
        {steps.map((s, i) => {
          const past = !!s.at && new Date(s.at) <= now
          return (
            <div key={i} className="row" style={{ padding: '8px 0', borderTop: i ? '1px solid var(--line)' : 0, alignItems: 'flex-start' }}>
              <span className={`badge ${past ? 'ok' : ''}`} style={{ minWidth: 26, justifyContent: 'center' }}>{past ? '✓' : i + 1}</span>
              <div className="grow small">
                <b>{s.label}</b>{s.at && <span className="muted"> · {fmtDayTime(s.at)} · {fromNow(s.at)}</span>}
                {s.note && <div className="muted">{s.note}</div>}
              </div>
            </div>
          )
        })}
      </section>

      <section aria-label="Turnout" className="row" style={{ gap: 8 }}>
        {([['Going', card.going_count, 'ok'], ['Maybe', card.maybe_count, 'warn'], ['Waitlist', card.waitlist_count, '']] as const).map(([l, n, b]) => (
          <div key={l} className="card grow center" style={{ padding: '10px 6px' }}>
            <div style={{ fontSize: 24, fontWeight: 800 }}>{n ?? 0}</div>
            <span className={`badge ${b}`}>{l}</span>
          </div>
        ))}
      </section>
      {h.capacity && <p className="small muted" style={{ margin: 0 }}>Cap: {h.capacity}. Raising it fills spots from the waitlist automatically.</p>}
      {started && !canceled && <TurnoutCard eventId={id} />}

      {editable && (
        <section className="card" aria-label="Checklist">
          <b>Before the day</b>
          {checks.map((c) => (
            <div key={c.text} className="row small" style={{ padding: '7px 0', alignItems: 'flex-start' }}>
              <span className={`badge ${c.ok ? 'ok' : 'warn'}`}>{c.ok ? '✓' : '!'}</span>
              <div className="grow"><b>{c.text}</b>{!c.ok && <div className="muted">{c.hint}</div>}</div>
            </div>
          ))}
        </section>
      )}

      {editable && <Invites eventId={id} isHost visibility={h.visibility} startOpen={params.get('invite') === '1'} />}

      {editable && evType?.uses_route && <RouteEditor eventId={id} />}
      {!canceled && (evType?.jobs ?? []).length > 0 && <JobsCard eventId={id} jobs={evType!.jobs} />}
      {!canceled && evType && <OfficialsCard eventId={id} mode={evType.officials as 'off' | 'optional' | 'shown'} />}

      <section className="card stack" aria-label="Updates">
        <b>Updates</b>
        {editable && (
          <>
            <textarea className="input" value={note} onChange={(e) => setNote(e.target.value)} maxLength={1000}
              placeholder="Running 20 late · Bring water, it’s hot · Rain plan is on" />
            <div className="row">
              <div className="seg grow" role="group" aria-label="Kind of update">
                <button type="button" aria-pressed={kind === 'info'} onClick={() => setKind('info')}>Info</button>
                <button type="button" aria-pressed={kind === 'heads_up'} onClick={() => setKind('heads_up')}>Heads up</button>
              </div>
              <button className="btn ink" disabled={!note.trim() || post.isPending} onClick={sendNote}>Post</button>
            </div>
            <span className="tiny muted">Everyone who can see the event sees updates. Don’t put the spot in here.</span>
          </>
        )}
        {post.error && <p className="error" role="alert" style={{ margin: 0 }}>{errText(post.error)}</p>}
        {(updates.data ?? []).map((u) => (
          <div key={u.event_update_id} className="small" style={{ borderTop: '1px solid var(--line)', paddingTop: 8 }}>
            <span className={`badge ${u.update_kind === 'canceled' ? 'bad' : u.update_kind === 'info' ? '' : 'warn'}`}>{u.update_kind.replace('_', ' ')}</span>
            <span className="muted"> {fromNow(u.created_at)}</span>
            <div style={{ whiteSpace: 'pre-wrap', marginTop: 4 }}>{u.body}</div>
          </div>
        ))}
        {updates.data?.length === 0 && <span className="small muted">No updates yet.</span>}
      </section>

      <Link to={`/e/${id}/chat`} className="btn block"><ChatIcon size={18} />Event chat</Link>

      {editable && !cancelOpen && <button className="link-btn" style={{ color: 'var(--stop)' }} onClick={() => setCancelOpen(true)}>Cancel this event…</button>}
      {canceled && <DeleteEvent eventId={id} />}
      {cancelOpen && (
        <section className="card stack" aria-label="Cancel event" style={{ borderColor: 'var(--stop)' }}>
          <b>Cancel the event?</b>
          <span className="small muted">Everyone who can see it gets your note, and the spot is hidden again. This can’t be undone.</span>
          <textarea className="input" value={cancelWhy} onChange={(e) => setCancelWhy(e.target.value)} placeholder="Why (optional): rain, lot owner said no…" />
          <div className="row">
            <button className="btn grow" onClick={() => setCancelOpen(false)}>Keep it</button>
            <button className="btn grow" style={{ background: 'var(--stop)', color: 'var(--onfill)', border: 0 }} disabled={post.isPending} onClick={cancelEvent}>Cancel event</button>
          </div>
        </section>
      )}
    </main>
  )
}

/** A canceled event can be deleted, so it stops sitting on Hosting (a duplicate, a double post when the app hung). */
function DeleteEvent({ eventId }: { eventId: string }) {
  const del = useDeleteEvent()
  const nav = useNavigate()
  return (
    <section className="card stack" aria-label="Delete event" style={{ borderStyle: 'dashed' }}>
      <b>Delete it?</b>
      <span className="small muted">It disappears for everyone — your Hosting list, guests’ lists, links — and its chat closes. Guests already got
        the canceled note. Use it for duplicates and mistakes.</span>
      {del.error && <p className="error" role="alert" style={{ margin: 0 }}>{errText(del.error)}</p>}
      <TwoTap className="btn stop" label="Delete this event" armed="Tap again to delete it" disabled={del.isPending}
        onConfirm={() => del.mutate({ eventId }, { onSuccess: () => nav('/hosting', { replace: true }) })} />
    </section>
  )
}
