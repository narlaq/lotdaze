// Small pieces shared by the Proper BoltStack screens: stage badges, the logged → witnessed → stamped
// steps, an accomplishment's heading, a share link with its QR code, and a two-tap button for
// decisions that can't be undone (voiding, approving a move).
import { useEffect, useState, type ReactNode } from 'react'
import QRCode from 'qrcode'
import { WasherIcon, listNo } from './Washer'

const STAGE: Record<string, [string, string]> = {
  logged: ['Logged', ''],
  witnessed: ['Witnessed', 'warn'],
  proper: ['Proper', 'ok'],
  voided: ['Voided', 'bad']
}
export function StageBadge({ stage }: { stage: string }) {
  const [label, cls] = STAGE[stage] ?? [stage, '']
  return <span className={`badge ${cls}`}>{label}</span>
}

/** Where an award stands: logged → witnessed (n of m) → stamped. */
export function StageSteps({ stage, count, needed, serial }: { stage: string; count: number; needed: number; serial?: string | null }) {
  const witnessed = stage === 'witnessed' || stage === 'proper'
  const step = (done: boolean, label: ReactNode) => (
    <li className={`pbs-step${done ? ' done' : ''}`}><span className="pbs-dot" aria-hidden>{done ? '✓' : ''}</span>{label}</li>
  )
  return (
    <ol className="pbs-steps" aria-label="Progress">
      {step(true, 'Logged')}
      {step(witnessed, <>Witnessed <span className="muted">({Math.min(count, needed)} of {needed})</span></>)}
      {step(stage === 'proper', serial ? <>Stamped <b>{serial}</b></> : 'Stamped')}
    </ol>
  )
}

export function AwardHead({ number, vibe, color, capstone, name, size = 56 }: {
  number?: number | null; vibe?: string | null; color?: string | null; capstone?: boolean | null; name: string; size?: number
}) {
  return (
    <div className="row" style={{ gap: 14, alignItems: 'center' }}>
      <WasherIcon color={color} size={size} title={vibe ?? undefined} />
      <div className="grow" style={{ minWidth: 0 }}>
        <span className="washer-kicker">{listNo(number)}{number ? ' · ' : ''}{vibe}{capstone ? ' · capstone' : ''}</span>
        <h1 className="washer-title">{name}</h1>
      </div>
    </div>
  )
}

/** A link to send, its QR code (drawn on the phone, nothing sent anywhere), Share and Copy buttons. */
export function ShareLink({ url, title, text }: { url: string; title: string; text: string }) {
  const [svg, setSvg] = useState('')
  const [copied, setCopied] = useState(false)
  useEffect(() => {
    QRCode.toString(url, { type: 'svg', margin: 1, errorCorrectionLevel: 'M', color: { dark: '#1B1C1E', light: '#FFFFFF' } })
      .then(setSvg).catch(() => setSvg(''))
  }, [url])
  const canShare = typeof navigator !== 'undefined' && 'share' in navigator
  return (
    <div className="stack center" style={{ alignItems: 'center' }}>
      {svg && <div role="img" aria-label="QR code for the link" style={{ width: 'min(60vw, 220px)', background: '#fff', borderRadius: 12, padding: 8 }}
        dangerouslySetInnerHTML={{ __html: svg }} />}
      <div className="row" style={{ width: '100%' }}>
        {canShare && <button type="button" className="btn paint grow" onClick={() => navigator.share({ title, text, url }).catch(() => undefined)}>Share link</button>}
        <button type="button" className="btn grow" onClick={() => navigator.clipboard?.writeText(url).then(() => { setCopied(true); setTimeout(() => setCopied(false), 2000) })}>
          {copied ? 'Copied ✓' : 'Copy link'}
        </button>
      </div>
    </div>
  )
}

/** First tap arms it, second tap does it. For things that can't be taken back. */
export function TwoTap({ label, armed, onConfirm, disabled, className = 'btn' }: {
  label: string; armed: string; onConfirm: () => void; disabled?: boolean; className?: string
}) {
  const [on, setOn] = useState(false)
  useEffect(() => { if (!on) return; const t = setTimeout(() => setOn(false), 4000); return () => clearTimeout(t) }, [on])
  return (
    <button type="button" className={`${className}${on ? ' armed' : ''}`} disabled={disabled}
      onClick={() => { if (on) { setOn(false); onConfirm() } else setOn(true) }}>
      {on ? armed : label}
    </button>
  )
}

/** "Today" as YYYY-MM-DD in the phone's time zone (for date inputs). */
export function todayLocal() {
  const d = new Date()
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
}
