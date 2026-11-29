// Passwordless sign-in. One email carries a sign-in code (best on phones / the installed app) and a
// link (backup). Both use Supabase's signInWithOtp; the code is checked with verifyOtp.
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { Title } from '../components/Street'
import { ThemeToggle } from '../components/ThemeToggle'
import { errText } from '../lib/format'
import { supabase } from '../lib/supabase'

// Supabase's code length is a per-project setting (Auth → Email → Email OTP Length; this project uses 8).
// Accept the whole allowed range so changing that setting never breaks sign-in.
const CODE_MIN = 6
const CODE_MAX = 10

export function SignIn() {
  const [email, setEmail] = useState('')
  const [sent, setSent] = useState(false)
  const [code, setCode] = useState('')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<string | null>(null)

  const send = async () => {
    setBusy(true); setErr(null)
    const { error } = await supabase.auth.signInWithOtp({ email: email.trim(), options: { emailRedirectTo: window.location.origin } })
    setBusy(false)
    if (error) setErr(errText(error)); else setSent(true)
  }
  const verify = async () => {
    setBusy(true); setErr(null)
    const { error } = await supabase.auth.verifyOtp({ email: email.trim(), token: code.trim(), type: 'email' })
    setBusy(false)
    if (error) setErr(errText(error))     // success: the auth listener in App moves us on
  }

  return (
    <div className="app">
      <div className="row" style={{ justifyContent: 'flex-end', padding: '16px 16px 0' }}><ThemeToggle /></div>
      <main className="page no-tabs" style={{ paddingTop: 32 }}>
        <Title size="xl" spray={260}>LotDaze</Title>
        <p className="muted" style={{ margin: '4px 0 24px', fontSize: 15 }}>Lot days, ride outs and wrench nights with your people. Done right.</p>

        {!sent ? (
          <form className="stack" onSubmit={(e) => { e.preventDefault(); send() }}>
            <h2 className="marker" style={{ margin: 0, fontSize: 26 }}>Sign in</h2>
            <label className="field">
              <span className="small muted">Email</span>
              <input className="input" type="email" required autoComplete="email" inputMode="email"
                value={email} onChange={(e) => setEmail(e.target.value)} placeholder="you@example.com" />
            </label>
            <button className="btn paint block" disabled={busy || !email.includes('@')}>Send my code</button>
            <p className="small muted" style={{ margin: 0 }}>No password. We email you a code each time.</p>
          </form>
        ) : (
          <form className="stack" onSubmit={(e) => { e.preventDefault(); verify() }}>
            <h2 className="marker" style={{ margin: 0, fontSize: 26 }}>Check your email</h2>
            <p className="small muted" style={{ margin: 0 }}>We sent a sign-in code to <b style={{ color: 'var(--ink)' }}>{email}</b>.</p>
            <label className="field">
              <span className="label" style={{ margin: 0 }}>Sign-in code</span>
              <input className="input" style={{ height: 56, fontSize: 26, fontWeight: 800, letterSpacing: '.25em', textAlign: 'center' }}
                inputMode="numeric" autoComplete="one-time-code" maxLength={CODE_MAX} pattern={`[0-9]{${CODE_MIN},${CODE_MAX}}`} required
                value={code} onChange={(e) => setCode(e.target.value.replace(/\D/g, '').slice(0, CODE_MAX))} />
            </label>
            <button className="btn paint block" disabled={busy || code.length < CODE_MIN}>Sign in</button>
            <p className="small muted center" style={{ margin: 0 }}>Reading this on your phone? The link in the email works too.</p>
            <div className="row" style={{ justifyContent: 'center', gap: 18 }}>
              <button type="button" className="link-btn" onClick={send} disabled={busy}>Resend code</button>
              <button type="button" className="link-btn" onClick={() => { setSent(false); setCode('') }}>Use a different email</button>
            </div>
          </form>
        )}
        {err && <p className="error" role="alert">{err}</p>}

        <div style={{ flex: 1 }} />
        <div className="row small muted">
          <span className="sticker" style={{ background: 'var(--stop)', color: 'var(--onfill)', transform: 'rotate(-5deg)' }}>18+</span>
          <span className="grow">For grown adults. Ride at your own risk.</span>
          <Link to="/about" className="tiny">About</Link>
        </div>
      </main>
    </div>
  )
}
