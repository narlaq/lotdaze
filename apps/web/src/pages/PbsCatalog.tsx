// /pbs/list — the Proper BoltStack list, grouped by vibe. Public (works signed out): it reads
// fn_pbs_catalog(), the one home of the list (026). Signed in with a stack, each one shows how far
// you've got and links to log it. At the bottom: a check of the hash-chained record anyone can run.
import { useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { StageBadge } from '../components/Pbs'
import { Title } from '../components/Street'
import { WasherIcon, listNo } from '../components/Washer'
import { useLedgerCheck, useMe, useMyAwardList, usePbsCatalog, type CatalogItem } from '../lib/api'
import { errText, fmtDate } from '../lib/format'

export function PbsCatalog() {
  const { data: me } = useMe()
  const catalog = usePbsCatalog()
  const mine = useMyAwardList(!!me)
  const [search, setSearch] = useState('')
  const stageOf = useMemo(() => new Map((mine.data ?? []).filter((a) => a.stage !== 'voided').map((a) => [a.accomplishment_code, a])), [mine.data])
  const groups = useMemo(() => {
    const s = search.trim().toLowerCase()
    const by = new Map<string, { color: string | null; blurb: string | null; items: CatalogItem[] }>()
    for (const c of catalog.data ?? []) {
      if (s && !c.name.toLowerCase().includes(s) && String(c.number ?? '') !== s.replace('#', '') && !(c.description ?? '').toLowerCase().includes(s)) continue
      const g = by.get(c.vibe) ?? { color: c.vibe_color, blurb: c.vibe_description, items: [] }
      g.items.push(c)
      by.set(c.vibe, g)
    }
    return [...by.entries()]
  }, [catalog.data, search])
  const done = [...stageOf.values()].filter((a) => a.stage === 'proper').length

  return (
    <main className="page no-tabs">
      <Link to={me ? '/me/boltstack' : '/'} className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />{me ? 'My BoltStack' : 'LotDaze'}</Link>
      <Title size="lg">The list</Title>
      <p className="small muted" style={{ margin: 0 }}>Every accomplishment you can earn a washer for. Do it, get a witness who has a stack, and a stamper
        makes it a proper.{me && stageOf.size > 0 ? ` You have ${done} proper${done === 1 ? '' : 's'}.` : ''}</p>
      <input className="input" value={search} onChange={(e) => setSearch(e.target.value)} placeholder="Search, or a number like 23" aria-label="Search the list" />
      {catalog.isLoading && <p className="muted">Loading…</p>}
      {catalog.error && <p className="error">{errText(catalog.error)}</p>}

      {groups.map(([vibe, g]) => (
        <section key={vibe} className="stack" style={{ gap: 8 }} aria-label={vibe}>
          <div className="row" style={{ alignItems: 'center', gap: 10 }}>
            <WasherIcon color={g.color} size={28} />
            <div className="grow"><h2 className="label" style={{ margin: 0 }}>{vibe}</h2>
              {g.blurb && <span className="tiny muted">{g.blurb}</span>}</div>
          </div>
          {g.items.map((c) => {
            const a = stageOf.get(c.code)
            return (
              <div key={c.code} className="card washer-card stack" style={{ ['--vibe' as string]: c.vibe_color ?? 'var(--line)', gap: 4 }}>
                <div className="row" style={{ alignItems: 'baseline' }}>
                  <span className="grow"><span className="muted small">{listNo(c.number)}</span> <b>{c.name}</b>
                    {c.is_capstone && <span className="badge" style={{ marginLeft: 6 }}>Capstone</span>}</span>
                  {a && <StageBadge stage={a.stage} />}
                </div>
                {c.description && <span className="small">{c.description}</span>}
                {c.evidence_guidance && <span className="tiny muted">Proof: {c.evidence_guidance}</span>}
                {c.season_label && <span className="tiny muted">Season: {c.season_label}</span>}
                {me && (a
                  ? <Link to={a.stage === 'proper' && a.serial ? `/pbs/w/${a.serial}` : `/pbs/a/${a.award_id}`} className="small">{a.stage === 'proper' ? 'See the washer' : 'See where it stands'}</Link>
                  : <Link to={`/me/boltstack/log?code=${c.code}`} className="small">Log it</Link>)}
              </div>
            )
          })}
        </section>
      ))}
      <LedgerCard />
    </main>
  )
}

/** Anyone can check the record hasn't been edited: every entry is chained to the one before by its hash. */
export function LedgerCard() {
  const l = useLedgerCheck()
  const c = l.data?.check
  return (
    <section className="card stack small" aria-label="The record">
      <b>The record</b>
      <span className="muted">Every log, vouch, stamp and ruling is written to a chained record that can’t be edited without breaking
        the chain. This checks every link, right now.</span>
      {l.isLoading && <span className="muted">Checking…</span>}
      {l.error && <span className="error">{errText(l.error)}</span>}
      {c && (c.ok
        ? <span style={{ color: 'var(--go)', fontWeight: 800 }}>✓ Intact — {Number(c.entries).toLocaleString()} entries check out</span>
        : <span style={{ color: 'var(--stop)', fontWeight: 800 }}>✗ Broken at entry {c.first_bad_seq}. Tell Proper BoltStack.</span>)}
      {l.data?.head && <span className="muted">Latest entry #{l.data.head.seq} · {fmtDate(l.data.head.recorded_at)}<br />
        <span className="hash">{l.data.head.entry_hash}</span></span>}
    </section>
  )
}
