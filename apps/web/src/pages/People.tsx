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
// Friends tab: one search box, always there. Empty = your friends. Typing = your friends who match, then
// other riders: an exact @handle always (fn_find_rider), plus anyone with "Let riders find me" on
// (fn_search_riders, 035 — on by default). Tap anyone to open their profile.
function Friends() {
  const nav = useNavigate()
  const people = usePeople()
  const act = usePeopleAction()
  const dm = useStartDm()
  const [q, setQ] = useState('')
  const typed = q.trim().replace(/^@/, '').toLowerCase()
  const exact = useFindRider(q)
  const search = useSearchRiders(q)

  const friends = (people.data ?? []).filter((p) => p.relation === 'accepted')
    .filter((p) => !typed || p.handle?.toLowerCase().includes(typed) || p.display_name?.toLowerCase().includes(typed))
  const friendIds = new Set(friends.map((f) => f.rider_id))
  const others: FoundRider[] = []
  if (exact.data && exact.data.relation !== 'me') others.push(exact.data)
  for (const r of search.data ?? []) if (!others.some((x) => x.rider_id === r.rider_id)) others.push(r)
  const strangers = others.filter((r) => r.relation !== 'friend' && !friendIds.has(r.rider_id))
  const searching = typed.length >= 2
  const loading = exact.isFetching || search.isFetching

  const message = (riderId: string) => dm.mutate(riderId, { onSuccess: (c) => nav(`/messages/${c.conversation_id}`) })

  return (
    <>
      <input className="input" type="search" value={q} onChange={(e) => setQ(e.target.value)} placeholder="Find riders by handle or name"
        autoCapitalize="none" autoCorrect="off" spellCheck={false} aria-label="Find riders by handle or name" />
      {(act.error || dm.error) && <p className="error" role="alert">{errText(act.error ?? dm.error)}</p>}

      {!people.isLoading && !typed && friends.length === 0 && (
        <EmptyState scrawl="no homies yet" title="No friends on here yet">
          <p className="muted small" style={{ maxWidth: 300 }}>Search for riders above, or at the lot tap <b>My code</b> and let them
            scan it — you’re friends instantly.</p>
        </EmptyState>
      )}

      {friends.length > 0 && (
        <section aria-label="Friends">
          {typed && <h2 className="label">Your friends</h2>}
          {friends.map((f) => (
            <RiderRow key={f.rider_id!} handle={f.handle!} avatar={f.avatar_url} sub={f.display_name ?? f.home_area ?? undefined} onClick={() => nav(`/r/${f.handle}`)}>
              <button className="btn" style={{ minHeight: 40 }} disabled={dm.isPending} onClick={() => message(f.rider_id!)}>Message</button>
            </RiderRow>
          ))}
        </section>
      )}

      {typed.length === 1 && <span className="small muted">Keep typing…</span>}
      {searching && (
        <section aria-label="Other riders">
          <h2 className="label">Riders</h2>
          {strangers.map((r) => (
            <RiderRow key={r.rider_id} handle={r.handle} avatar={r.avatar_url} sub={r.display_name ?? undefined} onClick={() => nav(`/r/${r.handle}`)}>
              <RelationButton r={r} onAdd={() => act.mutate({ action: r.relation === 'incoming' ? 'accept' : 'request', riderId: r.rider_id })} pending={act.isPending} />
            </RiderRow>
          ))}
          {loading && strangers.length === 0 && <p className="small muted">Looking…</p>}
          {!loading && strangers.length === 0 && (
            <p className="small muted">No other riders match “{q.trim()}”. Some riders turn search off — ask for their exact @handle, or scan their code.</p>
          )}
        </section>
      )}
    </>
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
  const nav = useNavigate()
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
          <RiderRow key={p.rider_id!} handle={p.handle!} avatar={p.avatar_url} onClick={() => nav(`/r/${p.handle}`)} sub={p.requested_at ? `asked ${fmtDay(p.requested_at)}` : undefined}>
            <button className="btn" style={{ minHeight: 40 }} disabled={act.isPending} onClick={() => go('decline', p.rider_id!)}>No</button>
            <button className="btn ink" style={{ minHeight: 40 }} disabled={act.isPending} onClick={() => go('accept', p.rider_id!)}>Accept</button>
          </RiderRow>
        ))}
      </section>

      {(rode.data ?? []).length > 0 && (
        <section aria-label="Riders you rode with">
          <h2 className="label">You rode with</h2>
          {(rode.data ?? []).map((r) => (
            <RiderRow key={r.rider_id} handle={r.handle} avatar={r.avatar_url} onClick={() => nav(`/r/${r.handle}`)} sub={`${r.event_title} · ${fmtDay(r.last_rode)}`}>
              <button className="btn ink" style={{ minHeight: 40 }} disabled={act.isPending} onClick={() => go('request', r.rider_id)}>Add</button>
            </RiderRow>
          ))}
        </section>
      )}

      {outgoing.length > 0 && (
        <section aria-label="Requests you sent">
          <h2 className="label">You asked</h2>
          {outgoing.map((p) => (
            <RiderRow key={p.rider_id!} handle={p.handle!} avatar={p.avatar_url} onClick={() => nav(`/r/${p.handle}`)} sub="waiting on them">
              <button className="btn" style={{ minHeight: 40 }} disabled={act.isPending} onClick={() => go('remove', p.rider_id!)}>Cancel</button>
            </RiderRow>
          ))}
        </section>
      )}
    </>
  )
}
