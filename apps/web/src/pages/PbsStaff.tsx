// /pbs/staff — Proper BoltStack staff. Stampers get the queue (everything logged or witnessed that
// isn't stamped yet; tap one to record a witness or stamp it). PBS admins also get challenges to rule
// on, account moves waiting on an admin, and who's staff. Each list comes from a function that refuses
// anyone without the role (028), so this page can't show more than the database allows.
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { StageBadge, TwoTap } from '../components/Pbs'
import { EmptyState, Title } from '../components/Street'
import { WasherIcon, listNo } from '../components/Washer'
import { useMovesToDecide, usePbsChallenges, usePbsEarn, usePbsMe, usePbsStaffList, useStampQueue } from '../lib/api'
import { errText, fmtDate, fmtDateOnly, fmtDay } from '../lib/format'
import { LedgerCard } from './PbsCatalog'

type Tab = 'queue' | 'challenges' | 'moves' | 'staff'

export function PbsStaff() {
  const pbs = usePbsMe()
  const roles = pbs.data?.roles ?? []
  const admin = roles.includes('pbs_admin')
  const stamper = admin || roles.includes('stamper')
  const [tab, setTab] = useState<Tab>('queue')

  if (pbs.isLoading) return <main className="page no-tabs"><p className="muted">Loading…</p></main>
  if (!stamper) return (
    <main className="page no-tabs">
      <EmptyState scrawl="staff only" title="This is for Proper BoltStack staff"><p className="muted small">Nothing to see here.</p></EmptyState>
      <Link to="/me/boltstack" className="btn block">My BoltStack</Link>
    </main>
  )
  const tabs: [Tab, string][] = admin ? [['queue', 'Stamp'], ['challenges', 'Challenges'], ['moves', 'Moves'], ['staff', 'Staff']] : [['queue', 'Stamp']]
  return (
    <main className="page no-tabs">
      <Link to="/me/boltstack" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />BoltStack</Link>
      <Title size="lg">BoltStack staff</Title>
      {tabs.length > 1 && (
        <div className="seg" role="tablist">
          {tabs.map(([k, l]) => <button key={k} role="tab" aria-pressed={tab === k} aria-selected={tab === k} onClick={() => setTab(k)}>{l}</button>)}
        </div>
      )}
      {tab === 'queue' && <Queue />}
      {tab === 'challenges' && admin && <Challenges />}
      {tab === 'moves' && admin && <Moves />}
      {tab === 'staff' && admin && <Staff />}
      <Link to="/me/boltstack" className="small">Make a stack for someone at the lot (claim card) →</Link>
    </main>
  )
}

function Queue() {
  const q = useStampQueue(true)
  const rows = q.data ?? []
  const ready = rows.filter((r) => r.stage === 'witnessed')
  const waiting = rows.filter((r) => r.stage === 'logged')
  const row = (r: (typeof rows)[number]) => (
    <Link key={r.award_id} to={`/pbs/a/${r.award_id}`} className="card pbs-row">
      <WasherIcon color={r.vibe_color} size={34} />
      <span className="grow" style={{ minWidth: 0 }}>
        <span className="muted small">{listNo(r.accomplishment_number)}</span> <b>{r.accomplishment}</b>
        <span className="small muted" style={{ display: 'block' }}>{r.holder_name} ({r.holder_code}) · {fmtDateOnly(r.performed_on)}{r.area ? ` · ${r.area}` : ''}</span>
        <span className="tiny muted">{r.witness_count} of {r.witnesses_required} witnesses{r.is_mine ? ' · yours (someone else stamps it)' : ''}
          {Number(r.open_challenges) > 0 ? ' · challenged' : ''}</span>
      </span>
      <StageBadge stage={r.stage} />
    </Link>
  )
  return (
    <section className="stack">
      {q.isLoading && <p className="muted">Loading…</p>}
      {q.error && <p className="error">{errText(q.error)}</p>}
      <h2 className="label">Ready to stamp ({ready.length})</h2>
      {ready.length === 0 && <p className="small muted" style={{ margin: 0 }}>Nothing witnessed and waiting.</p>}
      {ready.map(row)}
      <h2 className="label">Waiting on witnesses ({waiting.length})</h2>
      {waiting.length === 0 && <p className="small muted" style={{ margin: 0 }}>None.</p>}
      {waiting.map(row)}
    </section>
  )
}

function Challenges() {
  const [all, setAll] = useState(false)
  const q = usePbsChallenges(true, !all)
  const earn = usePbsEarn()
  const [ruling, setRuling] = useState<Record<string, string>>({})
  return (
    <section className="stack">
      <label className="check"><input type="checkbox" checked={all} onChange={(e) => setAll(e.target.checked)} /><span>Show ones already ruled on</span></label>
      {q.isLoading && <p className="muted">Loading…</p>}
      {q.error && <p className="error">{errText(q.error)}</p>}
      {earn.error && <p className="error" role="alert">{errText(earn.error)}</p>}
      {(q.data ?? []).length === 0 && !q.isLoading && <p className="small muted" style={{ margin: 0 }}>No open challenges.</p>}
      {(q.data ?? []).map((c) => (
        <div key={c.challenge_id} className="card stack small">
          <div className="row" style={{ alignItems: 'baseline' }}>
            <span className="grow"><span className="muted">{listNo(c.accomplishment_number)}</span> <b>{c.accomplishment}</b> — {c.holder_name} ({c.holder_code})</span>
            <StageBadge stage={c.stage} />
          </div>
          <span className="muted">Raised by @{c.raised_by_handle} · {fmtDay(c.created_at)}{c.serial ? ` · washer ${c.serial}` : ''}</span>
          <div>“{c.reason}”</div>
          {c.evidence_url && <a href={c.evidence_url} target="_blank" rel="noreferrer noopener">Their proof</a>}
          <Link to={`/pbs/a/${c.award_id}`}>Open the award (witnesses, video, note)</Link>
          {c.status === 'open' ? (
            <>
              <textarea className="input" rows={2} maxLength={2000} value={ruling[c.challenge_id] ?? ''} placeholder="Your ruling — the holder and whoever raised it both see this"
                onChange={(e) => setRuling({ ...ruling, [c.challenge_id]: e.target.value })} aria-label="Ruling" />
              <div className="row">
                <button className="btn grow sm" disabled={!ruling[c.challenge_id]?.trim() || earn.isPending}
                  onClick={() => earn.mutate({ action: 'rule', challengeId: c.challenge_id, uphold: false, ruling: ruling[c.challenge_id].trim() })}>Dismiss</button>
                <TwoTap className="btn grow sm" label="Uphold — void it" armed="Tap again: void for good" disabled={!ruling[c.challenge_id]?.trim() || earn.isPending}
                  onConfirm={() => earn.mutate({ action: 'rule', challengeId: c.challenge_id, uphold: true, ruling: ruling[c.challenge_id].trim() })} />
              </div>
            </>
          ) : (
            <span><b>{c.status === 'upheld' ? 'Upheld (voided)' : 'Dismissed'}</b> by @{c.ruled_by_handle}{c.ruled_at ? ` · ${fmtDay(c.ruled_at)}` : ''}: {c.ruling}</span>
          )}
        </div>
      ))}
    </section>
  )
}

function Moves() {
  const q = useMovesToDecide(true)
  const earn = usePbsEarn()
  const [note, setNote] = useState<Record<string, string>>({})
  return (
    <section className="stack">
      <p className="small muted" style={{ margin: 0 }}>Someone asked to move a stack to their account and can’t get into the old one. Check with the witness
        in person before approving. Approving opens after the waiting period.</p>
      {q.isLoading && <p className="muted">Loading…</p>}
      {q.error && <p className="error">{errText(q.error)}</p>}
      {earn.error && <p className="error" role="alert">{errText(earn.error)}</p>}
      {(q.data ?? []).length === 0 && !q.isLoading && <p className="small muted" style={{ margin: 0 }}>No moves waiting.</p>}
      {(q.data ?? []).map((m) => (
        <div key={m.migration_id} className="card stack small">
          <b>{m.holder_name} ({m.holder_code})</b>
          <span>From @{m.from_handle ?? '—'} → to @{m.to_handle} · asked {fmtDay(m.requested_at)}</span>
          {m.witness_name && <span>Vouched for by <b>{m.witness_name}</b> ({m.witness_code}){m.witness_statement ? `: “${m.witness_statement}”` : ''}</span>}
          <span className="muted">{m.i_am_party ? 'You’re part of this move, so another admin decides it.'
            : m.can_approve ? 'Waiting period is over.' : `Can be approved from ${fmtDate(m.eligible_at)}.`}</span>
          {!m.i_am_party && <>
            <input className="input" value={note[m.migration_id] ?? ''} maxLength={500} placeholder="Note (how you checked)"
              onChange={(e) => setNote({ ...note, [m.migration_id]: e.target.value })} aria-label="Decision note" />
            <div className="row">
              <button className="btn grow sm" disabled={earn.isPending}
                onClick={() => earn.mutate({ action: 'decide_move', migrationId: m.migration_id, approve: false, note: note[m.migration_id]?.trim() ?? '' })}>Turn down</button>
              <TwoTap className="btn ink grow sm" label="Approve the move" armed="Tap again to move it" disabled={!m.can_approve || earn.isPending}
                onConfirm={() => earn.mutate({ action: 'decide_move', migrationId: m.migration_id, approve: true, note: note[m.migration_id]?.trim() ?? '' })} />
            </div>
          </>}
        </div>
      ))}
    </section>
  )
}

function Staff() {
  const q = usePbsStaffList(true)
  const earn = usePbsEarn()
  const [handle, setHandle] = useState('')
  const [role, setRole] = useState<'stamper' | 'pbs_admin'>('stamper')
  return (
    <section className="stack">
      {q.error && <p className="error">{errText(q.error)}</p>}
      {earn.error && <p className="error" role="alert">{errText(earn.error)}</p>}
      {(q.data ?? []).map((s) => (
        <div key={`${s.handle}-${s.role}`} className="card row small">
          <span className="grow"><b>@{s.handle}</b> <span className="badge">{s.role === 'pbs_admin' ? 'Admin' : 'Stamper'}</span>
            <span className="tiny muted" style={{ display: 'block' }}>since {fmtDay(s.granted_at)}{s.granted_by_handle ? ` · by @${s.granted_by_handle}` : ''}</span></span>
          {!(s.is_me && s.role === 'pbs_admin') && (
            <TwoTap className="btn sm" label="Remove" armed="Tap to remove" disabled={earn.isPending}
              onConfirm={() => earn.mutate({ action: 'set_role', handle: s.handle, role: s.role as 'stamper' | 'pbs_admin', grant: false })} />
          )}
        </div>
      ))}
      <form className="card stack" onSubmit={(e) => { e.preventDefault(); earn.mutate({ action: 'set_role', handle: handle.trim(), role, grant: true }, { onSuccess: () => setHandle('') }) }}>
        <b>Add staff</b>
        <span className="small muted">Stampers stamp washers and record witnesses. Admins also rule on challenges, decide account moves and add staff.</span>
        <input className="input" value={handle} onChange={(e) => setHandle(e.target.value)} placeholder="@handle" autoCapitalize="none" aria-label="Their LotDaze handle" />
        <div className="seg" role="group" aria-label="Role">
          <button type="button" aria-pressed={role === 'stamper'} onClick={() => setRole('stamper')}>Stamper</button>
          <button type="button" aria-pressed={role === 'pbs_admin'} onClick={() => setRole('pbs_admin')}>Admin</button>
        </div>
        <button className="btn ink" disabled={handle.trim().length < 2 || earn.isPending}>Add</button>
      </form>
      <LedgerCard />
    </section>
  )
}
