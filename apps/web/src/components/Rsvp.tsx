// RSVP control. Going/Maybe on an event with house rules asks the rider to acknowledge them first
// (the database enforces this too — see fn_submit_rsvp in 006_decorum.sql).
import { useRef, useState } from 'react'
import { useRsvp } from '../lib/api'
import { errText } from '../lib/format'
import type { RsvpResponse } from '../lib/supabase'

const OPTIONS: { k: RsvpResponse; label: string }[] = [
  { k: 'going', label: '✓ Going' }, { k: 'maybe', label: '– Maybe' }, { k: 'not_going', label: '✕ Out' }
]

export function RsvpControl(props: {
  eventId: string; current?: RsvpResponse | null; houseRules?: string | null; acknowledged?: boolean | null; disabled?: boolean
}) {
  const rsvp = useRsvp()
  const dialog = useRef<HTMLDialogElement>(null)
  const [pending, setPending] = useState<RsvpResponse | null>(null)
  const [err, setErr] = useState<string | null>(null)

  const submit = (response: RsvpResponse, ackRules = false) => {
    setErr(null)
    rsvp.mutate({ eventId: props.eventId, response, ackRules }, { onError: (e) => setErr(errText(e)) })
  }
  const choose = (k: RsvpResponse) => {
    if (k !== 'not_going' && props.houseRules?.trim() && !props.acknowledged) {
      setPending(k); dialog.current?.showModal(); return
    }
    submit(k)
  }

  const current = props.current === 'waitlist' ? 'going' : props.current
  return (
    <>
      <div className="seg rsvp" role="group" aria-label="RSVP">
        {OPTIONS.map((o) => (
          <button key={o.k} data-k={o.k} aria-pressed={current === o.k} disabled={props.disabled || rsvp.isPending} onClick={() => choose(o.k)}>
            {o.label}
          </button>
        ))}
      </div>
      {props.current === 'waitlist' && <p className="small muted" style={{ margin: 0 }}>You're on the waitlist. You'll move up automatically if a spot opens.</p>}
      {err && <p className="error" role="alert">{err}</p>}
      <dialog ref={dialog} aria-labelledby="rules-title">
        <h2 id="rules-title" className="marker" style={{ margin: '0 0 8px', fontSize: 24 }}>House rules</h2>
        <p style={{ whiteSpace: 'pre-wrap', margin: '0 0 16px' }}>{props.houseRules}</p>
        <div className="stack">
          <button className="btn paint block" onClick={() => { dialog.current?.close(); if (pending) submit(pending, true) }}>I'll follow these</button>
          <button className="btn block" onClick={() => dialog.current?.close()}>Not now</button>
        </div>
      </dialog>
    </>
  )
}
