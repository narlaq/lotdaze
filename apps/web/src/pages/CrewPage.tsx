// One crew / club / org: what it is, who's in it (as far as I may see), and what I can do.
// Admins also get join requests, pending invites, invite-by-handle and member actions.
import { useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { RiderRow } from '../components/RiderRow'
import { ReportButton } from '../components/Report'
import { EmptyState, Title } from '../components/Street'
import { TrackRecord } from '../components/TrackRecord'
import { useConversations, useMySpots, useOrg, useOrgAction, useOrgRoster } from '../lib/api'
import { SpotRow } from './MySpots'
import { errText } from '../lib/format'
import { orgTypeLabel } from '../lib/orgTypes'

export function CrewPage() {
  const { slug = '' } = useParams()
  const nav = useNavigate()
  const org = useOrg(slug)
  const o = org.data
  const roster = useOrgRoster(o?.org_id)
  const act = useOrgAction()
  const convs = useConversations()
  const spots = useMySpots()
  const [invite, setInvite] = useState('')
  const [open, setOpen] = useState<string | null>(null)

  const back = <button className="row link-btn" style={{ textDecoration: 'none', fontWeight: 700, paddingLeft: 0 }} onClick={() => nav(-1)}><BackIcon size={18} />Back</button>
  if (org.isLoading) return <main className="page no-tabs">{back}<p className="muted">Loading…</p></main>
  if (!o) return (
    <main className="page no-tabs">{back}
      <EmptyState scrawl="who?" title="Crew not found"><p className="muted small">It may be unlisted, closed, or the link is off.</p></EmptyState>
    </main>
  )

  const id = o.org_id!
  const members = (roster.data ?? []).filter((m) => m.status === 'active')
  const requests = (roster.data ?? []).filter((m) => m.status === 'requested')
  const invited = (roster.data ?? []).filter((m) => m.status === 'invited')
  const chat = convs.data?.find((c) => c.kind === 'crew' && c.org_id === id)?.conversation_id
  const isOwner = o.my_role === 'owner'
  const run = (a: Parameters<typeof act.mutate>[0], done?: () => void) => act.mutate(a, { onSuccess: () => { done?.(); org.refetch() } })

  let membership: React.ReactNode
  if (o.my_role) membership = (
    <div className="row">
      {chat && <Link to={`/messages/${chat}`} className="btn ink grow">Crew chat</Link>}
      {o.i_am_admin && <Link to={`/c/${slug}/edit`} className="btn grow">Edit crew</Link>}
      {!isOwner && <button className="btn grow" disabled={act.isPending} onClick={() => run({ action: 'leave', orgId: id })}>Leave</button>}
    </div>)
  else if (o.my_status === 'invited') membership = (
    <div className="row">
      <button className="btn paint grow" disabled={act.isPending} onClick={() => run({ action: 'join', orgId: id })}>Accept invite</button>
      <button className="btn grow" disabled={act.isPending} onClick={() => run({ action: 'leave', orgId: id })}>Decline</button>
    </div>)
  else if (o.my_status === 'requested') membership = (
    <div className="row"><span className="badge warn" style={{ alignSelf: 'center' }}>Request sent</span>
      <button className="btn grow" disabled={act.isPending} onClick={() => run({ action: 'leave', orgId: id })}>Cancel request</button></div>)
  else if (o.join_policy === 'invite_only') membership = <p className="small muted" style={{ margin: 0 }}>Invite only — ask someone in it.</p>
  else membership = (
    <button className="btn paint block" disabled={act.isPending} onClick={() => run({ action: 'join', orgId: id })}>
      {o.join_policy === 'open' ? 'Join' : 'Ask to join'}</button>)

  return (
    <main className="page no-tabs">
      {back}
      <div>
        <Title size="lg">{o.name}</Title>
        <p className="small" style={{ margin: '6px 0 0' }}>
          <span className="badge">{orgTypeLabel(o.org_type)}</span>{' '}
          <span className="muted">{o.member_count} {o.member_count === 1 ? 'rider' : 'riders'}{o.home_area ? ` · ${o.home_area}` : ''}</span>
          {o.my_role && o.my_role !== 'member' && <> · <span className="badge ok">you’re {o.my_role}</span></>}
        </p>
      </div>
      {o.bio && <p style={{ margin: 0, whiteSpace: 'pre-wrap' }}>{o.bio}</p>}
      {membership}
      {act.error && <p className="error" role="alert">{errText(act.error)}</p>}

      {o.i_am_admin && (
        <section className="card stack" aria-label="Admin">
          <b>Bring people in</b>
          <form className="row" onSubmit={(e) => { e.preventDefault(); if (invite.trim()) run({ action: 'invite', orgId: id, handle: invite }, () => setInvite('')) }}>
            <input className="input grow" value={invite} onChange={(e) => setInvite(e.target.value)} placeholder="@handle (exact)"
              autoCapitalize="none" autoCorrect="off" spellCheck={false} aria-label="Invite by handle" />
            <button className="btn ink" type="submit" disabled={!invite.trim() || act.isPending}>Invite</button>
          </form>
          {requests.length > 0 && <h2 className="label" style={{ margin: '4px 0 0' }}>Asking to join</h2>}
          {requests.map((m) => (
            <RiderRow key={m.rider_id!} handle={m.handle!} avatar={m.avatar_url} onClick={() => nav(`/r/${m.handle}`)}>
              <button className="btn" style={{ minHeight: 40 }} disabled={act.isPending} onClick={() => run({ action: 'deny', orgId: id, riderId: m.rider_id! })}>No</button>
              <button className="btn ink" style={{ minHeight: 40 }} disabled={act.isPending} onClick={() => run({ action: 'approve', orgId: id, riderId: m.rider_id! })}>Let in</button>
            </RiderRow>
          ))}
          {invited.length > 0 && <span className="small muted">Invited, waiting: {invited.map((m) => `@${m.handle}`).join(', ')}</span>}
        </section>
      )}

      {isOwner && (
        <section className="stack" aria-label="Crew spots">
          <div className="row" style={{ justifyContent: 'space-between' }}>
            <h2 className="label">Crew spots</h2>
            <Link to={`/me/spots?crew=${id}`} className="small">+ Add</Link>
          </div>
          <span className="small muted" style={{ margin: '0 4px' }}>You manage these and the permission on file. Open one to pick which members may host there.</span>
          {(spots.data ?? []).filter((s) => s.owner_org_id === id).map((s) => <SpotRow key={s.spot_id!} s={s} />)}
        </section>
      )}

      <section aria-label="Members">
        <h2 className="label">Members</h2>
        {!roster.isLoading && members.length === 0 && <p className="small muted">{o.my_role ? 'Just you so far.' : 'The roster is members only.'}</p>}
        {members.map((m) => (
          <div key={m.rider_id!}>
            <RiderRow handle={m.handle!} avatar={m.avatar_url} sub={m.title ?? undefined}
              onClick={() => (o.i_am_admin && m.role !== 'owner' ? setOpen(open === m.rider_id ? null : m.rider_id) : nav(`/r/${m.handle}`))}>
              {m.role !== 'member' && <span className={`badge ${m.role === 'owner' ? 'ok' : ''}`}>{m.role}</span>}
            </RiderRow>
            {open === m.rider_id && (
              <div className="badges" style={{ padding: '8px 0 12px' }}>
                <Link to={`/r/${m.handle}`} className="btn" style={{ minHeight: 40 }}>Profile</Link>
                {isOwner && m.role === 'member' && <button className="btn" style={{ minHeight: 40 }} onClick={() => run({ action: 'role', orgId: id, riderId: m.rider_id!, role: 'admin' })}>Make admin</button>}
                {isOwner && m.role === 'admin' && <button className="btn" style={{ minHeight: 40 }} onClick={() => run({ action: 'role', orgId: id, riderId: m.rider_id!, role: 'member' })}>Make member</button>}
                {isOwner && <button className="btn" style={{ minHeight: 40 }} onClick={() => { if (confirm(`Hand ownership to @${m.handle}? You'll become an admin.`)) run({ action: 'role', orgId: id, riderId: m.rider_id!, role: 'owner' }) }}>Hand over ownership</button>}
                {(isOwner || m.role === 'member') && <button className="btn" style={{ minHeight: 40 }} onClick={() => run({ action: 'remove', orgId: id, riderId: m.rider_id! }, () => setOpen(null))}>Remove</button>}
                {(isOwner || m.role === 'member') && <button className="btn" style={{ minHeight: 40, color: 'var(--stop)' }} onClick={() => { if (confirm(`Ban @${m.handle}? They won't be able to see or rejoin the crew.`)) run({ action: 'ban', orgId: id, riderId: m.rider_id! }, () => setOpen(null)) }}>Ban</button>}
              </div>
            )}
          </div>
        ))}
      </section>
      <TrackRecord orgId={id} who={o.name ?? 'this crew'} />
      {!o.i_am_admin && <ReportButton kind="org" id={id} what="this crew" />}
    </main>
  )
}
