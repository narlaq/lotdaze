// /stats — the proving ground in numbers: how lot days and ride outs are actually going, from hosts'
// after-event reports (fn_public_stats, 009). Public — works signed out, so it can be shown to a lot
// owner, a city council or a reporter. Only totals: a town-month with too few events is left out so
// no single event can be picked out, and hosts or crews who opted out aren't counted.
import { useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { policeLabel } from '../components/EventReport'
import { Title } from '../components/Street'
import { useMe, usePublicStats } from '../lib/api'
import { errText } from '../lib/format'


export function Stats() {
  const { data: me } = useMe()
  const [area, setArea] = useState('')
  const [applied, setApplied] = useState('')
  const q = usePublicStats(applied)
  const rows = q.data ?? []
  const t = useMemo(() => {
    const sum = (k: 'events' | 'headcount' | 'ride_outs' | 'incident_free_events' | 'incidents' | 'checked_in_on_app' | 'fixed_spot_events') =>
      rows.reduce((n, r) => n + Number(r[k] ?? 0), 0)
    // Percentages are per town-month; weight them by events to get an overall figure.
    const wavg = (k: 'permission_confirmed_pct' | 'left_clean_pct' | 'officials_coordinated_pct', base: (r: (typeof rows)[number]) => number) => {
      let num = 0; let den = 0
      for (const r of rows) if (r[k] !== null) { num += Number(r[k]) * base(r); den += base(r) }
      return den ? Math.round(num / den) : null
    }
    const police = new Map<string, number>()
    for (const r of rows) for (const [k, v] of Object.entries((r.police_contacts ?? {}) as Record<string, number>)) police.set(k, (police.get(k) ?? 0) + Number(v))
    return {
      events: sum('events'), headcount: sum('headcount'), rideOuts: sum('ride_outs'), clean: sum('incident_free_events'), incidents: sum('incidents'),
      permission: wavg('permission_confirmed_pct', (r) => Number(r.fixed_spot_events ?? 0)), leftClean: wavg('left_clean_pct', (r) => Number(r.fixed_spot_events ?? 0)),
      officials: wavg('officials_coordinated_pct', (r) => Number(r.ride_outs ?? 0)), police: [...police.entries()].sort((a, b) => b[1] - a[1])
    }
  }, [rows])

  const tile = (n: string | number, label: string) => (
    <div className="card grow center" style={{ padding: '12px 6px', minWidth: 120 }}><div style={{ fontSize: 26, fontWeight: 800 }}>{n}</div><span className="tiny muted">{label}</span></div>
  )
  return (
    <main className="page no-tabs">
      <Link to={me ? '/me' : '/'} className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />{me ? 'Me' : 'LotDaze'}</Link>
      <Title size="lg">The numbers</Title>
      <p className="small muted" style={{ margin: 0 }}>How lot days and ride outs on LotDaze actually went over the last year, from the hosts’ after-event reports.
        Totals only — towns and months with only a few events are left out so nobody’s event can be picked out.</p>
      <form className="row" onSubmit={(e) => { e.preventDefault(); setApplied(area.trim()) }}>
        <input className="input grow" value={area} onChange={(e) => setArea(e.target.value)} placeholder="Town, e.g. Portage, MI (blank = everywhere)" aria-label="Town" />
        <button className="btn ink">Show</button>
      </form>
      {q.isLoading && <p className="muted">Loading…</p>}
      {q.error && <p className="error">{errText(q.error)}</p>}
      {!q.isLoading && rows.length === 0 && <p className="small muted">Not enough reported events {applied ? `in ${applied} ` : ''}yet to show without pointing at anyone. Check back as more lot days get reported.</p>}
      {rows.length > 0 && <>
        <div className="row" style={{ gap: 8, flexWrap: 'wrap' }}>
          {tile(t.events.toLocaleString(), 'events reported')}
          {tile(t.headcount.toLocaleString(), 'riders')}
          {tile(t.events ? `${Math.round((100 * t.clean) / t.events)}%` : '—', 'incident-free')}
          {t.permission !== null && tile(`${t.permission}%`, 'lot permission confirmed')}
          {t.leftClean !== null && tile(`${t.leftClean}%`, 'lot left clean')}
          {t.rideOuts > 0 && tile(t.rideOuts.toLocaleString(), 'ride outs')}
          {t.officials !== null && t.rideOuts > 0 && tile(`${t.officials}%`, 'ride outs with officials coordinated')}
        </div>
        {t.police.length > 0 && (
          <section className="card stack small" aria-label="Police contact">
            <b>Police contact, when it happened</b>
            {t.police.map(([k, n]) => <div key={k} className="row"><span className="grow">{policeLabel(k)}</span><b>{n}</b></div>)}
          </section>
        )}
        <section className="stack" aria-label="By town and month">
          <h2 className="label">By town and month</h2>
          {rows.map((r) => (
            <div key={`${r.area}-${r.month}`} className="card row small">
              <span className="grow"><b style={{ textTransform: 'capitalize' }}>{r.area}</b> <span className="muted">{r.month?.slice(0, 7)}</span></span>
              <span>{r.events} events · {Number(r.headcount).toLocaleString()} riders</span>
            </div>
          ))}
        </section>
      </>}
      <p className="tiny muted" style={{ margin: 0 }}>Hosts and crews can leave their events out (Me → “Count my events in public totals”).</p>
    </main>
  )
}
