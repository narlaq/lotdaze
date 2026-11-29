// My crews (inside People → Crews) + start a new one. Tap a crew for its page (roster, chat, edit).
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { Choices } from '../components/Choices'
import { EmptyState, Title } from '../components/Street'
import { useConversations, useCreateOrg, useMe, useMyOrgs, useOrgAction, useShowCrewOnProfile } from '../lib/api'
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

  const body = (
    <>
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
          <p className="muted small">Start one, or get invited by a crew you ride with.</p>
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
    </>
  )
  return embedded ? body : <main className="page">{body}</main>
}
