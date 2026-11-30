// Public washer page: /pbs/w/<serial> — what a washer's QR code will open. Works signed out
// (fn_pbs_washer, 025). Says VALID or VOIDED, what it was earned for, by whom, when, and shows the
// washer's photos: the clean engraved washer, and the washer after it was stamped. Both optional; until
// the `washers` storage bucket exists the slots stay empty. No stamper name (it would reveal staff).
import { useState } from 'react'
import { Link, useParams } from 'react-router-dom'
import { PhotoViewer } from '../components/PhotoViewer'
import { EmptyState } from '../components/Street'
import { WasherIcon, listNo } from '../components/Washer'
import { useWasher, washerPhotoSrc } from '../lib/api'
import { errText, fmtDate } from '../lib/format'

const MATERIAL: Record<string, string> = { steel: 'Steel washer', printed: '3D-printed washer', other: 'Washer' }

export function WasherPage() {
  const { serial = '' } = useParams()
  const q = useWasher(serial)
  const w = q.data
  if (q.isLoading) return <main className="page no-tabs"><p className="muted">Loading…</p></main>
  if (q.error) return <main className="page no-tabs"><p className="error">{errText(q.error)}</p></main>
  if (!w) return (
    <main className="page no-tabs">
      <EmptyState scrawl="no such washer" title={`Nothing stamped as ${serial.toUpperCase()}`}>
        <p className="muted small">Check the serial on the washer. Serials look like PBS-0043.</p>
      </EmptyState>
      <Link to="/" className="small">LotDaze</Link>
    </main>
  )
  const voided = w.status === 'voided'
  return (
    <main className="page no-tabs">
      <section className={`washer-verdict ${voided ? 'bad' : 'ok'}`} aria-label="Status">
        <span className="washer-serial">{w.serial}</span>
        <b>{voided ? `VOIDED ${w.voided_at ? fmtDate(w.voided_at) : ''}` : '✓ VALID PROPER'}</b>
      </section>

      <div className="row" style={{ gap: 14, alignItems: 'center' }}>
        <WasherIcon color={w.vibe_color} size={64} title={w.vibe ?? undefined} />
        <div className="grow" style={{ minWidth: 0 }}>
          <span className="washer-kicker">{listNo(w.accomplishment_number)}{w.accomplishment_number ? ' · ' : ''}{w.vibe}</span>
          <h1 className="washer-title">{w.accomplishment}</h1>
        </div>
      </div>
      {w.accomplishment_description && <p style={{ margin: 0 }}>{w.accomplishment_description}</p>}

      <section className="card stack small" aria-label="Record">
        <div>Earned by <Link to={`/pbs/${w.holder_code}`} style={{ fontWeight: 800 }}>{w.holder_name}</Link> <span className="muted">({w.holder_code})</span></div>
        <div>Done {fmtDate(w.performed_at)}{w.area ? ` · ${w.area}` : ''}</div>
        <div>Witnessed by {w.witness_count} {Number(w.witness_count) === 1 ? 'rider' : 'riders'}</div>
        <div>Stamped {fmtDate(w.stamped_at)} · {MATERIAL[w.material ?? 'steel'] ?? 'Washer'}</div>
        {w.evidence_guidance && <div className="muted">Proof for this one: {w.evidence_guidance}</div>}
        {voided && <div style={{ color: 'var(--stop)', fontWeight: 700 }}>This proper was challenged and voided. The washer no longer counts.</div>}
      </section>

      <section aria-label="Photos" className="stack">
        <h2 className="label">The washer</h2>
        <div className="row" style={{ gap: 10, alignItems: 'stretch' }}>
          <PhotoSlot label="Engraved" path={w.engraved_photo_path} at={w.engraved_photo_at} caption={`${w.serial} · engraved`} />
          <PhotoSlot label="Stamped" path={w.stamped_photo_path} at={w.stamped_photo_at} caption={`${w.serial} · stamped`} />
        </div>
      </section>

      <p className="tiny muted" style={{ margin: 0 }}>
        Proper BoltStack keeps a tamper-evident record of every proper. A serial that doesn’t open a page here isn’t one of ours.
      </p>
      <Link to="/" className="small">LotDaze</Link>
    </main>
  )
}

function PhotoSlot({ label, path, at, caption }: { label: string; path?: string | null; at?: string | null; caption: string }) {
  const [open, setOpen] = useState(false)
  const src = washerPhotoSrc(path)
  return (
    <figure className="washer-photo grow">
      {src
        ? <button type="button" onClick={() => setOpen(true)} aria-label={`See the ${label.toLowerCase()} photo`}><img src={src} alt={caption} loading="lazy" /></button>
        : <div className="washer-photo-empty" aria-label={`No ${label.toLowerCase()} photo yet`}><WasherIcon size={44} /><span>No photo yet</span></div>}
      <figcaption className="tiny"><b>{label}</b>{at && src ? <span className="muted"> · {fmtDate(at)}</span> : null}</figcaption>
      {src && <PhotoViewer src={src} caption={caption} open={open} onClose={() => setOpen(false)} />}
    </figure>
  )
}
