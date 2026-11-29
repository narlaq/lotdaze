// Invite box on an event page. Shown to the host side always, and to going guests only on PUBLIC
// events — the database enforces the same rule (fn_invite_to_event), this just hides what won't work.
// Invite by exact handle (no fuzzy search here: you invite people you already know), or a whole crew you admin.
import { useState } from 'react'
import { useEventInvites, useInvite, useMyOrgs, useRevokeInvite } from '../lib/api'
import { errText } from '../lib/format'

export function Invites({ eventId, isHost, visibility, startOpen }: {
  eventId: string; isHost: boolean; visibility: string | null; startOpen?: boolean
}) {
  const [open, setOpen] = useState(!!startOpen)
  const [handle, setHandle] = useState('')
  const invites = useEventInvites(eventId, open && isHost)
  const invite = useInvite()
  const revoke = useRevokeInvite()
  const orgs = useMyOrgs()
  const adminOrgs = (orgs.data ?? []).filter((o) => o.membership_status === 'active' && (o.role === 'owner' || o.role === 'admin'))
  const invitedOrgIds = new Set((invites.data ?? []).map((i) => i.invited_org_id).filter(Boolean))

  const addRider = () => {
    if (!handle.trim()) return
    invite.mutate({ eventId, handle }, { onSuccess: () => setHandle('') })
  }

  const blurb = visibility === 'invite_only'
    ? 'Invite only: nobody sees this event until you add them here.'
    : isHost ? 'Add people outside your chosen circle.' : 'You’re going, so you can bring people to this public event.'

  if (!open) return (
    <button className="btn block" onClick={() => setOpen(true)}>Invite riders{isHost && adminOrgs.length ? ' or a crew' : ''}</button>
  )

  return (
    <section className="card stack" aria-label="Invites">
      <div className="row" style={{ justifyContent: 'space-between' }}>
        <b>Invites</b>
        <button className="link-btn small" onClick={() => setOpen(false)}>Close</button>
      </div>
      <span className="small muted">{blurb}</span>

      <form className="row" onSubmit={(e) => { e.preventDefault(); addRider() }}>
        <input className="input grow" value={handle} onChange={(e) => setHandle(e.target.value)}
          placeholder="@handle (exact)" autoCapitalize="none" autoCorrect="off" spellCheck={false} aria-label="Rider handle" />
        <button className="btn ink" type="submit" disabled={!handle.trim() || invite.isPending}>Invite</button>
      </form>

      {adminOrgs.length > 0 && (
        <div className="badges" aria-label="Invite a crew you run">
          {adminOrgs.map((o) => (
            <button key={o.org_id!} type="button" className="btn" style={{ minHeight: 40, fontSize: 14 }}
              disabled={invitedOrgIds.has(o.org_id!) || invite.isPending}
              onClick={() => invite.mutate({ eventId, orgId: o.org_id! })}>
              {invitedOrgIds.has(o.org_id!) ? `✓ ${o.name}` : `+ Whole crew: ${o.name}`}
            </button>
          ))}
        </div>
      )}

      {invite.error && <p className="error" role="alert" style={{ margin: 0 }}>{errText(invite.error)}</p>}
      {revoke.error && <p className="error" role="alert" style={{ margin: 0 }}>{errText(revoke.error)}</p>}

      {isHost && (invites.data ?? []).map((i) => (
        <div key={i.event_invite_id} className="row" style={{ padding: '6px 0', borderTop: '1px solid var(--line)' }}>
          <span className="badge">{i.kind === 'crew' ? 'Crew' : 'Rider'}</span>
          <b className="grow">{i.kind === 'rider' ? `@${i.label}` : i.label}</b>
          <button className="link-btn small" disabled={revoke.isPending}
            onClick={() => revoke.mutate({ eventId, inviteId: i.event_invite_id })}>Remove</button>
        </div>
      ))}
      {isHost && invites.data?.length === 0 && <span className="small muted">No one invited yet.</span>}
    </section>
  )
}
