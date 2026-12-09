// One saved spot. The manager (the rider who saved it, or the crew owner for a crew spot) keeps its
// permission records, shares it, picks crew hosts and archives it. Anyone it's shared with sees the
// status and can give it back. Every action is a database function (022_lot_permissions.sql).
import { useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { AddressSearch } from '../components/AddressSearch'
import { TwoTap } from '../components/Pbs'
import { BackIcon } from '../components/Icons'
import { EmptyState, Title } from '../components/Street'
import { useAdminDeleteSpot, useMyStaff, useOrgRoster, useSaveSpot, useSpot, useSpotAction, type PermissionInput, type SpotPermission } from '../lib/api'
import { errText } from '../lib/format'
import { PERMISSION_TYPES, SPOT_KINDS, daysUntil, permissionBadge, permissionTypeLabel, spotKindLabel } from '../lib/permission'

const today = () => new Date().toLocaleDateString('en-CA')        // YYYY-MM-DD, local

export function SpotPage() {
  const { id = '' } = useParams()
  const q = useSpot(id)
  const act = useSpotAction()
  const [editing, setEditing] = useState(false)
  const [adding, setAdding] = useState(false)
  const [editRec, setEditRec] = useState<string | null>(null)
  const [share, setShare] = useState('')

  const back = <Link to="/me/spots" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />My spots</Link>
  if (q.isLoading) return <main className="page no-tabs">{back}<p className="muted">Loading…</p></main>
  if (!q.data) return (
    <main className="page no-tabs">{back}
      <EmptyState scrawl="gone" title="Spot not found"><p className="muted small">It may have been unshared or deleted.</p></EmptyState>
    </main>
  )
  const { spot: s, records, access } = q.data
  const b = permissionBadge(s.permission_status)
  const shared = access.filter((a) => a.access_kind === 'shared')
  const hosts = access.filter((a) => a.access_kind === 'crew_host')
  const run = (a: Parameters<typeof act.mutate>[0], done?: () => void) => act.mutate(a, { onSuccess: () => done?.() })

  const doShare = () => {
    const v = share.trim()
    if (!v) return
    // "@handle" or a plain handle → a rider; "/c/slug" or "crew:slug" → a crew.
    const crew = v.match(/(?:\/c\/|^crew:)([a-z0-9-]+)/i)
    run(crew ? { action: 'share_crew', spotId: id, slug: crew[1] } : { action: 'share_rider', spotId: id, handle: v }, () => setShare(''))
  }

  return (
    <main className="page no-tabs">
      {back}
      <div>
        <Title size="lg">{s.name}</Title>
        <p className="small" style={{ margin: '6px 0 0' }}>
          <span className="badge">{spotKindLabel(s.spot_kind)}</span>{' '}
          <span className="muted">
            {s.owner_org_name ? <>Crew spot · <Link to={`/c/${s.owner_org_slug}`}>{s.owner_org_name}</Link></> : s.i_manage ? 'Yours' : `Shared by @${s.owner_handle ?? 'someone'}`}
            {s.archived_at ? ' · archived' : ''}
          </span>
        </p>
      </div>
      {(s.address || s.notes) && (
        <section className="card stack">
          {s.address && <span>{s.address}</span>}
          {s.notes && <span className="small muted" style={{ whiteSpace: 'pre-wrap' }}>{s.notes}</span>}
        </section>
      )}

      <section className="card stack" aria-label="Lot permission today">
        <b>Lot permission today</b>
        {b && <span><span className={`badge ${b.cls}`}>{b.short}</span></span>}
        {s.permission_type && (
          <span className="small">
            {permissionTypeLabel(s.permission_type)} · since {s.granted_on}{s.expires_on ? ` · through ${s.expires_on}` : ' · no end date'}
          </span>
        )}
        {s.scope_notes && <span className="small muted">{s.scope_notes}</span>}
        {s.permission_status === 'confirmed_verbal' && (
          <span className="small muted">A verbal OK counts, but it can be pulled quickly. Get it in writing when you can.</span>
        )}
        {!s.i_manage && <span className="tiny muted">The owner’s name and number stay with whoever manages this spot.</span>}
      </section>

      {act.error && <p className="error" role="alert">{errText(act.error)}</p>}

      {!s.i_manage && access.map((a) => (
        <button key={a.spot_access_id!} className="btn" disabled={act.isPending}
          onClick={() => { if (confirm('Give this spot back? You won’t be able to pick it for events anymore.')) run({ action: 'remove_access', accessId: a.spot_access_id! }) }}>
          {a.org_name ? `Give it back for ${a.org_name}` : a.access_kind === 'crew_host' ? 'Stop hosting here' : 'Give it back'}
        </button>
      ))}

      {s.i_manage && (
        <>
          <section className="stack" aria-label="Permission records">
            <div className="row" style={{ justifyContent: 'space-between' }}>
              <h2 className="label">Permission on file</h2>
              {!adding && <button className="link-btn small" onClick={() => setAdding(true)}>+ Add</button>}
            </div>
            <p className="tiny muted" style={{ margin: 0 }}>
              Only you{s.owner_org_id ? ' (the crew owner)' : ''} can see these. Edit a record when the owner renews or you get proof;
              revoke it if they take it back. Every change is logged.
            </p>
            {adding && (
              <RecordForm busy={act.isPending} onCancel={() => setAdding(false)}
                onSave={(p) => run({ action: 'record', spotId: id, p }, () => setAdding(false))} />
            )}
            {records.length === 0 && !adding && <p className="small muted">Nothing yet. Events here show “No lot permission on file”.</p>}
            {records.map((r) => editRec === r.spot_permission_id
              ? <RecordForm key={r.spot_permission_id} initial={r} busy={act.isPending} onCancel={() => setEditRec(null)}
                  onSave={(p) => run({ action: 'edit_record', permissionId: r.spot_permission_id, changes: changesFrom(r, p) }, () => setEditRec(null))} />
              : <RecordCard key={r.spot_permission_id} r={r} busy={act.isPending} onEdit={() => setEditRec(r.spot_permission_id)}
                  onRevoke={() => {
                    const why = prompt('Revoke this permission? It stays on file as revoked. Reason (optional):')
                    if (why !== null) run({ action: 'revoke', permissionId: r.spot_permission_id, reason: why })
                  }} />)}
          </section>

          <section className="card stack" aria-label="Sharing">
            <b>Share this spot</b>
            <span className="small muted">
              A rider you share with can pick it for their events; a crew’s admins can, for the crew’s events.
              They see the spot and its permission status — not the owner’s contact.
            </span>
            <form className="row" onSubmit={(e) => { e.preventDefault(); doShare() }}>
              <input className="input grow" value={share} onChange={(e) => setShare(e.target.value)} placeholder="@handle or /c/crew-link"
                autoCapitalize="none" autoCorrect="off" spellCheck={false} aria-label="Share with" />
              <button className="btn ink" type="submit" disabled={!share.trim() || act.isPending}>Share</button>
            </form>
            {shared.map((a) => (
              <div key={a.spot_access_id!} className="row small">
                <span className="grow">{a.org_name ? <>Crew <b>{a.org_name}</b></> : <b>@{a.rider_handle ?? 'rider'}</b>}{a.note ? <span className="muted"> · {a.note}</span> : null}</span>
                <button className="link-btn small" disabled={act.isPending} onClick={() => run({ action: 'remove_access', accessId: a.spot_access_id! })}>Unshare</button>
              </div>
            ))}
          </section>

          {s.owner_org_id && <CrewHosts spotId={id} orgId={s.owner_org_id} hosts={hosts.map((h) => h.rider_id!)} busy={act.isPending}
            onSet={(riderId, allowed) => run({ action: 'host', spotId: id, riderId, allowed })} />}

          {editing ? <EditSpot spotId={id} s={s} onDone={() => setEditing(false)} />
            : <button className="btn" onClick={() => setEditing(true)}>Edit name, address, notes</button>}
          <button className="btn" disabled={act.isPending}
            onClick={() => run({ action: s.archived_at ? 'unarchive' : 'archive', spotId: id })}>
            {s.archived_at ? 'Bring it back' : 'Archive (hide from pickers, keep the history)'}
          </button>
          <p className="tiny muted" style={{ margin: 0 }}>Deleting a spot or a record outright is for platform admins (mistakes, abuse) — archive or revoke instead.</p>
        </>
      )}
      <AdminSpotTools spotId={id} records={records} />
    </main>
  )
}

function RecordCard({ r, busy, onEdit, onRevoke }: { r: SpotPermission; busy: boolean; onEdit: () => void; onRevoke: () => void }) {
  const left = r.expires_on ? daysUntil(r.expires_on) : null
  const state = r.revoked_at ? 'Revoked' : left !== null && left < 0 ? 'Expired' : r.granted_on > today() ? 'Starts later' : 'Live'
  return (
    <div className="card stack" style={{ opacity: state === 'Live' ? 1 : 0.65 }}>
      <div className="row">
        <b className="grow">{permissionTypeLabel(r.permission_type)}</b>
        <span className={`badge ${state === 'Live' ? (r.permission_type.endsWith('_verbal') ? 'warn' : 'ok') : ''}`}>{state}</span>
      </div>
      <span className="small">{r.granted_on}{r.expires_on ? ` → ${r.expires_on}` : ' → no end date'}
        {state === 'Live' && left !== null && left <= 14 ? ` (${left} ${left === 1 ? 'day' : 'days'} left)` : ''}</span>
      {(r.granted_by_name || r.granted_by_contact) && <span className="small muted">From {[r.granted_by_name, r.granted_by_contact].filter(Boolean).join(' · ')}</span>}
      {r.scope_notes && <span className="small muted">{r.scope_notes}</span>}
      {r.document_url && <a className="small" href={r.document_url} target="_blank" rel="noopener noreferrer">Proof</a>}
      {r.revoked_at && <span className="small muted">Revoked {r.revoked_at.slice(0, 10)}{r.revoked_reason ? ` — ${r.revoked_reason}` : ''}</span>}
      {!r.revoked_at && (
        <div className="row">
          <button className="btn grow" style={{ minHeight: 40 }} disabled={busy} onClick={onEdit}>Edit / renew</button>
          <button className="btn grow" style={{ minHeight: 40 }} disabled={busy} onClick={onRevoke}>Revoke</button>
        </div>
      )}
    </div>
  )
}

/** Only the fields that changed, for fn_update_spot_permission. */
function changesFrom(r: SpotPermission, p: PermissionInput) {
  const ch: Record<string, unknown> = {}
  const diff = (k: string, before: unknown, after: unknown) => { if ((before ?? null) !== ((after === '' ? null : after) ?? null)) ch[k] = after || null }
  diff('permission_type', r.permission_type, p.type)
  diff('granted_on', r.granted_on, p.grantedOn)
  diff('expires_on', r.expires_on, p.expiresOn)
  diff('granted_by_name', r.granted_by_name, p.grantedByName)
  diff('granted_by_contact', r.granted_by_contact, p.grantedByContact)
  diff('scope_notes', r.scope_notes, p.scopeNotes)
  diff('document_url', r.document_url, p.documentUrl)
  return ch
}

function RecordForm({ initial, busy, onSave, onCancel }: {
  initial?: SpotPermission; busy: boolean; onSave: (p: PermissionInput) => void; onCancel: () => void
}) {
  const [p, setP] = useState<PermissionInput>({
    type: initial?.permission_type ?? 'owner_written', grantedOn: initial?.granted_on ?? today(), expiresOn: initial?.expires_on ?? '',
    grantedByName: initial?.granted_by_name ?? '', grantedByContact: initial?.granted_by_contact ?? '',
    scopeNotes: initial?.scope_notes ?? '', documentUrl: initial?.document_url ?? ''
  })
  const set = (k: keyof PermissionInput) => (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement>) => setP({ ...p, [k]: e.target.value })
  const verbal = PERMISSION_TYPES.find((t) => t.v === p.type)?.verbal
  return (
    <div className="card stack">
      <label className="field"><span className="small muted">What kind of OK</span>
        <select className="input" value={p.type} onChange={set('type')}>
          {PERMISSION_TYPES.map((t) => <option key={t.v} value={t.v}>{t.label}</option>)}
        </select></label>
      {verbal && <span className="tiny muted">Shows as the weaker “Verbal OK” badge.</span>}
      <div className="row">
        <label className="field grow"><span className="small muted">From</span><input className="input" type="date" value={p.grantedOn} onChange={set('grantedOn')} /></label>
        <label className="field grow"><span className="small muted">Until (optional)</span><input className="input" type="date" value={p.expiresOn ?? ''} onChange={set('expiresOn')} /></label>
      </div>
      <input className="input" value={p.grantedByName} onChange={set('grantedByName')} placeholder="Who said yes (Dave, property manager)" />
      <input className="input" value={p.grantedByContact} onChange={set('grantedByContact')} placeholder="Their phone or email (only you see it)" />
      <input className="input" value={p.scopeNotes} onChange={set('scopeNotes')} placeholder="What’s allowed (Sundays 10–4, gone by dark)" />
      <input className="input" value={p.documentUrl} onChange={set('documentUrl')} placeholder="Link to proof (optional)" inputMode="url" />
      <span className="tiny muted">You get a reminder 14 and 3 days before it runs out.</span>
      <div className="row">
        <button className="btn grow" onClick={onCancel}>Cancel</button>
        <button className="btn paint grow" disabled={busy || !p.grantedOn || (!!p.expiresOn && p.expiresOn < p.grantedOn!)} onClick={() => onSave(p)}>Save</button>
      </div>
    </div>
  )
}

function CrewHosts({ spotId, orgId, hosts, busy, onSet }: {
  spotId: string; orgId: string; hosts: string[]; busy: boolean; onSet: (riderId: string, allowed: boolean) => void
}) {
  const roster = useOrgRoster(orgId)
  const members = (roster.data ?? []).filter((m) => m.status === 'active' && m.role !== 'owner')
  return (
    <section className="card stack" aria-label="Who can host here">
      <b>Who can host here</b>
      <span className="small muted">You (the crew owner) always can. Tick the members who may host events at this spot.</span>
      {members.length === 0 && <span className="small muted">No other members yet.</span>}
      {members.map((m) => (
        <label key={`${spotId}-${m.rider_id}`} className="check">
          <input type="checkbox" checked={hosts.includes(m.rider_id!)} disabled={busy} onChange={(e) => onSet(m.rider_id!, e.target.checked)} />
          <span>@{m.handle}{m.role === 'admin' ? <span className="muted"> · admin</span> : null}</span>
        </label>
      ))}
    </section>
  )
}

function EditSpot({ spotId, s, onDone }: {
  spotId: string
  s: { name: string | null; spot_kind: string | null; address: string | null; notes: string | null; latitude: number | null; longitude: number | null; owner_org_id: string | null }
  onDone: () => void
}) {
  const save = useSaveSpot()
  const [f, setF] = useState({ name: s.name ?? '', kind: s.spot_kind ?? 'lot', address: s.address ?? '', notes: s.notes ?? '',
    pin: s.latitude != null && s.longitude != null ? { lat: Number(s.latitude), lng: Number(s.longitude) } : null as { lat: number; lng: number } | null })
  const [locErr, setLocErr] = useState<string | null>(null)
  const [pinFromSearch, setPinFromSearch] = useState(false)
  const pinHere = () => navigator.geolocation.getCurrentPosition(
    (p) => setF((cur) => ({ ...cur, pin: { lat: +p.coords.latitude.toFixed(5), lng: +p.coords.longitude.toFixed(5) } })),
    () => setLocErr('Could not get your location.'), { enableHighAccuracy: true, timeout: 15000 })
  return (
    <section className="card stack" aria-label="Edit spot">
      <input className="input" value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} placeholder="Name" maxLength={120} />
      <select className="input" value={f.kind} onChange={(e) => setF({ ...f, kind: e.target.value })} aria-label="Kind of spot">
        {SPOT_KINDS.map((k) => <option key={k} value={k}>{spotKindLabel(k)}</option>)}
      </select>
      <AddressSearch value={f.address} placeholder="Address" near={f.pin}
        onChange={(address) => { setF({ ...f, address, pin: pinFromSearch ? null : f.pin }); setPinFromSearch(false) }}
        onPick={(p) => { setPinFromSearch(true); setF({ ...f, address: p.address, pin: { lat: +p.lat.toFixed(5), lng: +p.lng.toFixed(5) } }) }} />
      <input className="input" value={f.notes} onChange={(e) => setF({ ...f, notes: e.target.value })} placeholder="Private notes (gate code, where to park) — not copied to events" />
      <div className="row">
        <button type="button" className="btn grow" onClick={pinHere}>{f.pin ? `Pinned: ${f.pin.lat}, ${f.pin.lng}` : 'I’m here — pin it'}</button>
        {f.pin && <button type="button" className="link-btn small" onClick={() => setF({ ...f, pin: null })}>Clear pin</button>}
      </div>
      {locErr && <p className="error">{locErr}</p>}
      {save.error && <p className="error" role="alert">{errText(save.error)}</p>}
      <span className="tiny muted">Events already linked to this spot keep the place they were posted with.</span>
      <div className="row">
        <button className="btn grow" onClick={onDone}>Cancel</button>
        <button className="btn paint grow" disabled={save.isPending || f.name.trim().length < 2}
          onClick={() => save.mutate({ spotId, name: f.name.trim(), kind: f.kind, address: f.address.trim(), notes: f.notes.trim(),
            lat: f.pin?.lat ?? null, lng: f.pin?.lng ?? null }, { onSuccess: onDone })}>Save</button>
      </div>
    </section>
  )
}

/** Platform admins only: delete a spot or one permission record outright (mistakes, abuse). Logged with the reason. */
function AdminSpotTools({ spotId, records }: { spotId: string; records: SpotPermission[] }) {
  const staff = useMyStaff().data
  const del = useAdminDeleteSpot()
  const nav = useNavigate()
  const [why, setWhy] = useState('')
  if (!staff?.platform.includes('app_admin')) return null
  return (
    <section className="card stack" aria-label="Admin" style={{ borderStyle: 'dashed', borderColor: 'var(--stop)' }}>
      <b>Admin: delete</b>
      <span className="small muted">For mistakes and abuse only. It’s gone for everyone, events lose the link, and the reason is logged.</span>
      <input className="input" value={why} onChange={(e) => setWhy(e.target.value)} placeholder="Reason (required, e.g. report id)" aria-label="Reason" />
      {records.map((r) => (
        <button key={r.spot_permission_id} className="btn sm" disabled={!why.trim() || del.isPending}
          onClick={() => del.mutate({ permissionId: r.spot_permission_id, reason: why.trim() })}>
          Delete record: {permissionTypeLabel(r.permission_type)}{r.granted_on ? ` (${r.granted_on})` : ''}</button>
      ))}
      <TwoTap className="btn stop" label="Delete this spot" armed="Tap again: delete for everyone" disabled={!why.trim() || del.isPending}
        onConfirm={() => del.mutate({ spotId, reason: why.trim() }, { onSuccess: () => nav('/me/spots', { replace: true }) })} />
      {del.error && <p className="error" role="alert">{errText(del.error)}</p>}
    </section>
  )
}
