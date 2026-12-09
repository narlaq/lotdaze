// Proper BoltStack ⇄ LotDaze. A PBS "holder" is an accomplishment profile, not a login: your LotDaze
// account is the key that controls it (one each way). Three ways to link — start one, claim the card
// staff made you at a lot day, or move it over from another LotDaze account. All rules live in the
// database (008 + 019); this screen just collects the codes.
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { StageBadge } from '../components/Pbs'
import { Title } from '../components/Street'
import { WasherIcon, listNo } from '../components/Washer'
import { useMe, useMyAwardList, usePbsAction, usePbsMe } from '../lib/api'
import { errText, fmtDateOnly, fmtDay } from '../lib/format'

export function BoltStack() {
  const { data: me } = useMe()
  const pbs = usePbsMe()
  const act = usePbsAction()
  const d = pbs.data
  const staff = (d?.roles ?? []).some((r) => r === 'stamper' || r === 'pbs_admin')

  return (
    <main className="page no-tabs">
      <Link to="/me" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />Me</Link>
      <Title size="lg">Proper BoltStack</Title>
      <p className="small muted" style={{ margin: 0 }}>Your stack is its own profile, linked to this account. Propers are witnessed, then stamped —
        and anyone can look up a stack or washer to verify it.</p>
      {pbs.isLoading && <p className="muted">Loading…</p>}
      {pbs.error && <p className="error">{errText(pbs.error)}</p>}
      {act.error && <p className="error" role="alert">{errText(act.error)}</p>}

      {d?.holder ? <Linked d={d} act={act} /> : d && <NotLinked d={d} act={act} defaultName={me?.handle ?? ''} />}
      <Link to="/pbs/list" className="btn block">The list — everything you can earn</Link>
      {staff && <Link to="/pbs/staff" className="btn ink block">Staff: stamp queue{(d?.roles ?? []).includes('pbs_admin') ? ', challenges, moves' : ''}</Link>}
      {staff && <StaffTools act={act} />}
    </main>
  )
}

type Act = ReturnType<typeof usePbsAction>
type D = NonNullable<ReturnType<typeof usePbsMe>['data']>

function Linked({ d, act }: { d: D; act: Act }) {
  const h = d.holder!
  const [name, setName] = useState<string | null>(null)
  return (
    <>
      <section className="card center stack" style={{ alignItems: 'center', padding: 20 }}>
        <span className="small muted">Your holder code</span>
        <b style={{ fontSize: 30, letterSpacing: '.06em', fontVariantNumeric: 'tabular-nums' }}>{h.code}</b>
        {name === null
          ? <span>{h.name} <button className="link-btn small" onClick={() => setName(h.name)}>Rename</button></span>
          : <form className="row" style={{ width: '100%' }} onSubmit={(e) => { e.preventDefault(); act.mutate({ action: 'rename', name }, { onSuccess: () => setName(null) }) }}>
              <input className="input grow" value={name} maxLength={40} onChange={(e) => setName(e.target.value)} aria-label="Stack name" />
              <button className="btn ink" disabled={name.trim().length < 2 || act.isPending}>Save</button>
            </form>}
        <span className="tiny muted">Give this code to witnesses and stampers. Linked {fmtDay(h.linked_at)}.</span>
      </section>
      <section className="row" style={{ gap: 8 }}>
        {([['Propers', d.counts.proper, 'ok'], ['Witnessed', d.counts.witnessed, 'warn'], ['Logged', d.counts.logged, '']] as const).map(([l, n, b]) => (
          <div key={l} className="card grow center" style={{ padding: '10px 6px' }}>
            <div style={{ fontSize: 24, fontWeight: 800 }}>{n}</div><span className={`badge ${b}`}>{l}</span>
          </div>
        ))}
      </section>
      <Link to="/me/boltstack/log" className="btn paint block">Log an accomplishment</Link>
      <MyAwards />
      <Link to={`/pbs/${h.code}`} className="btn block">Public stack page</Link>

      {d.to_answer.map((m) => (
        <section key={m.migration_id} className="card stack" style={{ borderColor: 'var(--paint)' }}>
          <b>@{m.to_handle} wants to move this stack to their account</b>
          <span className="small muted">Only say yes if that’s you on a new account. Your stack and all its propers go with it; this account
            won’t have it anymore.</span>
          <div className="row">
            <button className="btn grow" disabled={act.isPending} onClick={() => act.mutate({ action: 'answer_move', migrationId: m.migration_id, confirm: false })}>No</button>
            <button className="btn ink grow" disabled={act.isPending} onClick={() => act.mutate({ action: 'answer_move', migrationId: m.migration_id, confirm: true })}>Yes, move it</button>
          </div>
        </section>
      ))}
    </>
  )
}

/** Everything on my stack, newest first: in progress (needs a witness / a stamper), propers, voided. */
function MyAwards() {
  const q = useMyAwardList()
  const rows = q.data ?? []
  if (q.isLoading || rows.length === 0) return null
  const next = (stage: string, n: number, m: number) =>
    stage === 'logged' ? `Needs ${m - n} more witness${m - n === 1 ? '' : 'es'} — tap to send the link`
      : stage === 'witnessed' ? 'Witnessed — find a stamper' : ''
  return (
    <section className="stack" aria-label="My accomplishments" style={{ gap: 8 }}>
      <h2 className="label">My accomplishments</h2>
      {rows.map((a) => (
        <Link key={a.award_id} to={a.stage === 'proper' && a.serial ? `/pbs/w/${a.serial}` : `/pbs/a/${a.award_id}`} className="card pbs-row">
          <WasherIcon color={a.vibe_color} size={34} />
          <span className="grow" style={{ minWidth: 0 }}>
            <span className="muted small">{listNo(a.accomplishment_number)}</span> <b>{a.accomplishment}</b>
            <span className="tiny muted" style={{ display: 'block' }}>{fmtDateOnly(a.performed_on)}{a.serial ? ` · ${a.serial}` : ''}
              {Number(a.open_challenges) > 0 ? ' · challenged' : ''}</span>
            {next(a.stage, Number(a.witness_count), a.witnesses_required) && <span className="tiny" style={{ display: 'block', fontWeight: 700 }}>{next(a.stage, Number(a.witness_count), a.witnesses_required)}</span>}
          </span>
          <StageBadge stage={a.stage} />
        </Link>
      ))}
    </section>
  )
}

function NotLinked({ d, act, defaultName }: { d: D; act: Act; defaultName: string }) {
  const [mode, setMode] = useState<'start' | 'claim' | 'move' | null>(null)
  const [name, setName] = useState(defaultName)
  const [code, setCode] = useState('')
  const [claim, setClaim] = useState('')
  const [lost, setLost] = useState(false)
  const [witness, setWitness] = useState('')
  const [statement, setStatement] = useState('')
  const r = d.my_request

  if (r && r.status === 'pending') return (
    <section className="card stack">
      <b>Moving {r.holder_code} to this account</b>
      <span className="small muted">{r.method === 'old_account_confirm'
        ? 'Waiting for the other account to confirm. Open LotDaze on that account → Me → Proper BoltStack.'
        : `A Proper BoltStack admin reviews it${r.eligible_at ? ` after ${fmtDay(r.eligible_at)}` : ''}.`}</span>
      <button className="btn" disabled={act.isPending} onClick={() => act.mutate({ action: 'cancel_move', migrationId: r.migration_id })}>Cancel the request</button>
    </section>
  )

  const opt = (k: typeof mode, title: string, note: string) => (
    <button className={`choice${mode === k ? ' on' : ''}`} style={{ textAlign: 'left', font: 'inherit', color: 'inherit' }} onClick={() => setMode(mode === k ? null : k)}>
      <span className="grow"><b>{title}</b><span className="small muted" style={{ display: 'block', marginTop: 2 }}>{note}</span></span>
    </button>
  )

  return (
    <>
      {r?.status === 'rejected' && <p className="small error" style={{ margin: 0 }}>Your request to move {r.holder_code} was turned down.</p>}
      <div className="choices">
        {opt('start', 'Start my stack', 'New here — make your stack and start logging.')}
        {mode === 'start' && (
          <form className="card stack" onSubmit={(e) => { e.preventDefault(); act.mutate({ action: 'start', name: name.trim() }) }}>
            <label className="field"><span className="small muted">Name on your stack</span>
              <input className="input" value={name} maxLength={40} onChange={(e) => setName(e.target.value)} /></label>
            <button className="btn paint block" disabled={name.trim().length < 2 || act.isPending}>Start my stack</button>
          </form>
        )}
        {opt('claim', 'I got a card at a lot day', 'Staff made your stack before you had the app. The card has a PB- code and a claim code.')}
        {mode === 'claim' && (
          <form className="card stack" onSubmit={(e) => { e.preventDefault(); act.mutate({ action: 'claim', code: code.trim(), claimCode: claim.trim() }) }}>
            <input className="input" value={code} onChange={(e) => setCode(e.target.value.toUpperCase())} placeholder="PB-XXXXXXXX" autoCapitalize="characters" aria-label="Holder code" />
            <input className="input" value={claim} onChange={(e) => setClaim(e.target.value)} placeholder="Claim code" autoCapitalize="characters" aria-label="Claim code" />
            <span className="tiny muted">The claim code works once.</span>
            <button className="btn paint block" disabled={!code.trim() || !claim.trim() || act.isPending}>Claim my stack</button>
          </form>
        )}
        {opt('move', 'My stack is on another account', 'New phone, new email? Move it here.')}
        {mode === 'move' && (
          <form className="card stack" onSubmit={(e) => { e.preventDefault(); act.mutate(lost
              ? { action: 'move', code: code.trim(), method: 'admin_review', witnessCode: witness.trim(), statement: statement.trim() }
              : { action: 'move', code: code.trim(), method: 'old_account_confirm' }) }}>
            <input className="input" value={code} onChange={(e) => setCode(e.target.value.toUpperCase())} placeholder="Your PB- code" aria-label="Holder code" />
            <label className="check"><input type="checkbox" checked={lost} onChange={(e) => setLost(e.target.checked)} />
              <span>I can’t get into the old account</span></label>
            {!lost && <span className="tiny muted">The old account gets asked to confirm. Done as soon as it says yes.</span>}
            {lost && <>
              <span className="tiny muted">A Proper BoltStack admin reviews it after a waiting period. You need another holder who knows you to vouch.</span>
              <input className="input" value={witness} onChange={(e) => setWitness(e.target.value.toUpperCase())} placeholder="Their PB- code" aria-label="Witness holder code" />
              <textarea className="input" value={statement} onChange={(e) => setStatement(e.target.value)} maxLength={500}
                placeholder="What they’d say: “That’s Jay, we ride every Sunday — he got a new phone.”" aria-label="Witness statement" />
            </>}
            <button className="btn paint block" disabled={!code.trim() || (lost && (!witness.trim() || !statement.trim())) || act.isPending}>Request the move</button>
          </form>
        )}
      </div>
    </>
  )
}

// Stampers/admins: make a stack for someone at the lot who isn't on the app. The claim code shows ONCE.
function StaffTools({ act }: { act: Act }) {
  const [name, setName] = useState('')
  const [made, setMade] = useState<{ public_code: string; claim_code: string } | null>(null)
  return (
    <section className="card stack" aria-label="Staff">
      <b>Staff: make a stack for someone</b>
      <span className="small muted">For riders at the lot who aren’t on the app. Write both codes on their card — the claim code is shown once.</span>
      {made ? (
        <div className="stack center" style={{ alignItems: 'center' }}>
          <span className="small muted">Holder code</span><b style={{ fontSize: 24 }}>{made.public_code}</b>
          <span className="small muted">Claim code (once)</span><b style={{ fontSize: 24, letterSpacing: '.08em' }}>{made.claim_code}</b>
          <button className="btn" onClick={() => { setMade(null); setName('') }}>Done — make another</button>
        </div>
      ) : (
        <form className="row" onSubmit={(e) => { e.preventDefault(); act.mutate({ action: 'staff_create', name: name.trim() },
            { onSuccess: (r) => setMade(r as { public_code: string; claim_code: string }) }) }}>
          <input className="input grow" value={name} maxLength={40} onChange={(e) => setName(e.target.value)} placeholder="Their name or nickname" aria-label="Name" />
          <button className="btn ink" disabled={name.trim().length < 2 || act.isPending}>Make it</button>
        </form>
      )}
    </section>
  )
}
