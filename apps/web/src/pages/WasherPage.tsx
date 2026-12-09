// Public washer page: /pbs/w/<serial> — what a washer's QR code will open. Works signed out
// (fn_pbs_washer, 025/026). Says VALID or VOIDED, what it was earned for, by whom, when, and shows the
// washer's photos: the front (laser engraved, photographed as it's made) and the back (stamped: date and
// initials). Both optional. Stampers can add either; the holder can add the back. Photos are stored in
// Cloudflare R2 through the Worker (worker/washers.ts). Shows both dates (accomplishment and stamping,
// 027) and the stamper's initials — the same initials that are stamped on the back.
import { useRef, useState } from 'react'
import { Link, useParams } from 'react-router-dom'
import { PhotoViewer } from '../components/PhotoViewer'
import { Challenge } from './AwardPage'
import { EmptyState } from '../components/Street'
import { WasherIcon, listNo } from '../components/Washer'
import { useRemoveWasherPhoto, useUploadWasherPhoto, useWasher, useWasherPhotoRights, washerPhotoSrc } from '../lib/api'
import { errText, fmtDate, fmtDateOnly } from '../lib/format'

const MATERIAL: Record<string, string> = { steel: 'Steel washer', printed: '3D-printed washer', other: 'Washer' }

export function WasherPage() {
  const { serial = '' } = useParams()
  const q = useWasher(serial)
  const rights = useWasherPhotoRights(serial)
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
          <span className="washer-kicker">{listNo(w.accomplishment_number)}{w.accomplishment_number ? ' · ' : ''}{w.vibe}{w.is_capstone ? ' · capstone' : ''}</span>
          <h1 className="washer-title">{w.accomplishment}</h1>
        </div>
      </div>
      {w.accomplishment_description && <p style={{ margin: 0 }}>{w.accomplishment_description}</p>}

      <section className="card stack small" aria-label="Record">
        <div>Earned by <Link to={`/pbs/${w.holder_code}`} style={{ fontWeight: 800 }}>{w.holder_name}</Link> <span className="muted">({w.holder_code})</span></div>
        <div>Done {w.performed_on ? fmtDateOnly(w.performed_on) : ''}{w.area ? ` · ${w.area}` : ''}</div>
        <div>Witnessed by {w.witness_count} {Number(w.witness_count) === 1 ? 'rider' : 'riders'}</div>
        <div>Stamped {w.stamped_on ? fmtDateOnly(w.stamped_on) : ''}{w.stamper_initials ? ` by ${w.stamper_initials}` : ''} · {MATERIAL[w.material ?? 'steel'] ?? 'Washer'}</div>
        {w.evidence_guidance && <div className="muted">Proof for this one: {w.evidence_guidance}</div>}
        {voided && <div style={{ color: 'var(--stop)', fontWeight: 700 }}>This proper was challenged and voided. The washer no longer counts.</div>}
      </section>

      <section aria-label="Photos" className="stack">
        <h2 className="label">The washer</h2>
        <div className="row" style={{ gap: 10, alignItems: 'stretch' }}>
          <PhotoSlot serial={w.serial!} kind="engraved" label="Front · engraved" path={w.engraved_photo_path} at={w.engraved_photo_at}
            canEdit={!!rights.data?.can_engraved} />
          <PhotoSlot serial={w.serial!} kind="stamped" label="Back · stamped" path={w.stamped_photo_path} at={w.stamped_photo_at}
            canEdit={!!rights.data?.can_stamped} />
        </div>
      </section>

      {rights.data && !voided && <Challenge serial={w.serial!} />}
      <p className="tiny muted" style={{ margin: 0 }}>
        Proper BoltStack keeps a tamper-evident record of every proper. A serial that doesn’t open a page here isn’t one of ours.
      </p>
      <div className="row" style={{ justifyContent: 'space-between' }}>
        <Link to="/pbs/list" className="small">The whole list</Link>
        <Link to="/" className="small">LotDaze</Link>
      </div>
    </main>
  )
}

function PhotoSlot({ serial, kind, label, path, at, canEdit }: {
  serial: string; kind: 'engraved' | 'stamped'; label: string; path?: string | null; at?: string | null; canEdit: boolean
}) {
  const [open, setOpen] = useState(false)
  const input = useRef<HTMLInputElement>(null)
  const upload = useUploadWasherPhoto()
  const remove = useRemoveWasherPhoto()
  const src = washerPhotoSrc(path)
  const caption = `${serial} · ${label.toLowerCase()}`
  const busy = upload.isPending || remove.isPending
  const err = upload.error ?? remove.error
  return (
    <figure className="washer-photo grow">
      {src
        ? <button type="button" onClick={() => setOpen(true)} aria-label={`See the ${kind} photo`}><img src={src} alt={caption} loading="lazy" /></button>
        : <div className="washer-photo-empty" aria-label={`No ${kind} photo yet`}><WasherIcon size={44} /><span>{busy ? 'Uploading…' : 'No photo yet'}</span></div>}
      <figcaption className="tiny"><b>{label}</b>{at && src ? <span className="muted"> · {fmtDate(at)}</span> : null}</figcaption>
      {canEdit && (
        <>
          <input ref={input} type="file" accept="image/*" hidden
            onChange={(e) => { const f = e.target.files?.[0]; e.target.value = ''; if (f) upload.mutate({ serial, kind, file: f }) }} />
          <div className="row" style={{ gap: 6 }}>
            <button type="button" className="btn grow" style={{ minHeight: 36, fontSize: 13 }} disabled={busy} onClick={() => input.current?.click()}>
              {upload.isPending ? 'Uploading…' : src ? 'Replace' : 'Add photo'}
            </button>
            {src && <button type="button" className="link-btn small" disabled={busy}
              onClick={() => { if (confirm('Take this photo down? It stays in the washer’s history.')) remove.mutate({ serial, kind }) }}>Remove</button>}
          </div>
          {err && <span className="tiny error" role="alert">{errText(err)}</span>}
        </>
      )}
      {src && <PhotoViewer src={src} caption={caption} open={open} onClose={() => setOpen(false)} />}
    </figure>
  )
}
