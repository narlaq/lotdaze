// /me/boltstack/log — log an accomplishment: pick it from the list, say when and where, and how it can
// be proven. Then the award page gives you a link to send your witness. Logging it for a friend (by
// their PB- code) makes you their first witness. The database checks everything (fn_pbs_log_award):
// one of each per stack, not in the future, only in its season.
// Open it with ?code=N001 to have one picked already (the list page links here that way).
// The same form edits a logged one (/pbs/a/<id>/edit) until someone vouches for it (fn_pbs_edit_award, 032).
import { useMemo, useState } from 'react'
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { StageBadge, todayLocal } from '../components/Pbs'
import { Title } from '../components/Street'
import { WasherIcon, listNo } from '../components/Washer'
import { EmptyState } from '../components/Street'
import { useAward, useEditAward, useLogAward, useMe, useMyAwardList, usePbsCatalog, usePbsMe, type Award, type CatalogItem } from '../lib/api'
import { errText } from '../lib/format'

type Evidence = 'eyewitness' | 'video' | 'both'

/** /pbs/a/<id>/edit — loads the award, then the same form in edit mode (or says why it can't be edited). */
export function EditAward() {
  const { id = '' } = useParams()
  const q = useAward(id)
  if (q.isLoading) return <main className="page no-tabs"><p className="muted">Loading…</p></main>
  const a = q.data
  if (!a || !a.can_edit) return (
    <main className="page no-tabs">
      <EmptyState scrawl="locked" title="This one can’t be edited now">
        <p className="muted small">Details can be changed only by the stack’s owner, and only until someone vouches for it.
          After that, a mistake gets fixed with a challenge.</p>
      </EmptyState>
      <Link to={a ? `/pbs/a/${a.award_id}` : '/me/boltstack'} className="btn block">Back</Link>
    </main>
  )
  return <LogAward edit={a} />
}

export function LogAward({ edit }: { edit?: Award } = {}) {
  const [params] = useSearchParams()
  const nav = useNavigate()
  const { data: me } = useMe()
  const pbs = usePbsMe()
  const catalog = usePbsCatalog()
  const mine = useMyAwardList()
  const log = useLogAward()
  const save = useEditAward()

  const [code, setCode] = useState(edit?.accomplishment_code ?? params.get('code')?.toUpperCase() ?? '')
  const [search, setSearch] = useState('')
  const [day, setDay] = useState(edit?.performed_on ?? todayLocal())
  const [area, setArea] = useState(edit ? edit.area ?? '' : me?.home_area ?? '')
  const [evidence, setEvidence] = useState<Evidence>((edit?.evidence_kind as Evidence) ?? 'eyewitness')
  const [url, setUrl] = useState(edit?.evidence_url ?? '')
  const [note, setNote] = useState(edit?.note ?? '')
  const [forFriend, setForFriend] = useState(false)
  const [friend, setFriend] = useState('')

  // What I already have (anything not voided) can't be logged again for me.
  // (When editing, the one being edited doesn't count against itself.)
  const have = useMemo(() => new Map((mine.data ?? []).filter((a) => a.stage !== 'voided' && a.award_id !== edit?.award_id)
    .map((a) => [a.accomplishment_code, a.stage])), [mine.data, edit?.award_id])
  const picked = (catalog.data ?? []).find((c) => c.code === code)
  const groups = useMemo(() => {
    const s = search.trim().toLowerCase()
    const list = (catalog.data ?? []).filter((c) => !s || c.name.toLowerCase().includes(s) || String(c.number ?? '') === s.replace('#', '')
      || (c.description ?? '').toLowerCase().includes(s))
    const by = new Map<string, CatalogItem[]>()
    for (const c of list) by.set(c.vibe, [...(by.get(c.vibe) ?? []), c])
    return [...by.entries()]
  }, [catalog.data, search])

  if (pbs.data && !pbs.data.holder) return (
    <main className="page no-tabs">
      <Link to="/me/boltstack" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />BoltStack</Link>
      <Title size="lg">Start your stack first</Title>
      <p className="muted" style={{ margin: 0 }}>Accomplishments go on your BoltStack. Start one (or claim the card staff gave you), then log.</p>
      <Link to="/me/boltstack" className="btn paint block">Go to my BoltStack</Link>
    </main>
  )

  const needsUrl = evidence !== 'eyewitness'
  const blockedForMe = !forFriend && picked && have.has(picked.code)
  const canSend = !!picked && !blockedForMe && !!day && (!needsUrl || /^https?:\/\/\S+$/i.test(url.trim())) && (!forFriend || friend.trim().length >= 4)

  const submit = () => {
    // A day in the past is logged at noon that day; today is logged as right now (it can't be in the future).
    // Editing without changing the day keeps the original time.
    const performedAt = edit && day === edit.performed_on && edit.performed_at ? edit.performed_at
      : day === todayLocal() ? new Date().toISOString() : new Date(`${day}T12:00`).toISOString()
    if (edit) {
      save.mutate({ awardId: edit.award_id, code: picked!.code, performedAt, evidenceKind: evidence, evidenceUrl: needsUrl ? url.trim() : undefined,
                    area: area.trim(), note: note.trim() }, { onSuccess: () => nav(`/pbs/a/${edit.award_id}`, { replace: true }) })
      return
    }
    log.mutate({ code: picked!.code, performedAt, evidenceKind: evidence, evidenceUrl: needsUrl ? url.trim() : undefined,
                 forHolder: forFriend ? friend.trim() : undefined, area: area.trim(), note: note.trim() },
      { onSuccess: (id) => nav(`/pbs/a/${id}`, { state: { fresh: true } }) })
  }

  return (
    <main className="page no-tabs">
      <Link to={edit ? `/pbs/a/${edit.award_id}` : '/me/boltstack'} className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}>
        <BackIcon size={18} />{edit ? 'Back' : 'BoltStack'}</Link>
      <Title size="lg">{edit ? 'Fix the details' : 'Log an accomplishment'}</Title>
      {edit && <p className="small muted" style={{ margin: 0 }}>You can change these until someone vouches for it. The first version stays
        in the Proper BoltStack record — this adds the correction.</p>}

      {!picked ? (
        <section className="stack" aria-label="Pick one">
          <input className="input" value={search} onChange={(e) => setSearch(e.target.value)} placeholder="Search the list, or a number like 23" aria-label="Search the list" />
          {catalog.isLoading && <p className="muted">Loading the list…</p>}
          {catalog.error && <p className="error">{errText(catalog.error)}</p>}
          {groups.map(([vibe, items]) => (
            <div key={vibe} className="stack" style={{ gap: 6 }}>
              <h2 className="label">{vibe}</h2>
              {items.map((c) => {
                const stage = have.get(c.code)
                return (
                  <button key={c.code} className="pbs-pick" onClick={() => setCode(c.code)}>
                    <WasherIcon color={c.vibe_color} size={30} />
                    <span className="grow"><span className="muted small">{listNo(c.number)}</span> <b>{c.name}</b>
                      {c.is_capstone && <span className="badge" style={{ marginLeft: 6 }}>Capstone</span>}</span>
                    {stage && <StageBadge stage={stage} />}
                  </button>
                )
              })}
            </div>
          ))}
          {!catalog.isLoading && groups.length === 0 && <p className="muted small">Nothing on the list matches “{search}”.</p>}
        </section>
      ) : (
        <form className="stack" onSubmit={(e) => { e.preventDefault(); if (canSend) submit() }}>
          <section className="card washer-card stack" style={{ ['--vibe' as string]: picked.vibe_color ?? 'var(--line)' }}>
            <div className="row" style={{ gap: 12, alignItems: 'center' }}>
              <WasherIcon color={picked.vibe_color} size={44} title={picked.vibe} />
              <div className="grow"><span className="washer-kicker">{listNo(picked.number)} · {picked.vibe}{picked.is_capstone ? ' · capstone' : ''}</span>
                <b>{picked.name}</b></div>
              <button type="button" className="link-btn small" onClick={() => setCode('')}>Change</button>
            </div>
            {picked.description && <span className="small">{picked.description}</span>}
            {picked.evidence_guidance && <span className="small muted">What counts as proof: {picked.evidence_guidance}</span>}
            {picked.season_label && <span className="small muted">Season: {picked.season_label}</span>}
          </section>
          {blockedForMe && <p className="small error" style={{ margin: 0 }}>This one’s already on your stack. Pick another{edit ? '.' : ' — or log it for a friend.'}</p>}

          {!edit && <label className="check"><input type="checkbox" checked={forFriend} onChange={(e) => setForFriend(e.target.checked)} />
            <span>I’m logging this for a friend</span></label>}
          {forFriend && (
            <label className="field"><span className="small muted">Their holder code — you’ll count as their first witness</span>
              <input className="input" value={friend} onChange={(e) => setFriend(e.target.value.toUpperCase())} placeholder="PB-XXXXXXXX" autoCapitalize="characters" /></label>
          )}

          <div className="row">
            <label className="field grow"><span className="small muted">When</span>
              <input className="input" type="date" value={day} max={todayLocal()} onChange={(e) => setDay(e.target.value)} /></label>
            <label className="field grow"><span className="small muted">Where (town)</span>
              <input className="input" value={area} maxLength={80} onChange={(e) => setArea(e.target.value)} placeholder="Portage, MI" /></label>
          </div>
          <span className="tiny muted" style={{ marginTop: -6 }}>Town only — never the exact spot.</span>

          <div className="stack" style={{ gap: 6 }}>
            <span className="small muted">Proof</span>
            <div className="seg" role="group" aria-label="Proof">
              {([['eyewitness', 'Someone saw it'], ['video', 'Video'], ['both', 'Both']] as const).map(([k, l]) => (
                <button key={k} type="button" aria-pressed={evidence === k} onClick={() => setEvidence(k)}>{l}</button>
              ))}
            </div>
            {needsUrl && <input className="input" type="url" value={url} onChange={(e) => setUrl(e.target.value)} placeholder="Link to the video (Instagram, YouTube…)" aria-label="Video link" />}
            <span className="tiny muted">Either way it needs a witness with their own BoltStack before a stamper can stamp it.</span>
          </div>

          <label className="field"><span className="small muted">Note (optional — only the stack’s owner and Proper BoltStack staff see it)</span>
            <textarea className="input" value={note} maxLength={500} rows={2} onChange={(e) => setNote(e.target.value)} /></label>

          {(edit ? save.error : log.error) && <p className="error" role="alert">{errText(edit ? save.error : log.error)}</p>}
          <button className="btn paint block" disabled={!canSend || log.isPending || save.isPending}>
            {edit ? (save.isPending ? 'Saving…' : 'Save changes') : log.isPending ? 'Logging…' : 'Log it'}</button>
        </form>
      )}
    </main>
  )
}
