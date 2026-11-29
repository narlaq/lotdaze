// People tab: Friends · Requests · Crews.
// Every action is a database function (fn_request_connection, fn_block_rider, …) that checks the rules;
// this page only shows the lists and the buttons.
import { useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { RiderRow } from '../components/RiderRow'
import { EmptyState, Title } from '../components/Street'
import { useFindRider, usePeople, usePeopleAction, useRodeWith, useSearchRiders, useStartDm, type FoundRider } from '../lib/api'
import { errText, fmtDay } from '../lib/format'
import { Crews } from './Crews'

type Tab = 'friends' | 'requests' | 'crews'

export function People() {
  const [params, setParams] = useSearchParams()
  const tab = (params.get('tab') as Tab) || 'friends'
  const people = usePeople()
  const incoming = (people.data ?? []).filter((p) => p.relation === 'incoming').length

  return (
    <main className="page">
      <div className="row">
        <div className="grow"><Title size="lg">People</Title></div>
        <Link to="/me/code" className="btn" style={{ minHeight: 40 }}>My code</Link>
      </div>
      <div className="seg" role="tablist" aria-label="People">
        {([['friends', 'Friends'], ['requests', incoming ? `Requests (${incoming})` : 'Requests'], ['crews', 'Crews']] as const).map(([k, label]) => (
          <button key={k} role="tab" aria-pressed={tab === k} aria-selected={tab === k} onClick={() => setParams({ tab: k }, { replace: true })}>{label}</button>
        ))}
      </div>
      {tab === 'friends' && <Friends />}
      {tab === 'requests' && <Requests />}
      {tab === 'crews' && <Crews embedded />}
    </main>
  )
}

// ---------------------------------------------------------------------------
function Friends() {
  const nav = useNavigate()
  const people = usePeople()
  const act = usePeopleAction()
  const dm = useStartDm()
  const [filter, setFilter] = useState('')
  const [adding, setAdding] = useState(false)
  const [open, setOpen] = useState<string | null>(null)
  const [confirmBlock, setConfirmBlock] = useState<string | null>(null)

  const friends = (people.data ?? []).filter((p) => p.relation === 'accepted')
    .filter((p) => !filter || p.handle?.toLowerCase().includes(filter.toLowerCase().replace(/^@/, '')))

  const message = (riderId: string) => dm.mutate(riderId, { onSuccess: (c) => nav(`/messages/${c.conversation_id}`) })

  return (
    <>
      <div className="row">
        <input className="input grow" value={filter} onChange={(e) => setFilter(e.target.value)} placeholder="Filter friends" aria-label="Filter friends" />
        <button className={`btn ${adding ? '' : 'paint'}`} style={{ minHeight: 48 }} onClick={() => setAdding(!adding)}>{adding ? 'Close' : 'Add'}</button>
      </div>
      {adding && <AddRider />}
      {(act.error || dm.error) && <p className="error" role="alert">{errText(act.error ?? dm.error)}</p>}

      {!people.isLoading && friends.length === 0 && !filter && (
        <EmptyState scrawl="no homies yet" title="No friends on here yet">
          <p className="muted small" style={{ maxWidth: 300 }}>At the lot? Tap <b>My code</b> and let them scan it — you’re friends instantly.
            Or add someone by their exact @handle.</p>
        </EmptyState>
      )}
      <section aria-label="Friends">
        {friends.map((f) => (
          <div key={f.rider_id!}>
            <RiderRow handle={f.handle!} avatar={f.avatar_url} sub={f.home_area ?? undefined} onClick={() => setOpen(open === f.rider_id ? null : f.rider_id)}>
              <button className="btn" style={{ minHeight: 40 }} disabled={dm.isPending} onClick={() => message(f.rider_id!)}>Message</button>
            </RiderRow>
            {open === f.rider_id && (
              <div className="row" style={{ padding: '8px 0 12px', gap: 8 }}>
                <button className="btn grow" style={{ minHeight: 40 }} onClick={() => act.mutate({ action: 'remove', riderId: f.rider_id! })}>Unfriend</button>
                {confirmBlock === f.rider_id
                  ? <button className="btn grow" style={{ minHeight: 40, background: 'var(--stop)', color: 'var(--onfill)', border: 0 }}
                      onClick={() => act.mutate({ action: 'block', riderId: f.rider_id! }, { onSuccess: () => setConfirmBlock(null) })}>Yes, block</button>
                  : <button className="btn grow" style={{ minHeight: 40 }} onClick={() => setConfirmBlock(f.rider_id!)}>Block…</button>}
              </div>
            )}
            {open === f.rider_id && confirmBlock === f.rider_id &&
              <p className="small muted" style={{ margin: '0 0 8px' }}>Blocking hides you from each other everywhere — events, chats, profiles. Undo it in Me → Privacy.</p>}
          </div>
        ))}
      </section>
    </>
  )
}

// Add by exact handle, plus search among riders who opted in.
function AddRider() {
  const [q, setQ] = useState('')
  const exact = useFindRider(q)
  const search = useSearchRiders(q)
  const act = usePeopleAction()
  const results: FoundRider[] = []
  if (exact.data) results.push(exact.data)
  for (const r of search.data ?? []) if (!results.some((x) => x.rider_id === r.rider_id)) results.push(r)

  return (
    <section className="card stack" aria-label="Add a rider">
      <input className="input" value={q} onChange={(e) => setQ(e.target.value)} placeholder="@handle"
        autoCapitalize="none" autoCorrect="off" spellCheck={false} aria-label="Rider handle" autoFocus />
      <span className="tiny muted">Exact handles always work. Partial search only finds riders who turned on “Let riders find me”.</span>
      {results.map((r) => (
        <RiderRow key={r.rider_id} handle={r.handle} avatar={r.avatar_url} sub={r.display_name ?? undefined}>
          <RelationButton r={r} onAdd={() => act.mutate({ action: r.relation === 'incoming' ? 'accept' : 'request', riderId: r.rider_id })} pending={act.isPending} />
        </RiderRow>
      ))}
      {q.trim().replace(/^@/, '').length >= 3 && !exact.isLoading && !search.isLoading && results.length === 0 &&
        <span className="small muted">No rider called @{q.trim().replace(/^@/, '')}.</span>}
      {act.error && <p className="error" style={{ margin: 0 }}>{errText(act.error)}</p>}
    </section>
  )
}

function RelationButton({ r, onAdd, pending }: { r: FoundRider; onAdd: () => void; pending: boolean }) {
  if (r.relation === 'me') return <span className="badge">You</span>
  if (r.relation === 'friend') return <span className="badge ok">Friends</span>
  if (r.relation === 'outgoing') return <span className="badge warn">Requested</span>
  return <button className="btn ink" style={{ minHeight: 40 }} disabled={pending} onClick={onAdd}>{r.relation === 'incoming' ? 'Accept' : 'Add'}</button>
}

// ---------------------------------------------------------------------------
function Requests() {
  const people = usePeople()
  const rode = useRodeWith()
  const act = usePeopleAction()
  const incoming = (people.data ?? []).filter((p) => p.relation === 'incoming')
  const outgoing = (people.data ?? []).filter((p) => p.relation === 'outgoing')
  const go = (action: 'accept' | 'decline' | 'remove' | 'request', riderId: string) => act.mutate({ action, riderId })

  return (
    <>
      {act.error && <p className="error" role="alert">{errText(act.error)}</p>}
      <section aria-label="Incoming requests">
        <h2 className="label">Want to be friends</h2>
        {incoming.length === 0 && <p className="small muted">Nothing waiting.</p>}
        {incoming.map((p) => (
          <RiderRow key={p.rider_id!} handle={p.handle!} avatar={p.avatar_url} sub={p.requested_at ? `asked ${fmtDay(p.requested_at)}` : undefined}>
            <button className="btn" style={{ minHeight: 40 }} disabled={act.isPending} onClick={() => go('decline', p.rider_id!)}>No</button>
            <button className="btn ink" style={{ minHeight: 40 }} disabled={act.isPending} onClick={() => go('accept', p.rider_id!)}>Accept</button>
          </RiderRow>
        ))}
      </section>

      {(rode.data ?? []).length > 0 && (
        <section aria-label="Riders you rode with">
          <h2 className="label">You rode with</h2>
          {(rode.data ?? []).map((r) => (
            <RiderRow key={r.rider_id} handle={r.handle} avatar={r.avatar_url} sub={`${r.event_title} · ${fmtDay(r.last_rode)}`}>
              <button className="btn ink" style={{ minHeight: 40 }} disabled={act.isPending} onClick={() => go('request', r.rider_id)}>Add</button>
            </RiderRow>
          ))}
        </section>
      )}

      {outgoing.length > 0 && (
        <section aria-label="Requests you sent">
          <h2 className="label">You asked</h2>
          {outgoing.map((p) => (
            <RiderRow key={p.rider_id!} handle={p.handle!} avatar={p.avatar_url} sub="waiting on them">
              <button className="btn" style={{ minHeight: 40 }} disabled={act.isPending} onClick={() => go('remove', p.rider_id!)}>Cancel</button>
            </RiderRow>
          ))}
        </section>
      )}
    </>
  )
}
