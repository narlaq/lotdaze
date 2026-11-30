// My spots: the lots I've saved, my crews' spots (as crew owner), spots a crew owner lets me host at,
// and spots shared with me or a crew I run. Each shows its lot-permission status today.
// Add a spot here (or "Save this spot" when hosting); records, sharing and hosts live on the spot's page.
import { useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { EmptyState, Title } from '../components/Street'
import { useMyOrgs, useMySpots, useSaveSpot, type MySpot } from '../lib/api'
import { errText } from '../lib/format'
import { SPOT_KINDS, daysUntil, permissionBadge, spotKindLabel } from '../lib/permission'

export function SpotRow({ s }: { s: MySpot }) {
  const b = permissionBadge(s.permission_status)
  const left = s.expires_on ? daysUntil(s.expires_on) : null
  return (
    <Link to={`/spots/${s.spot_id}`} className="card row" style={{ textDecoration: 'none', opacity: s.archived_at ? 0.6 : 1 }}>
      <div className="grow">
        <b>{s.name}</b>
        <div className="small muted">
          {spotKindLabel(s.spot_kind)}
          {s.owner_org_name ? ` · ${s.owner_org_name}` : !s.i_manage && s.owner_handle ? ` · from @${s.owner_handle}` : ''}
          {s.archived_at ? ' · archived' : ''}
        </div>
        <div className="badges" style={{ marginTop: 4 }}>
          {b && <span className={`badge ${b.cls}`}>{b.short}</span>}
          {left !== null && left >= 0 && left <= 14 && <span className="badge warn">ends in {left} {left === 1 ? 'day' : 'days'}</span>}
        </div>
      </div>
      <span aria-hidden>›</span>
    </Link>
  )
}

export function MySpots() {
  const nav = useNavigate()
  const [params] = useSearchParams()
  const spots = useMySpots()
  const orgs = useMyOrgs()
  const save = useSaveSpot()
  const ownedCrews = (orgs.data ?? []).filter((o) => o.membership_status === 'active' && o.role === 'owner')
  const [f, setF] = useState({ name: '', kind: 'lot', address: '', crew: params.get('crew') ?? '' })
  const [adding, setAdding] = useState(!!params.get('crew'))

  const all = spots.data ?? []
  const mine = all.filter((s) => s.i_manage && !s.owner_org_id)
  const crew = all.filter((s) => s.i_manage && s.owner_org_id)
  const others = all.filter((s) => !s.i_manage)

  const add = () => save.mutate({ name: f.name.trim(), kind: f.kind, address: f.address.trim(), ownerOrgId: f.crew || undefined },
    { onSuccess: (s) => nav(`/spots/${s.spot_id}`) })

  return (
    <main className="page no-tabs">
      <Link to="/me" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />Me</Link>
      <Title size="lg">My spots</Title>
      <p className="small muted" style={{ margin: 0 }}>
        Save the lots you ride and keep the owner’s OK on file. Events at a saved spot show a permission badge:
        <b> Lot permission</b> for written OK, a permit or a rental; the weaker <b>Verbal OK</b> for a spoken yes.
        Owner names and phone numbers stay with you — people you share a spot with see the status, never the contact.
      </p>

      {!adding
        ? <button className="btn ink block" onClick={() => setAdding(true)}>Add a spot</button>
        : (
          <section className="card stack" aria-label="Add a spot">
            <input className="input" value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} placeholder="Name (Old Kmart lot)" maxLength={120} />
            <select className="input" value={f.kind} onChange={(e) => setF({ ...f, kind: e.target.value })} aria-label="Kind of spot">
              {SPOT_KINDS.map((k) => <option key={k} value={k}>{spotKindLabel(k)}</option>)}
            </select>
            <input className="input" value={f.address} onChange={(e) => setF({ ...f, address: e.target.value })} placeholder="Address (optional)" />
            {ownedCrews.length > 0 && (
              <select className="input" value={f.crew} onChange={(e) => setF({ ...f, crew: e.target.value })} aria-label="Whose spot">
                <option value="">Mine</option>
                {ownedCrews.map((o) => <option key={o.org_id!} value={o.org_id!}>{o.name} (crew spot)</option>)}
              </select>
            )}
            {save.error && <p className="error" role="alert">{errText(save.error)}</p>}
            <div className="row">
              <button className="btn grow" onClick={() => setAdding(false)}>Cancel</button>
              <button className="btn paint grow" disabled={f.name.trim().length < 2 || save.isPending} onClick={add}>Save spot</button>
            </div>
          </section>
        )}

      {spots.isLoading && <p className="muted">Loading…</p>}
      {!spots.isLoading && all.length === 0 && (
        <EmptyState scrawl="no lots" title="No saved spots yet">
          <p className="muted small">Add one here, or tick “Save this spot” when you host.</p>
        </EmptyState>
      )}
      {mine.length > 0 && <h2 className="label">Yours</h2>}
      {mine.map((s) => <SpotRow key={s.spot_id!} s={s} />)}
      {crew.length > 0 && <h2 className="label">Your crews’ spots</h2>}
      {crew.map((s) => <SpotRow key={s.spot_id!} s={s} />)}
      {others.length > 0 && <h2 className="label">You can host at</h2>}
      {others.map((s) => <SpotRow key={s.spot_id!} s={s} />)}
    </main>
  )
}
