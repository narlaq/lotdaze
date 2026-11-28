// A chat. Rules the UI follows (the database enforces the important ones):
//  - no forward / share / copy: message text can't be selected, and there is no share action
//  - spot drops (kind 'location') arrive only when the reader may see the event's spot
//  - event chats go read-only after the event, then disappear (see 007_messaging.sql)
import { useEffect, useRef, useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { BackIcon, LockIcon, PinIcon, SendIcon } from '../components/Icons'
import { RsvpControl } from '../components/Rsvp'
import { TypeSticker } from '../components/Street'
import { deleteMessage, markRead, reportMessage, useEvent, useEventConversationId, useFriends, useMe, useSendMessage, useThread, type ThreadMessage } from '../lib/api'
import { errText, fmtDay, fmtDayTime } from '../lib/format'
import { supabase } from '../lib/supabase'
import { eventToken, parseMessage } from '../lib/tokens'
import { useQuery, useQueryClient } from '@tanstack/react-query'

export function EventThread() {
  const { id = '' } = useParams()
  const conv = useEventConversationId(id)
  if (conv.isLoading) return <main className="page no-tabs"><p className="muted">Loading…</p></main>
  if (!conv.data) return <main className="page no-tabs"><p className="muted">RSVP going or maybe to join this chat.</p><Link to={`/e/${id}`} className="btn">Back to event</Link></main>
  return <Thread conversationId={conv.data} backTo={`/e/${id}`} />
}

export function ThreadRoute() {
  const { id = '' } = useParams()
  return <Thread conversationId={id} backTo="/messages" />
}

function Thread({ conversationId, backTo }: { conversationId: string; backTo: string }) {
  const nav = useNavigate()
  const qc = useQueryClient()
  const { data: me } = useMe()
  const { data, isLoading, error } = useThread(conversationId)
  const send = useSendMessage(conversationId)
  const [text, setText] = useState('')
  const [picker, setPicker] = useState<'@' | '#' | null>(null)
  const [open, setOpen] = useState<string | null>(null)
  const [err, setErr] = useState<string | null>(null)
  const end = useRef<HTMLDivElement>(null)

  // Live updates: RLS decides which new messages this rider receives.
  useEffect(() => {
    const ch = supabase.channel(`conv:${conversationId}`)
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'message', filter: `conversation_id=eq.${conversationId}` },
        () => qc.invalidateQueries({ queryKey: ['thread', conversationId] }))
      .subscribe()
    return () => { supabase.removeChannel(ch) }
  }, [conversationId, qc])

  useEffect(() => {
    end.current?.scrollIntoView({ block: 'end' })
    markRead(conversationId).then(() => qc.invalidateQueries({ queryKey: ['conversations'] }))
  }, [data?.messages.length, conversationId, qc])

  if (isLoading) return <main className="page no-tabs"><p className="muted">Loading…</p></main>
  if (error || !data?.conv) return <main className="page no-tabs"><p className="muted">This chat isn’t available anymore.</p><button className="btn" onClick={() => nav(backTo)}>Back</button></main>

  const c = data.conv
  const readOnly = !!c.is_read_only
  const strip = c.kind === 'event'
    ? `Riders going only · no forwarding${c.disappears_at ? ` · disappears ${fmtDay(c.disappears_at)}` : ''}`
    : c.kind === 'crew' ? 'Crew only · no forwarding' : 'Just you two · no forwarding'

  const submit = () => {
    const body = text.trim()
    if (!body) return
    setErr(null)
    send.mutate({ body }, { onSuccess: () => setText(''), onError: (e) => setErr(errText(e)) })
  }
  const respond = async (accept: boolean) => {
    await supabase.rpc('fn_respond_dm_request', { p_conv: conversationId, p_accept: accept })
    qc.invalidateQueries()
  }

  return (
    <div className="chat">
      <header>
        <Link to={backTo} className="icon-btn" style={{ border: 0 }} aria-label="Back"><BackIcon size={20} /></Link>
        <div className="grow"><b className="tag md" style={{ display: 'block' }}>{c.title}</b>
          <span className="tiny muted">{c.kind === 'event' ? 'Event chat' : c.kind === 'crew' ? 'Crew chat' : 'Direct message'}</span></div>
      </header>
      <div className="strip"><LockIcon size={14} /><span>{strip}</span></div>

      <div className="msgs">
        {c.is_incoming_request && (
          <div className="card stack">
            <b>Message request</b>
            <span className="small muted">They can't send more until you accept. Declining doesn't tell them anything else.</span>
            <div className="row"><button className="btn paint grow" onClick={() => respond(true)}>Accept</button>
              <button className="btn grow" onClick={() => respond(false)}>Decline</button></div>
          </div>
        )}
        {data.messages.map((m) => (
          <Message key={m.message_id} m={m} mine={m.sender_id === me?.rider_id} open={open === m.message_id}
            onToggle={() => setOpen(open === m.message_id ? null : m.message_id)}
            onDone={() => { setOpen(null); qc.invalidateQueries({ queryKey: ['thread', conversationId] }) }} />
        ))}
        {readOnly && <p className="small muted center">This chat is read-only now that the event is over.</p>}
        <div ref={end} />
      </div>

      {err && <p className="error" style={{ margin: '0 10px 6px' }} role="alert">{err}</p>}
      {picker && <Picker kind={picker} onPick={(t) => { setText((x) => (x ? x + ' ' : '') + t + ' '); setPicker(null) }} onClose={() => setPicker(null)} />}
      {!readOnly && !c.is_incoming_request && (
        <footer>
          <button className="icon-btn" style={{ border: 0, fontWeight: 800, fontSize: 19 }} aria-label="Mention a rider" onClick={() => setPicker('@')}>@</button>
          <button className="icon-btn" style={{ border: 0, fontWeight: 800, fontSize: 19 }} aria-label="Link an event" onClick={() => setPicker('#')}>#</button>
          <label htmlFor="composer" className="visually-hidden">Message</label>
          <input id="composer" className="input grow" style={{ borderRadius: 999, height: 44 }} value={text} maxLength={4000}
            onChange={(e) => setText(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') submit() }} placeholder="Message…" />
          <button className="icon-btn" style={{ borderRadius: '50%', background: 'var(--paint)', color: 'var(--paint-ink)', border: 0 }}
            aria-label="Send" onClick={submit} disabled={send.isPending}><SendIcon size={18} /></button>
        </footer>
      )}
    </div>
  )
}

function Message({ m, mine, open, onToggle, onDone }: { m: ThreadMessage; mine: boolean; open: boolean; onToggle: () => void; onDone: () => void }) {
  if (m.kind === 'system') return <p className="small muted center" style={{ margin: 0 }}>{m.body}</p>
  const act = async (fn: () => Promise<void>) => { try { await fn() } finally { onDone() } }
  return (
    <div className={`msg ${mine ? 'me' : ''}`}>
      {!mine && <p className="who">{m.handle ?? 'rider'}</p>}
      <div className="row" style={{ gap: 4, alignItems: 'flex-end', flexDirection: mine ? 'row-reverse' : 'row' }}>
        <div className={`bubble ${m.kind === 'location' ? 'spot' : ''}`}>
          {m.kind === 'location' && <b className="row" style={{ gap: 4, marginBottom: 2 }}><PinIcon size={14} />Spot drop</b>}
          {parseMessage(m.body).map((p, i) =>
            p.kind === 'text' ? <span key={i}>{p.text}</span>
            : p.kind === 'rider' ? <span key={i} className="chip">@{p.handle}</span>
            : <EventChip key={i} id={p.id} />)}
        </div>
        <button className="link-btn" onClick={onToggle} aria-expanded={open} aria-label="Message options"
          style={{ textDecoration: 'none', color: 'var(--soft)', minHeight: 32, fontWeight: 900 }}>···</button>
      </div>
      {open && (
        <div className="row" role="menu" aria-label="Message options" style={{ gap: 6, marginTop: 6 }}>
          {!mine && <button role="menuitem" className="btn" style={{ minHeight: 36, borderRadius: 999, fontSize: 13, background: 'var(--stop-soft)', color: 'var(--stop)', border: 0 }}
            onClick={() => { if (confirm('Report this message to moderators?')) act(() => reportMessage(m.message_id, 'other')) }}>Report</button>}
          {mine && <button role="menuitem" className="btn" style={{ minHeight: 36, borderRadius: 999, fontSize: 13 }}
            onClick={() => act(() => deleteMessage(m.message_id))}>Delete</button>}
          <span className="tiny muted">No forward, share or copy.</span>
        </div>
      )}
    </div>
  )
}

function EventChip({ id }: { id: string }) {
  const { data, isLoading } = useEvent(id)
  if (isLoading) return <span className="chip">#…</span>
  if (!data) return <span className="chip">#event unavailable</span>
  const { card, decorum } = data
  return (
    <span className="card event-chip" style={{ display: 'block', userSelect: 'auto' }}>
      <span className="row" style={{ gap: 8 }}><TypeSticker code={card.event_type_code} name={card.event_type} />
        <span className="tiny muted">{fmtDayTime(card.starts_at!)}</span></span>
      <Link to={`/e/${id}`} style={{ display: 'block', margin: '6px 0', fontWeight: 800, textDecoration: 'none', color: 'var(--ink)' }}># {card.title}</Link>
      <RsvpControl eventId={id} current={card.my_response} houseRules={card.house_rules} acknowledged={decorum?.i_acknowledged_rules} />
    </span>
  )
}

function Picker({ kind, onPick, onClose }: { kind: '@' | '#'; onPick: (token: string) => void; onClose: () => void }) {
  const friends = useFriends()
  const events = useQuery({
    queryKey: ['picker-events'], enabled: kind === '#',
    queryFn: async () => (await supabase.from('vw_upcoming_events').select('event_id, title, starts_at').limit(20)).data ?? []
  })
  const items = kind === '@'
    ? (friends.data ?? []).map((f) => ({ key: f.rider_id!, label: '@' + f.handle, token: '@' + f.handle }))
    : (events.data ?? []).map((e) => ({ key: e.event_id!, label: `${e.title} · ${fmtDay(e.starts_at!)}`, token: eventToken(e.event_id!) }))
  return (
    <div className="card" style={{ margin: '0 10px 6px', maxHeight: 220, overflowY: 'auto', padding: 0 }}>
      <div className="row" style={{ padding: '6px 12px', borderBottom: '1px solid var(--line)' }}>
        <b className="grow small">{kind === '@' ? 'Mention a friend' : 'Link an event'}</b>
        <button className="link-btn small" onClick={onClose}>Close</button>
      </div>
      {items.length === 0 && <p className="small muted" style={{ margin: 12 }}>{kind === '@' ? 'No friends yet.' : 'No upcoming events you can see.'}</p>}
      {items.map((i) => (
        <button key={i.key} onClick={() => onPick(i.token)} style={{ display: 'block', width: '100%', textAlign: 'left', minHeight: 44, padding: '0 12px', border: 0, borderBottom: '1px solid var(--line)', background: 'var(--surface)', cursor: 'pointer', fontWeight: 700 }}>{i.label}</button>
      ))}
    </div>
  )
}
