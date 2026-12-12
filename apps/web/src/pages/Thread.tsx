// A chat. Rules the UI follows (the database enforces the important ones):
//  - no forward / share / copy: message text can't be selected, and there is no share action
//  - spot drops (kind 'location') arrive only when the reader may see the event's spot
//  - event chats go read-only after the event, then disappear (see 007_messaging.sql)
//  - quotes only point at a message in the same chat (023); the quote is drawn from the original,
//    so a reader who can't see the original sees "Original message unavailable"
// Layout: the chat fills the visible screen (above the phone keyboard), the composer stays at the
// bottom, and only the message list scrolls.
import { useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { BackIcon, CloseIcon, LockIcon, PinIcon, SendIcon } from '../components/Icons'
import { RsvpControl } from '../components/Rsvp'
import { TypeSticker } from '../components/Street'
import { ReportForm } from '../components/Report'
import { deleteMessage, markRead, useEvent, useEventConversationId, useFriends, useMe, useSendMessage, useSetMuted, useThread, type ThreadMessage } from '../lib/api'
import { errText, fmtDay, fmtDayTime } from '../lib/format'
import { supabase } from '../lib/supabase'
import { eventLabel, parseMessage, snippet, stillLinked, toSendable, unlink, type LinkedEvent } from '../lib/tokens'
import { enterSends, hasTouchKeyboard } from '../lib/composer'
import { useQuery, useQueryClient } from '@tanstack/react-query'

export function EventThread() {
  const { id = '' } = useParams()
  const conv = useEventConversationId(id)
  if (conv.isLoading) return <main className="page no-tabs"><p className="muted">Loading…</p></main>
  if (!conv.data) return <main className="page no-tabs"><p className="muted">RSVP going or maybe to join this chat.</p><Link to={`/e/${id}`} className="btn">Back to event</Link></main>
  return <Thread key={conv.data} conversationId={conv.data} backTo={`/e/${id}`} />
}

export function ThreadRoute() {
  const { id = '' } = useParams()
  return <Thread key={id} conversationId={id} backTo="/messages" />
}

/** The part of the screen that's actually visible (shrinks when the phone keyboard opens). */
function useVisibleViewport() {
  const [box, setBox] = useState<{ height: number; top: number } | null>(null)
  useEffect(() => {
    const vv = window.visualViewport
    if (!vv) return
    const on = () => setBox({ height: vv.height, top: vv.offsetTop })
    on()
    vv.addEventListener('resize', on)
    vv.addEventListener('scroll', on)
    return () => { vv.removeEventListener('resize', on); vv.removeEventListener('scroll', on) }
  }, [])
  return box
}

function Thread({ conversationId, backTo }: { conversationId: string; backTo: string }) {
  const nav = useNavigate()
  const qc = useQueryClient()
  const { data: me } = useMe()
  const { data, isLoading, error } = useThread(conversationId)
  const send = useSendMessage(conversationId)
  const [text, setText] = useState('')
  const [quote, setQuote] = useState<ThreadMessage | null>(null)
  const [picker, setPicker] = useState<'@' | '#' | null>(null)
  const [linked, setLinked] = useState<LinkedEvent[]>([])   // event names in the box and the events they mean
  const [open, setOpen] = useState<string | null>(null)
  const [err, setErr] = useState<string | null>(null)
  const [unseen, setUnseen] = useState(0)
  const [flash, setFlash] = useState<string | null>(null)
  const list = useRef<HTMLDivElement>(null)
  const box = useRef<HTMLTextAreaElement>(null)
  const atBottom = useRef(true)
  const lastCount = useRef(0)
  const view = useVisibleViewport()
  const [touch] = useState(hasTouchKeyboard)

  // Live updates: RLS decides which new messages this rider receives.
  useEffect(() => {
    const ch = supabase.channel(`conv:${conversationId}`)
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'message', filter: `conversation_id=eq.${conversationId}` },
        () => qc.invalidateQueries({ queryKey: ['thread', conversationId] }))
      .subscribe()
    return () => { supabase.removeChannel(ch) }
  }, [conversationId, qc])

  const toBottom = useCallback(() => {
    const el = list.current
    if (el) el.scrollTop = el.scrollHeight
    atBottom.current = true
    setUnseen(0)
  }, [])

  // New messages: follow along only if you're already at the bottom (or you sent it). If you've
  // scrolled up to read, stay put and show "N new".
  const count = data?.messages.length ?? 0
  useLayoutEffect(() => {
    if (!count) return
    const added = count - lastCount.current
    const first = lastCount.current === 0
    lastCount.current = count
    const mineLast = data?.messages[count - 1]?.sender_id === me?.rider_id
    if (first || atBottom.current || mineLast) toBottom()
    else if (added > 0) setUnseen((n) => n + added)
  }, [count, data?.messages, me?.rider_id, toBottom])

  useEffect(() => {
    if (count) markRead(conversationId).then(() => qc.invalidateQueries({ queryKey: ['conversations'] }))
  }, [count, conversationId, qc])

  // The keyboard opening shrinks the list; keep the latest message in view if you were at the bottom.
  useEffect(() => { if (atBottom.current) toBottom() }, [view?.height, toBottom])

  // The box grows with what you type, up to about six lines, then scrolls.
  useLayoutEffect(() => {
    const el = box.current
    if (!el) return
    el.style.height = 'auto'
    el.style.height = `${Math.min(el.scrollHeight, 150)}px`
  }, [text])

  if (isLoading) return <main className="page no-tabs"><p className="muted">Loading…</p></main>
  if (error || !data?.conv) return <main className="page no-tabs"><p className="muted">This chat isn’t available anymore.</p><button className="btn" onClick={() => nav(backTo)}>Back</button></main>

  const c = data.conv
  const readOnly = !!c.is_read_only
  const strip = c.kind === 'event'
    ? `Riders going only · no forwarding${c.disappears_at ? ` · disappears ${fmtDay(c.disappears_at)}` : ''}`
    : c.kind === 'crew' ? 'Crew only · no forwarding' : 'Just you two · no forwarding'
  const byId = new Map(data.messages.map((m) => [m.message_id, m]))

  const submit = () => {
    const body = text.trim()
    if (!body || send.isPending) return                 // no double sends
    setErr(null)
    send.mutate({ body: toSendable(body, linked), replyTo: quote?.message_id }, {
      onSuccess: () => { setText(''); setQuote(null); setLinked([]) },
      onError: (e) => setErr(errText(e))                // the text stays in the box to try again
    })
  }
  const respond = async (accept: boolean) => {
    await supabase.rpc('fn_respond_dm_request', { p_conv: conversationId, p_accept: accept })
    qc.invalidateQueries()
  }
  const jumpTo = (id: string) => {
    document.getElementById(`m-${id}`)?.scrollIntoView({ block: 'center', behavior: 'smooth' })
    setFlash(id)
    setTimeout(() => setFlash(null), 1600)
  }
  const startQuote = (m: ThreadMessage) => {
    setQuote(m)
    setOpen(null)
    box.current?.focus()
  }

  return (
    <div className="chat" style={view ? { height: view.height, transform: `translateY(${view.top}px)` } : undefined}>
      <header>
        <Link to={backTo} className="icon-btn" style={{ border: 0 }} aria-label="Back"><BackIcon size={20} /></Link>
        <div className="grow"><b className="tag md" style={{ display: 'block' }}>{c.title}</b>
          <span className="tiny muted">{c.kind === 'event' ? 'Event chat' : c.kind === 'crew' ? 'Crew chat' : 'Direct message'}{c.muted ? ' · muted' : ''}</span></div>
        <MuteButton conversationId={conversationId} muted={!!c.muted} />
      </header>
      <div className="strip"><LockIcon size={14} /><span>{strip}</span></div>

      <div className="msgs-wrap">
      <div className="msgs" ref={list} onScroll={(e) => {
        const el = e.currentTarget
        atBottom.current = el.scrollHeight - el.scrollTop - el.clientHeight < 80
        if (atBottom.current && unseen) setUnseen(0)
      }}>
        {c.is_incoming_request && (
          <div className="card stack">
            <b>Message request</b>
            <span className="small muted">They can't send more until you accept. Declining doesn't tell them anything else.</span>
            <div className="row"><button className="btn paint grow" onClick={() => respond(true)}>Accept</button>
              <button className="btn grow" onClick={() => respond(false)}>Decline</button></div>
          </div>
        )}
        {data.messages.map((m) => (
          <Message key={m.message_id} m={m} mine={m.sender_id === me?.rider_id} open={open === m.message_id} flash={flash === m.message_id}
            quoted={m.reply_to_id ? byId.get(m.reply_to_id) ?? null : undefined} onJump={jumpTo}
            canQuote={!readOnly && !c.is_incoming_request} onQuote={() => startQuote(m)}
            onToggle={() => setOpen(open === m.message_id ? null : m.message_id)}
            onDone={() => { setOpen(null); qc.invalidateQueries({ queryKey: ['thread', conversationId] }) }} />
        ))}
        {readOnly && <p className="small muted center">This chat is read-only now that the event is over.</p>}
      </div>
      {unseen > 0 && <button className="new-pill" onClick={toBottom}>{unseen} new ↓</button>}
      </div>

      {err && <p className="error" style={{ margin: '6px 10px' }} role="alert">{err}</p>}
      {picker && <Picker kind={picker} onClose={() => setPicker(null)} onPick={(pick) => {
        let words = pick.handle ? '@' + pick.handle : ''
        if (pick.event) {
          words = eventLabel(pick.event.title, pick.event.day, stillLinked(text, linked))
          const label = words
          setLinked((l) => [...l.filter((x) => x.label !== label), { label, id: pick.event!.id }])
        }
        setText((x) => (x && !x.endsWith(' ') ? x + ' ' : x) + words + ' ')
        setPicker(null)
        box.current?.focus()
      }} />}
      {!readOnly && !c.is_incoming_request && (
        <footer>
          {quote && (
            <div className="quote-bar">
              <div className="grow" style={{ minWidth: 0 }}>
                <span className="tiny muted">Quoting {quote.sender_id === me?.rider_id ? 'yourself' : `@${quote.handle ?? 'rider'}`}</span>
                <span className="quote-text">{snippet(quote.body)}</span>
              </div>
              <button className="icon-btn" style={{ border: 0 }} aria-label="Cancel quote" onClick={() => setQuote(null)}><CloseIcon size={16} /></button>
            </div>
          )}
          {stillLinked(text, linked).length > 0 && (
            <div className="badges" style={{ padding: '0 10px 6px', alignItems: 'center' }} aria-label="Events this message links">
              <span className="tiny muted">Links:</span>
              {stillLinked(text, linked).map((l) => (
                <span key={l.id} className="chip" style={{ maxWidth: '100%', paddingRight: 4 }}>
                  <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{l.label}</span>
                  <button type="button" aria-label={`Remove ${l.label}`}
                    style={{ border: 0, background: 'none', color: 'inherit', cursor: 'pointer', minWidth: 28, minHeight: 28, padding: 0, fontWeight: 800 }}
                    onClick={() => { setText(unlink(text, l.label)); setLinked((all) => all.filter((x) => x.label !== l.label)) }}>✕</button>
                </span>
              ))}
            </div>
          )}
          <div className="composer">
            <button className="icon-btn" style={{ border: 0, fontWeight: 800, fontSize: 19 }} aria-label="Mention a rider" onClick={() => setPicker('@')}>@</button>
            <button className="icon-btn" style={{ border: 0, fontWeight: 800, fontSize: 19 }} aria-label="Link an event" onClick={() => setPicker('#')}>#</button>
            <label htmlFor="composer" className="visually-hidden">Message</label>
            <textarea id="composer" ref={box} className="input grow composer-box" rows={1} value={text} maxLength={4000}
              enterKeyHint={touch ? 'enter' : 'send'}
              onChange={(e) => setText(e.target.value)}
              onKeyDown={(e) => {
                if (enterSends({ key: e.key, shiftKey: e.shiftKey, altKey: e.altKey, isComposing: e.nativeEvent.isComposing, keyCode: e.keyCode }, touch)) {
                  e.preventDefault()
                  submit()
                }
              }}
              placeholder={touch ? 'Message…' : 'Message… (Shift+Enter for a new line)'} />
            <button className="icon-btn" style={{ borderRadius: '50%', background: 'var(--paint)', color: 'var(--paint-ink)', border: 0 }}
              aria-label="Send" onClick={submit} onMouseDown={(e) => e.preventDefault() /* keep the keyboard open */}
              disabled={send.isPending || !text.trim()}><SendIcon size={18} /></button>
          </div>
        </footer>
      )}
    </div>
  )
}

function Message({ m, mine, open, flash, quoted, canQuote, onQuote, onJump, onToggle, onDone }: {
  m: ThreadMessage; mine: boolean; open: boolean; flash: boolean
  quoted: ThreadMessage | null | undefined           // undefined = not a quote; null = original not visible
  canQuote: boolean; onQuote: () => void; onJump: (id: string) => void; onToggle: () => void; onDone: () => void
}) {
  const [reporting, setReporting] = useState(false)
  if (m.kind === 'system') return <p className="small muted center" style={{ margin: 0 }}>{m.body}</p>
  const act = async (fn: () => Promise<void>) => { try { await fn() } finally { onDone() } }
  const pill = { minHeight: 36, borderRadius: 999, fontSize: 13 }
  return (
    <div id={`m-${m.message_id}`} className={`msg ${mine ? 'me' : ''} ${flash ? 'flash' : ''}`}>
      {!mine && <p className="who">{m.handle ?? 'rider'}</p>}
      <div className="row" style={{ gap: 4, alignItems: 'flex-end', flexDirection: mine ? 'row-reverse' : 'row' }}>
        <div className={`bubble ${m.kind === 'location' ? 'spot' : ''}`}>
          {quoted !== undefined && (
            quoted
              ? <button type="button" className="quote" onClick={() => onJump(quoted.message_id)}>
                  <b>@{quoted.handle ?? 'rider'}</b> {snippet(quoted.kind === 'location' ? 'Spot drop' : quoted.body, 120)}
                </button>
              : <span className="quote muted">Original message unavailable</span>
          )}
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
        <div className="row" role="menu" aria-label="Message options" style={{ gap: 6, marginTop: 6, flexWrap: 'wrap' }}>
          {canQuote && <button role="menuitem" className="btn" style={pill} onClick={onQuote}>Quote</button>}
          {!mine && !reporting && <button role="menuitem" className="btn" style={{ ...pill, background: 'var(--stop-soft)', color: 'var(--stop)', border: 0 }}
            onClick={() => setReporting(true)}>Report</button>}
          {mine && <button role="menuitem" className="btn" style={pill}
            onClick={() => act(() => deleteMessage(m.message_id))}>Delete</button>}
          <span className="tiny muted">Quotes stay in this chat. No forward, share or copy.</span>
        </div>
      )}
      {open && reporting && <div style={{ marginTop: 6 }}><ReportForm kind="message" id={m.message_id} what="this message" onClose={() => { setReporting(false); onDone() }} /></div>}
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

type Pick = { handle?: string; event?: { id: string; title: string; day: string } }
function Picker({ kind, onPick, onClose }: { kind: '@' | '#'; onPick: (pick: Pick) => void; onClose: () => void }) {
  const friends = useFriends()
  const events = useQuery({
    queryKey: ['picker-events'], enabled: kind === '#',
    queryFn: async () => (await supabase.from('vw_upcoming_events').select('event_id, title, starts_at').limit(20)).data ?? []
  })
  const items = kind === '@'
    ? (friends.data ?? []).map((f) => ({ key: f.rider_id!, label: '@' + f.handle, pick: { handle: f.handle! } as Pick }))
    : (events.data ?? []).map((e) => ({ key: e.event_id!, label: `${e.title} · ${fmtDay(e.starts_at!)}`,
        pick: { event: { id: e.event_id!, title: e.title!, day: fmtDay(e.starts_at!) } } as Pick }))
  return (
    <div className="card" style={{ margin: '0 10px 6px', maxHeight: 220, overflowY: 'auto', padding: 0 }}>
      <div className="row" style={{ padding: '6px 12px', borderBottom: '1px solid var(--line)' }}>
        <b className="grow small">{kind === '@' ? 'Mention a friend' : 'Link an event'}</b>
        <button className="link-btn small" onClick={onClose}>Close</button>
      </div>
      {items.length === 0 && <p className="small muted" style={{ margin: 12 }}>{kind === '@' ? 'No friends yet.' : 'No upcoming events you can see.'}</p>}
      {items.map((i) => (
        <button key={i.key} onClick={() => onPick(i.pick)} style={{ display: 'block', width: '100%', textAlign: 'left', minHeight: 44, padding: '0 12px', border: 0, borderBottom: '1px solid var(--line)', background: 'var(--surface)', cursor: 'pointer', fontWeight: 700 }}>{i.label}</button>
      ))}
    </div>
  )
}

/** Mute: the chat stops counting toward the Messages badge. You still get the messages. */
function MuteButton({ conversationId, muted }: { conversationId: string; muted: boolean }) {
  const set = useSetMuted()
  const qc = useQueryClient()
  return (
    <button className="link-btn small" style={{ textDecoration: 'none', fontWeight: 700 }} disabled={set.isPending}
      aria-pressed={muted} aria-label={muted ? 'Unmute this chat' : 'Mute this chat'}
      onClick={() => set.mutate({ conversationId, muted: !muted }, { onSuccess: () => qc.invalidateQueries({ queryKey: ['thread', conversationId] }) })}>
      {muted ? 'Unmute' : 'Mute'}
    </button>
  )
}
