// People → Crews: find crews (search + kind), my crews, and start a new one. Tap a crew for its page
// (roster, chat, edit). Search is fn_search_orgs (038): listed crews only, never ones that banned you;
// joining goes through fn_join_org, which decides open / ask / invite-only.
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { Choices } from '../components/Choices'
import { EmptyState, Title } from '../components/Street'
import { useConversations, useCreateOrg, useMe, useMyOrgs, useOrgAction, useSearchOrgs, useShowCrewOnProfile, type OrgResult } from '../lib/api'
import { errText } from '../lib/format'
import { JOIN_POLICIES, ORG_TYPES, orgTypeLabel, type OrgType } from '../lib/orgTypes'

const slugify = (s: string) => s.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 40)

/** Crews list + start a crew. Shown inside People (embedded) — kept as its own component. */
export function Crews({ embedded = false }: { embedded?: boolean }) {
  const { data: me } = useMe()
  const orgs = useMyOrgs()
  const convs = useConversations()
  const create = useCreateOrg()
  const act = useOrgAction()
  const showOnProfile = useShowCrewOnProfile()
  const [show, setShow] = useState(false)
  const [name, setName] = useState('')
  const [type, setType] = useState<OrgType>('crew')
  const [policy, setPolicy] = useState<'open' | 'request' | 'invite_only'>('request')
  const chatFor = (orgId?: string | null) => convs.data?.find((c) => c.kind === 'crew' && c.org_id === orgId)?.conversation_id

  const [query, setQuery] = useState('')
  const [kind, setKind] = useState<OrgType | null>(null)
  const typed = query.trim().replace(/^@/, '')
  const found = useSearchOrgs(typed.length === 1 ? '' : query, kind)
  const searching = typed.length >= 2
  // Not searching: suggestions are the crews you're not already part of.
  const suggestions = (found.data ?? []).filter((o) => !['active', 'invited', 'requested'].includes(o.my_status ?? ''))

  const finder = (
    <section className="stack" style={{ gap: 8 }} aria-label="Find crews">
      <input className="input" type="search" value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Find crews, clubs, shops…"
        autoCapitalize="none" autoCorrect="off" spellCheck={false} aria-label="Find crews, clubs, shops" />
      <div className="badges" role="group" aria-label="Kind">
        {([null, ...ORG_TYPES.map((t) => t.value)] as (OrgType | null)[]).map((k) => (
          <button key={k ?? 'all'} type="button" className="chip" aria-pressed={kind === k}
            style={{ minHeight: 34, border: 0, cursor: 'pointer', ...(kind === k ? { background: 'var(--ink)', color: 'var(--ground)' } : {}) }}
            onClick={() => setKind(k)}>{k ? orgTypeLabel(k) : 'All'}</button>
        ))}
      </div>
      {typed.length === 1 && <span className="small muted">Keep typing…</span>}
      {searching && <>
        {(found.data ?? []).map((o) => <OrgCard key={o.org_id} o={o} />)}
        {!found.isFetching && (found.data ?? []).length === 0 && (
          <p className="small muted" style={{ margin: 0 }}>No {kind ? orgTypeLabel(kind).toLowerCase() + 's' : 'crews'} match “{query.trim()}”. Some crews are unlisted —
            ask a member for an invite, or start your own.</p>
        )}
      </>}
    </section>
  )

  const body = (
    <>
      {finder}
      {!searching && <>
      <div className="row"><div className="grow">{embedded ? <h2 className="label" style={{ margin: 0 }}>My crews</h2> : <Title size="lg">Crews</Title>}</div>
        <button className="btn" onClick={() => setShow(!show)}>{show ? 'Cancel' : 'Start one'}</button></div>

      {show && (
        <div className="card stack">
          <label className="field"><span className="label" style={{ margin: 0 }}>Name</span>
            <input className="input" value={name} onChange={(e) => setName(e.target.value)} placeholder="Kzoo Stunt Crew" maxLength={60} /></label>
          <Choices label="What it is" value={type} options={ORG_TYPES} onChange={setType} />
          <Choices label="Joining" value={policy} options={JOIN_POLICIES} onChange={setPolicy} />
          {create.error && <p className="error">{errText(create.error)}</p>}
          <button className="btn paint block" disabled={name.trim().length < 3 || create.isPending}
            onClick={() => create.mutate({ name: name.trim(), slug: slugify(name), type, joinPolicy: policy, homeArea: me?.home_area ?? undefined },
              { onSuccess: () => { setShow(false); setName('') } })}>Create</button>
        </div>
      )}

      {!orgs.isLoading && (orgs.data ?? []).length === 0 && !show && (
        <EmptyState scrawl="solo for now" title="No crews yet">
          <p className="muted small">{suggestions.length ? 'Check out the crews below, search for one, or start your own.' : 'Search for one above, or start your own.'}</p>
        </EmptyState>
      )}
      {act.error && <p className="error" role="alert">{errText(act.error)}</p>}
      {(orgs.data ?? []).map((o) => (
        <div key={o.org_id!} className="card stack" style={{ gap: 8 }}>
          <div className="row">
            <Link to={`/c/${o.slug}`} className="grow" style={{ textDecoration: 'none' }}>
              <b>{o.name}</b>
              <div className="small muted">{orgTypeLabel(o.org_type)} · {o.member_count} riders{o.role !== 'member' ? ` · you're ${o.role}` : ''}
                {o.membership_status === 'requested' ? ' · request sent' : ''}</div>
            </Link>
            {o.membership_status === 'active' && chatFor(o.org_id) && <Link className="btn" style={{ minHeight: 40 }} to={`/messages/${chatFor(o.org_id)}`}>Chat</Link>}
          </div>
          {o.membership_status === 'invited' && (
            <div className="row">
              <span className="small grow">You’re invited.</span>
              <button className="btn" style={{ minHeight: 40 }} disabled={act.isPending} onClick={() => act.mutate({ action: 'leave', orgId: o.org_id! })}>Decline</button>
              <button className="btn ink" style={{ minHeight: 40 }} disabled={act.isPending} onClick={() => act.mutate({ action: 'join', orgId: o.org_id! })}>Join</button>
            </div>
          )}
          {o.membership_status === 'active' && (
            <label className="small row" style={{ gap: 8 }}>
              <input type="checkbox" checked={!!o.show_on_profile} disabled={showOnProfile.isPending} style={{ width: 20, height: 20, accentColor: 'var(--ink)' }}
                onChange={(e) => showOnProfile.mutate({ orgId: o.org_id!, show: e.target.checked })} />Show on my profile
            </label>
          )}
        </div>
      ))}

      {suggestions.length > 0 && (
        <section className="stack" aria-label="Crews to check out">
          <h2 className="label" style={{ marginBottom: 0 }}>Crews to check out</h2>
          {me?.home_area && <span className="tiny muted" style={{ marginTop: -4 }}>Around {me.home_area} first, then the biggest.</span>}
          {suggestions.map((o) => <OrgCard key={o.org_id} o={o} />)}
        </section>
      )}
      </>}
    </>
  )
  return embedded ? body : <main className="page">{body}</main>
}

/** One crew in search: what it is, where, how big, friends in it, and the one thing you can do. */
function OrgCard({ o }: { o: OrgResult }) {
  const act = useOrgAction()
  const status = o.my_status
  const joinable = !status || status === 'left' || status === 'removed'
  return (
    <div className="card stack" style={{ gap: 6 }}>
      <div className="row" style={{ alignItems: 'flex-start' }}>
        <Link to={`/c/${o.slug}`} className="grow" style={{ textDecoration: 'none', minWidth: 0 }}>
          <b>{o.name}</b>
          <div className="small muted">{orgTypeLabel(o.org_type)}{o.home_area ? ` · ${o.home_area}` : ''} · {o.member_count} {o.member_count === 1 ? 'rider' : 'riders'}</div>
        </Link>
        {status === 'active' && <span className="badge ok">Member</span>}
        {status === 'requested' && <span className="badge warn">Requested</span>}
        {status === 'invited' && <button className="btn ink sm" disabled={act.isPending} onClick={() => act.mutate({ action: 'join', orgId: o.org_id })}>Accept invite</button>}
        {joinable && o.join_policy === 'open' && <button className="btn ink sm" disabled={act.isPending} onClick={() => act.mutate({ action: 'join', orgId: o.org_id })}>Join</button>}
        {joinable && o.join_policy === 'request' && <button className="btn ink sm" disabled={act.isPending} onClick={() => act.mutate({ action: 'join', orgId: o.org_id })}>Ask to join</button>}
        {joinable && o.join_policy === 'invite_only' && <span className="badge">Invite only</span>}
      </div>
      {o.bio && <span className="small" style={{ display: '-webkit-box', WebkitLineClamp: 2, WebkitBoxOrient: 'vertical', overflow: 'hidden' }}>{o.bio}</span>}
      {o.friends_in > 0 && <span className="tiny muted">{o.friends_in === 1 ? '1 friend rides' : `${o.friends_in} friends ride`} with them</span>}
      {status === 'requested' && <span className="tiny muted">An admin will see your request. <button className="link-btn tiny" disabled={act.isPending}
        onClick={() => act.mutate({ action: 'leave', orgId: o.org_id })}>Cancel request</button></span>}
      {act.error && <p className="error" role="alert">{errText(act.error)}</p>}
    </div>
  )
}
