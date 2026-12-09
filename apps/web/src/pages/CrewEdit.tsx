// Edit a crew / club / org (admins). Saves straight to the org row — the database's row rule
// (p_org_update) only lets admins change it, and only these columns.
import { useEffect, useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { Choices } from '../components/Choices'
import { BackIcon } from '../components/Icons'
import { PlacePicker } from '../components/PlacePicker'
import { Title } from '../components/Street'
import { useOrg, useOrgAction, useUpdateOrg, type OrgPatch, useOrgStatsSharing, useSetOrgStatsSharing } from '../lib/api'
import { errText } from '../lib/format'
import { JOIN_POLICIES, ORG_TYPES, type OrgType } from '../lib/orgTypes'

export function CrewEdit() {
  const { slug = '' } = useParams()
  const nav = useNavigate()
  const org = useOrg(slug)
  const save = useUpdateOrg()
  const act = useOrgAction()
  const o = org.data
  const [f, setF] = useState<OrgPatch | null>(null)
  const [closing, setClosing] = useState(false)
  useEffect(() => {
    if (o && !f) setF({ name: o.name ?? '', org_type: o.org_type ?? 'crew', bio: o.bio ?? '', home_area: o.home_area,
                        join_policy: o.join_policy ?? 'request', is_listed: !!o.is_listed, roster_public: !!o.roster_public })
  }, [o, f])

  if (org.isLoading || (o && !f)) return <main className="page no-tabs"><p className="muted">Loading…</p></main>
  if (!o || !o.i_am_admin || !f) return <main className="page no-tabs"><p className="error">Only crew admins can edit this.</p></main>

  const submit = () => save.mutate({ orgId: o.org_id!, patch: { ...f, name: f.name?.trim(), bio: f.bio?.trim() || null } },
    { onSuccess: () => nav(`/c/${slug}`, { replace: true }) })

  return (
    <main className="page no-tabs">
      <Link to={`/c/${slug}`} className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />{o.name}</Link>
      <Title size="lg">Edit crew</Title>

      <label className="field"><span className="label" style={{ margin: 0 }}>Name</span>
        <input className="input" value={f.name ?? ''} maxLength={60} onChange={(e) => setF({ ...f, name: e.target.value })} /></label>
      <Choices label="What it is" value={(f.org_type ?? 'crew') as OrgType} options={ORG_TYPES} onChange={(v) => setF({ ...f, org_type: v })} />
      <label className="field"><span className="label" style={{ margin: 0 }}>About</span>
        <textarea className="input" value={f.bio ?? ''} maxLength={1000} onChange={(e) => setF({ ...f, bio: e.target.value })}
          placeholder="Who you are, what you ride, how you run things" /></label>
      <div className="card stack">
        <b>Home area</b>
        <span>{f.home_area ?? <span className="muted">Not set</span>}</span>
        <PlacePicker label="Change town" onPick={(p) => setF({ ...f, home_area: p.label })} />
      </div>
      <Choices label="Joining" value={f.join_policy ?? 'request'} options={JOIN_POLICIES} onChange={(v) => setF({ ...f, join_policy: v })} />

      <section className="card stack">
        <label className="row"><span className="grow"><b>Listed</b>
          <span className="tiny muted" style={{ display: 'block' }}>Riders can find the crew page. Unlisted crews only show to members — and never on anyone’s profile.</span></span>
          <input type="checkbox" checked={!!f.is_listed} style={{ width: 24, height: 24, accentColor: 'var(--ink)' }} onChange={(e) => setF({ ...f, is_listed: e.target.checked })} /></label>
        <label className="row"><span className="grow"><b>Open roster</b>
          <span className="tiny muted" style={{ display: 'block' }}>Non-members can see who’s in it. Off: members only.</span></span>
          <input type="checkbox" checked={!!f.roster_public} style={{ width: 24, height: 24, accentColor: 'var(--ink)' }} onChange={(e) => setF({ ...f, roster_public: e.target.checked })} /></label>
      </section>

      {save.error && <p className="error" role="alert">{errText(save.error)}</p>}
      <button className="btn paint block" disabled={save.isPending || (f.name ?? '').trim().length < 3} onClick={submit}>Save</button>

      <CrewStatsSharing orgId={o.org_id!} />

      {o.my_role === 'owner' && (
        <section className="stack" style={{ marginTop: 12 }}>
          {!closing
            ? <button className="link-btn" style={{ color: 'var(--stop)', alignSelf: 'flex-start' }} onClick={() => setClosing(true)}>Close this crew…</button>
            : <div className="card stack" style={{ borderColor: 'var(--stop)' }}>
                <b>Close {o.name}?</b>
                <span className="small muted">It disappears from pages, search and event pickers. Past events stay. This can’t be undone in the app.</span>
                <div className="row">
                  <button className="btn grow" onClick={() => setClosing(false)}>Keep it</button>
                  <button className="btn grow" style={{ background: 'var(--stop)', color: 'var(--onfill)', border: 0 }} disabled={act.isPending}
                    onClick={() => act.mutate({ action: 'close', orgId: o.org_id! }, { onSuccess: () => nav('/people?tab=crews', { replace: true }) })}>Close crew</button>
                </div>
                {act.error && <p className="error" style={{ margin: 0 }}>{errText(act.error)}</p>}
              </div>}
        </section>
      )}
    </main>
  )
}

/** Count the crew's events in the public proving-ground totals (headcounts only). Saves on tap (fn_set_org_stats_sharing). */
function CrewStatsSharing({ orgId }: { orgId: string }) {
  const share = useOrgStatsSharing(orgId)
  const set = useSetOrgStatsSharing()
  return (
    <section className="card row">
      <span className="grow"><b>Count crew events in public totals</b>
        <span className="tiny muted" style={{ display: 'block' }}>Headcounts and how events went — never names or spots. Helps make the case for lot days.
          Saves as soon as you tap.</span>
        {set.error && <span className="tiny error" style={{ display: 'block' }}>{errText(set.error)}</span>}</span>
      <input type="checkbox" role="switch" aria-label="Count crew events in public totals" checked={share.data ?? true} disabled={share.isLoading || set.isPending}
        style={{ width: 24, height: 24, accentColor: 'var(--go)' }} onChange={(e) => set.mutate({ orgId, share: e.target.checked })} />
    </section>
  )
}
