import { useState } from 'react'
import { Link } from 'react-router-dom'
import { EmptyState, Title } from '../components/Street'
import { useConversations, useCreateOrg, useMe, useMyOrgs, useShowCrewOnProfile } from '../lib/api'
import { errText } from '../lib/format'

const slugify = (s: string) => s.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 40)

/** Crews list + start a crew. Shown inside People (embedded) — kept as its own component. */
export function Crews({ embedded = false }: { embedded?: boolean }) {
  const { data: me } = useMe()
  const orgs = useMyOrgs()
  const convs = useConversations()
  const create = useCreateOrg()
  const showOnProfile = useShowCrewOnProfile()
  const [show, setShow] = useState(false)
  const [name, setName] = useState('')
  const [type, setType] = useState('crew')
  const [policy, setPolicy] = useState<'open' | 'request' | 'invite_only'>('request')
  const chatFor = (orgId?: string | null) => convs.data?.find((c) => c.kind === 'crew' && c.org_id === orgId)?.conversation_id

  const body = (
    <>
      <div className="row"><div className="grow">{embedded ? <h2 className="label" style={{ margin: 0 }}>My crews</h2> : <Title size="lg">Crews</Title>}</div>
        <button className="btn" onClick={() => setShow(!show)}>{show ? 'Cancel' : 'Start a crew'}</button></div>

      {show && (
        <div className="card stack">
          <label className="field"><span className="label" style={{ margin: 0 }}>Name</span>
            <input className="input" value={name} onChange={(e) => setName(e.target.value)} placeholder="Kzoo Stunt Crew" /></label>
          <div className="row">
            <label className="field grow"><span className="small muted">Type</span>
              <select className="input" value={type} onChange={(e) => setType(e.target.value)}>
                <option value="crew">Crew</option><option value="club">Club</option><option value="org">Org</option>
              </select></label>
            <label className="field grow"><span className="small muted">Joining</span>
              <select className="input" value={policy} onChange={(e) => setPolicy(e.target.value as typeof policy)}>
                <option value="request">Ask to join</option><option value="open">Anyone can join</option><option value="invite_only">Invite only</option>
              </select></label>
          </div>
          {create.error && <p className="error">{errText(create.error)}</p>}
          <button className="btn paint block" disabled={name.trim().length < 3 || create.isPending}
            onClick={() => create.mutate({ name: name.trim(), slug: slugify(name), type, joinPolicy: policy, homeArea: me?.home_area ?? undefined },
              { onSuccess: () => { setShow(false); setName('') } })}>Create</button>
        </div>
      )}

      {!orgs.isLoading && (orgs.data ?? []).length === 0 && !show && (
        <EmptyState scrawl="solo for now" title="No crews yet">
          <p className="muted small">Start one, or get invited by a crew you ride with.</p>
        </EmptyState>
      )}
      {(orgs.data ?? []).map((o) => (
        <div key={o.org_id!} className="card row">
          <div className="grow">
            <b>{o.name}</b>
            <div className="small muted">{o.org_type} · {o.member_count} riders{o.role !== 'member' ? ` · you're ${o.role}` : ''}
              {o.membership_status !== 'active' ? ` · ${o.membership_status}` : ''}</div>
          </div>
          {o.membership_status === 'active' && (
            <label className="small row" style={{ gap: 6, whiteSpace: 'nowrap' }} title="Show this crew on your profile">
              <input type="checkbox" checked={!!o.show_on_profile} disabled={showOnProfile.isPending} style={{ width: 20, height: 20, accentColor: 'var(--ink)' }}
                onChange={(e) => showOnProfile.mutate({ orgId: o.org_id!, show: e.target.checked })} />On profile
            </label>
          )}
          {chatFor(o.org_id) && <Link className="btn" style={{ minHeight: 40 }} to={`/messages/${chatFor(o.org_id)}`}>Chat</Link>}
        </div>
      ))}
    </>
  )
  return embedded ? body : <main className="page">{body}</main>
}
