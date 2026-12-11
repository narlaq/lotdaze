// First sign-in: pick a handle, confirm 18+, accept the terms, set a home city, choose whether search finds you (on by default).
// fn_create_profile (006_decorum.sql) refuses without the 18+ and terms boxes.
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { PlacePicker } from '../components/PlacePicker'
import { Title } from '../components/Street'
import { useCreateProfile, type Place } from '../lib/api'
import { errText } from '../lib/format'
import { supabase } from '../lib/supabase'

export function Welcome() {
  const [handle, setHandle] = useState('')
  const [home, setHome] = useState<Place | null>(null)
  const [adult, setAdult] = useState(false)
  const [terms, setTerms] = useState(false)
  const [findable, setFindable] = useState(true)
  const create = useCreateProfile()
  const handleOk = /^[A-Za-z0-9_.]{3,30}$/.test(handle)

  return (
    <div className="app">
      <main className="page no-tabs">
        <Title size="lg">Welcome in</Title>
        <p className="muted" style={{ margin: 0 }}>Set up your profile. Riders see your handle, never your email.</p>

        <label className="field">
          <span className="label" style={{ margin: 0 }}>Handle</span>
          <input className="input" value={handle} onChange={(e) => setHandle(e.target.value.trim())}
            placeholder="ace_wheelies" autoCapitalize="none" autoCorrect="off" maxLength={30} />
          <span className="tiny muted">3–30 letters, numbers, _ or .</span>
        </label>

        {home ? (
          <div className="card row">
            <div className="grow"><span className="tiny muted">Home city</span><br /><b>{home.label}</b></div>
            <button className="link-btn" onClick={() => setHome(null)}>Change</button>
          </div>
        ) : (
          <PlacePicker label="Home city (for events near you)" onPick={setHome} />
        )}

        <label className="check"><input type="checkbox" checked={adult} onChange={(e) => setAdult(e.target.checked)} />
          <span>I'm 18 or older.</span></label>
        <label className="check"><input type="checkbox" checked={terms} onChange={(e) => setTerms(e.target.checked)} />
          <span>I accept the <Link to="/about">terms</Link>. I ride at my own risk and I'll respect lots, hosts and the people around us.</span></label>

        <label className="check"><input type="checkbox" checked={findable} onChange={(e) => setFindable(e.target.checked)} />
          <span>Let riders find me by searching my handle. <span className="muted">Off: only people who know your exact @handle or scan your code can add you. You can change this any time in Privacy.</span></span></label>

        {create.error && <p className="error" role="alert">{errText(create.error)}</p>}
        <button className="btn paint block" disabled={!handleOk || !home || !adult || !terms || create.isPending}
          onClick={() => home && create.mutate({ handle, homePlaceId: home.place_id, homeLabel: home.label, findable })}>
          Let's ride
        </button>
        <button className="link-btn small" onClick={() => supabase.auth.signOut()}>Sign out</button>
      </main>
    </div>
  )
}
