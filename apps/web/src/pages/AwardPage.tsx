// /pbs/a/<award id> — one accomplishment on its way to a proper. The holder sends this link (or shows
// its QR code) to whoever saw it; they open it and vouch. Stampers record a witness by holder code
// and stamp from here. Anyone signed in can challenge it. Every rule is in the database
// (fn_pbs_award / fn_pbs_witness / fn_pbs_staff_record_witness / fn_pbs_stamp / fn_pbs_challenge, 008 + 027 + 028);
// this screen only shows what fn_pbs_award says I can do.
import { useEffect, useState } from 'react'
import { Link, useLocation, useParams } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { AwardHead, ShareLink, StageBadge, StageSteps } from '../components/Pbs'
import { EmptyState } from '../components/Street'
import { useAward, useMe, usePbsAction, usePbsEarn, useStampDefaults, type Award, type AwardWitness } from '../lib/api'
import { errText, fmtDate, fmtDateOnly } from '../lib/format'

const EVIDENCE: Record<string, string> = { eyewitness: 'Eyewitness', video: 'Video', both: 'Video + eyewitness' }

export function AwardPage() {
  const { id = '' } = useParams()
  const fresh = !!(useLocation().state as { fresh?: boolean } | null)?.fresh
  const q = useAward(id)
  const a = q.data
  if (q.isLoading) return <main className="page no-tabs"><p className="muted">Loading…</p></main>
  if (q.error) return <main className="page no-tabs"><p className="error">{errText(q.error)}</p></main>
  if (!a) return (
    <main className="page no-tabs">
      <EmptyState scrawl="dead link" title="Can't find that one">
        <p className="muted small">The link may be cut off. Ask whoever sent it to send it again.</p>
      </EmptyState>
      <Link to="/me/boltstack" className="btn block">My BoltStack</Link>
    </main>
  )
  const witnesses = (a.witnesses ?? []) as unknown as AwardWitness[]
  const open = a.stage === 'logged' || a.stage === 'witnessed'

  return (
    <main className="page no-tabs">
      <Link to={a.is_mine ? '/me/boltstack' : a.i_am_staff ? '/pbs/staff' : '/me/boltstack'} className="row"
        style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />{a.is_mine ? 'My BoltStack' : a.i_am_staff ? 'Staff' : 'BoltStack'}</Link>

      {a.stage === 'voided' && <section className="washer-verdict bad"><b>VOIDED</b><span className="small">A challenge was upheld. This one doesn’t count.</span></section>}
      <AwardHead number={a.accomplishment_number} vibe={a.vibe} color={a.vibe_color} capstone={a.is_capstone} name={a.accomplishment} />
      {a.accomplishment_description && <p style={{ margin: 0 }}>{a.accomplishment_description}</p>}

      {a.stage !== 'voided' && <section className="card"><StageSteps stage={a.stage} count={Number(a.witness_count)} needed={a.witnesses_required} serial={a.serial} /></section>}
      {a.stage === 'proper' && a.serial && <Link to={`/pbs/w/${a.serial}`} className="btn block">Washer page · {a.serial}</Link>}

      <section className="card stack small" aria-label="Record">
        <div>{a.is_mine ? 'Yours' : <>For <b>{a.holder_name}</b></>} <span className="muted">({a.holder_code})</span> <StageBadge stage={a.stage} /></div>
        <div>Done {fmtDateOnly(a.performed_on)}{a.area ? ` · ${a.area}` : ''}</div>
        <div>Proof: {EVIDENCE[a.evidence_kind] ?? a.evidence_kind}
          {a.evidence_url && <> · <a href={a.evidence_url} target="_blank" rel="noreferrer noopener">watch the video</a></>}</div>
        {a.evidence_guidance && <div className="muted">What counts for this one: {a.evidence_guidance}</div>}
        {a.note && <div className="muted">Note: {a.note}</div>}
        {a.is_mine && Number(a.open_challenges) > 0 && <div style={{ color: 'var(--stop)', fontWeight: 700 }}>Someone challenged this. A Proper BoltStack admin will rule on it.</div>}
        {a.last_edited_at && <div className="tiny muted">Details corrected {fmtDate(a.last_edited_at)} — the first version is kept in the record.</div>}
        {a.can_edit && <Link to={`/pbs/a/${a.award_id}/edit`} className="btn sm" style={{ alignSelf: 'flex-start' }}>Fix the details</Link>}
        {a.is_mine && !a.can_edit && open && Number(a.witness_count) > 0 && (
          <div className="tiny muted">Details are locked now that someone vouched for them.</div>)}
      </section>

      <section className="stack" aria-label="Witnesses">
        <h2 className="label">Witnesses ({witnesses.length} of {a.witnesses_required} needed)</h2>
        {witnesses.length === 0 && <p className="small muted" style={{ margin: 0 }}>Nobody has vouched yet.</p>}
        {witnesses.map((w) => (
          <div key={w.code} className="card small">
            <b>{w.name}</b> <span className="muted">{w.code} · {fmtDate(w.at)}{w.via === 'staff_entry' ? ' · told a stamper' : ''}</span>
            {w.statement && <div className="muted" style={{ marginTop: 4 }}>“{w.statement}”</div>}
          </div>
        ))}
      </section>

      {a.is_mine && open && <AskWitness a={a} fresh={fresh} />}
      {open && <Vouch a={a} />}
      {a.i_am_staff && open && <StaffTools a={a} />}
      {a.stage !== 'voided' && !a.is_mine && <Challenge awardId={a.award_id} />}
    </main>
  )
}

/** The holder: send the link to whoever saw it. */
function AskWitness({ a, fresh }: { a: Award; fresh: boolean }) {
  const url = `${window.location.origin}/pbs/a/${a.award_id}`
  const need = a.witnesses_required - Number(a.witness_count)
  if (a.stage === 'witnessed') return (
    <section className="card stack" style={{ borderColor: 'var(--go)' }}>
      <b>Witnessed ✓ — next, a stamper</b>
      <span className="small muted">Find a Proper BoltStack stamper at a lot day. They stamp your washer and it becomes a proper on your stack.
        Your holder code is {a.holder_code}.</span>
    </section>
  )
  return (
    <section className="card stack" style={{ borderColor: 'var(--paint)' }}>
      <b>{fresh ? 'Logged. ' : ''}Now get {need === 1 ? 'a witness' : `${need} more witnesses`}</b>
      <span className="small muted">Send this to someone who saw it. They open it in LotDaze and vouch (they need their own BoltStack — it
        takes a few seconds). Or have them scan the code.</span>
      <ShareLink url={url} title="Vouch for my Proper BoltStack" text={`Can you vouch you saw my ${a.accomplishment}?`} />
    </section>
  )
}

/** Anyone else signed in: vouch, or start a stack first. */
function Vouch({ a }: { a: Award }) {
  const earn = usePbsEarn()
  const start = usePbsAction()
  const { data: me } = useMe()
  const [statement, setStatement] = useState('')
  const [name, setName] = useState(me?.handle ?? '')
  useEffect(() => { if (!name && me?.handle) setName(me.handle) }, [me?.handle, name])

  if (a.witness_block === 'own' || a.witness_block === 'voided') return null
  if (a.witness_block === 'already') return <p className="small" style={{ margin: 0, color: 'var(--go)', fontWeight: 700 }}>✓ You vouched for this.</p>
  if (a.witness_block === 'no_stack') return (
    <form className="card stack" onSubmit={(e) => { e.preventDefault(); start.mutate({ action: 'start', name: name.trim() }) }}>
      <b>Saw it? Start your BoltStack to vouch</b>
      <span className="small muted">Witnesses vouch with their own stack, so every vouch can be traced. It’s free and takes a second —
        and it’s where your own propers go.</span>
      <label className="field"><span className="small muted">Name on your stack</span>
        <input className="input" value={name} maxLength={40} onChange={(e) => setName(e.target.value)} /></label>
      {start.error && <p className="error" role="alert">{errText(start.error)}</p>}
      <button className="btn paint block" disabled={name.trim().length < 2 || start.isPending}>Start my stack</button>
    </form>
  )
  return (
    <form className="card stack" onSubmit={(e) => { e.preventDefault(); earn.mutate({ action: 'witness', awardId: a.award_id, statement: statement.trim() }) }}>
      <b>Did you see {a.holder_name} do this?</b>
      <span className="small muted">Only vouch for what you saw with your own eyes. Your name goes on the record, and a false vouch can be
        challenged.</span>
      <textarea className="input" value={statement} onChange={(e) => setStatement(e.target.value)} maxLength={500} rows={2}
        placeholder="Optional: where and when you saw it" aria-label="What you saw" />
      {earn.error && <p className="error" role="alert">{errText(earn.error)}</p>}
      <button className="btn paint block" disabled={earn.isPending}>I saw it — vouch</button>
    </form>
  )
}

/** Stampers: record a witness who told you in person, and stamp it once it's witnessed. */
function StaffTools({ a }: { a: Award }) {
  const earn = usePbsEarn()
  const defaults = useStampDefaults(a.stage === 'witnessed' && !a.is_mine)
  const [wCode, setWCode] = useState('')
  const [wSaid, setWSaid] = useState('')
  const [serial, setSerial] = useState('')
  const [stampedOn, setStampedOn] = useState('')
  const [initials, setInitials] = useState('')
  const [material, setMaterial] = useState<'steel' | 'printed' | 'other'>('steel')
  const d = defaults.data
  useEffect(() => {
    if (!d) return
    setSerial((s) => s || d.next_serial)
    setStampedOn((s) => s || d.today)
    setInitials((s) => s || (d.initials ?? ''))
  }, [d])

  return (
    <section className="card stack" aria-label="Staff" style={{ borderStyle: 'dashed' }}>
      <b>Stamper tools</b>
      {earn.error && <p className="error" role="alert">{errText(earn.error)}</p>}
      <form className="stack" onSubmit={(e) => { e.preventDefault(); earn.mutate({ action: 'staff_witness', awardId: a.award_id, witnessCode: wCode.trim(), statement: wSaid.trim() },
          { onSuccess: () => { setWCode(''); setWSaid('') } }) }}>
        <span className="small muted">A witness told you in person? Record it with their holder code and what they said.</span>
        <input className="input" value={wCode} onChange={(e) => setWCode(e.target.value.toUpperCase())} placeholder="Their PB- code" aria-label="Witness holder code" />
        <input className="input" value={wSaid} onChange={(e) => setWSaid(e.target.value)} maxLength={500} placeholder="What they said" aria-label="What the witness said" />
        <button className="btn" disabled={!wCode.trim() || !wSaid.trim() || earn.isPending}>Record witness</button>
      </form>
      {a.is_mine && <p className="small muted" style={{ margin: 0 }}>It’s yours, so another stamper stamps it.</p>}
      {a.stage === 'logged' && !a.is_mine && <p className="small muted" style={{ margin: 0 }}>Stamping opens once it has {a.witnesses_required} witness{a.witnesses_required === 1 ? '' : 'es'}.</p>}
      {a.stage === 'witnessed' && !a.is_mine && (
        <form className="stack" onSubmit={(e) => { e.preventDefault(); earn.mutate({ action: 'stamp', awardId: a.award_id, serial: serial.trim(), stampedOn, initials: initials.trim(), material }) }}>
          <hr className="divider" />
          <b>Stamp it</b>
          <span className="small muted">Match what’s on the washer: the serial engraved on the front; the date and your initials stamped on the back.</span>
          <label className="field"><span className="small muted">Serial</span>
            <input className="input" value={serial} onChange={(e) => setSerial(e.target.value.toUpperCase())} placeholder="PBS-0001" /></label>
          <div className="row">
            <label className="field grow"><span className="small muted">Stamped on</span>
              <input className="input" type="date" value={stampedOn} min={a.performed_on} max={d?.today ?? undefined} onChange={(e) => setStampedOn(e.target.value)} /></label>
            <label className="field" style={{ width: 110 }}><span className="small muted">Initials</span>
              <input className="input" value={initials} maxLength={3} onChange={(e) => setInitials(e.target.value.toUpperCase().replace(/[^A-Z]/g, ''))} placeholder="AB" /></label>
          </div>
          <div className="seg" role="group" aria-label="Material">
            {(['steel', 'printed', 'other'] as const).map((m) => (
              <button key={m} type="button" aria-pressed={material === m} onClick={() => setMaterial(m)}>{m === 'printed' ? '3D printed' : m[0].toUpperCase() + m.slice(1)}</button>
            ))}
          </div>
          <button className="btn ink block" disabled={!serial.trim() || !stampedOn || initials.length < 2 || earn.isPending}>Stamp {serial || 'it'}</button>
        </form>
      )}
    </section>
  )
}

/** Something wrong? Raise a challenge. A PBS admin rules; if upheld it's voided (never deleted). */
export function Challenge({ awardId, serial }: { awardId?: string; serial?: string }) {
  const earn = usePbsEarn()
  const [openForm, setOpenForm] = useState(false)
  const [reason, setReason] = useState('')
  const [url, setUrl] = useState('')
  if (earn.isSuccess) return <p className="small muted" style={{ margin: 0 }}>Challenge sent. A Proper BoltStack admin will look at it and rule.</p>
  if (!openForm) return <button className="link-btn small" style={{ alignSelf: 'flex-start' }} onClick={() => setOpenForm(true)}>Something wrong with this? Challenge it</button>
  return (
    <form className="card stack" onSubmit={(e) => { e.preventDefault()
        const v = { reason: reason.trim(), evidenceUrl: url.trim() || undefined }
        earn.mutate(serial ? { action: 'challenge_washer', serial, ...v } : { action: 'challenge', awardId: awardId!, ...v }) }}>
      <b>Challenge it</b>
      <span className="small muted">Say what’s wrong — you saw it didn’t happen, it was someone else, the video is fake. A Proper BoltStack
        admin rules on it. If it’s upheld, it’s voided for good.</span>
      <textarea className="input" value={reason} onChange={(e) => setReason(e.target.value)} maxLength={2000} rows={3}
        placeholder="What’s wrong (10 characters or more)" aria-label="What's wrong" />
      <input className="input" value={url} onChange={(e) => setUrl(e.target.value)} type="url" placeholder="Link to proof (optional)" aria-label="Link to proof" />
      {earn.error && <p className="error" role="alert">{errText(earn.error)}</p>}
      <div className="row">
        <button type="button" className="btn grow" onClick={() => setOpenForm(false)}>Never mind</button>
        <button className="btn ink grow" disabled={reason.trim().length < 10 || earn.isPending}>Send challenge</button>
      </div>
    </form>
  )
}
