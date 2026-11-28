import { useState } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { BackIcon, PinIcon } from '../components/Icons'
import { PlacePicker } from '../components/PlacePicker'
import { Title } from '../components/Street'
import { useMe } from '../lib/api'
import { getRoundedPosition } from '../lib/location'
import { useNear } from '../lib/near'

const RANGES = [10, 25, 50, 100, 250]

export function Near() {
  const nav = useNavigate()
  const { data: me } = useMe()
  const { origin, miles, setOrigin, setMiles } = useNear()
  const [err, setErr] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)

  const useDevice = async () => {
    setBusy(true); setErr(null)
    try { const p = await getRoundedPosition(); setOrigin({ kind: 'device', ...p }); nav('/') }
    catch (e) { setErr((e as Error).message + '. Using your home city instead.'); setOrigin({ kind: 'home' }) }
    finally { setBusy(false) }
  }
  const where = origin.kind === 'device' ? 'you' : origin.kind === 'place' ? origin.label.split(',')[0] : me?.home?.name ?? 'home'
  const opt = (on: boolean) => ({ className: 'card row', style: { width: '100%', minHeight: 60, textAlign: 'left' as const, cursor: 'pointer', border: on ? '2px solid var(--ink)' : '1px solid var(--line)' } })

  return (
    <main className="page no-tabs">
      <Link to="/" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />Home</Link>
      <Title size="lg">Find events near</Title>

      <button {...opt(origin.kind === 'device')} onClick={useDevice} disabled={busy}>
        <PinIcon /><span className="grow"><b>Use my location</b><br />
          <span className="small muted">Asks your phone once. Rounded to your town before it leaves the phone. Never saved.</span></span>
      </button>
      <button {...opt(origin.kind === 'home')} onClick={() => { setOrigin({ kind: 'home' }); nav('/') }}>
        <span className="grow"><b>Home · {me?.home ? `${me.home.name}, ${me.home.state}` : 'not set'}</b><br />
          <span className="small muted">Your saved home city</span></span>
      </button>
      <div {...opt(origin.kind === 'place')} style={{ ...opt(origin.kind === 'place').style, display: 'block', cursor: 'default' }}>
        <b>Somewhere else</b>
        <p className="small muted" style={{ margin: '2px 0 8px' }}>
          {origin.kind === 'place' ? `Now: ${origin.label}` : 'Road trip or way-out-of-town ride'}
        </p>
        <PlacePicker label="Any city or town" onPick={(p) => { setOrigin({ kind: 'place', placeId: p.place_id, label: p.label }); nav('/') }} />
      </div>
      {err && <p className="error" role="alert">{err}</p>}

      <section>
        <h2 className="label" style={{ marginBottom: 8 }}>How far</h2>
        <div className="seg" role="group" aria-label="Distance">
          {RANGES.map((m) => <button key={m} aria-pressed={miles === m} onClick={() => setMiles(m)}>{m} mi</button>)}
        </div>
      </section>
      <p className="small muted" style={{ margin: 0 }}>Distances are measured to the town, never the spot.</p>
      <Link to="/" className="btn paint block">Show {miles} mi around {where}</Link>
    </main>
  )
}
