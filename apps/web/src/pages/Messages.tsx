import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { EmptyState, Title } from '../components/Street'
import { useConversations, useNotificationSettings } from '../lib/api'
import { errText, fmtDay } from '../lib/format'
import { enablePush, pushPermission, pushSupport, thisDeviceEndpoint } from '../lib/push'

const DISMISSED = 'lotdaze.pushPrompt.dismissed'

/** "Know when riders message you" — shown until notifications are on here, or the rider says not now. */
function NotifyPrompt() {
  const settings = useNotificationSettings()
  const support = pushSupport()
  const [show, setShow] = useState(false)
  const [busy, setBusy] = useState(false)
  const [problem, setProblem] = useState<string | null>(null)
  useEffect(() => {
    let dismissed = false
    try { dismissed = localStorage.getItem(DISMISSED) === '1' } catch { /* private mode */ }
    if (dismissed || support === 'unsupported' || pushPermission() === 'denied') return
    thisDeviceEndpoint().then((endpoint) => setShow(!endpoint))
  }, [support])
  if (!show || !settings.data?.push_ready) return null
  const dismiss = () => { try { localStorage.setItem(DISMISSED, '1') } catch { /* private mode */ } setShow(false) }
  return (
    <section className="card stack" style={{ gap: 6 }} aria-label="Turn on notifications">
      <b>Know when riders message you</b>
      <span className="small muted">{support === 'ios-needs-install'
        ? <>On iPhone, add LotDaze to your Home Screen first (Share → Add to Home Screen), then turn notifications on in <Link to="/me/notifications">Me → Notifications</Link>.</>
        : <>Your lock screen only shows who messaged, not what they said — you can change that in <Link to="/me/notifications">Notifications</Link>.</>}</span>
      {problem && <p className="error" role="alert">{problem}</p>}
      <div className="row">
        <button className="btn grow" onClick={dismiss}>Not now</button>
        {support === 'ok' && <button className="btn ink grow" disabled={busy} onClick={async () => {
          setBusy(true); setProblem(null)
          try { await enablePush(); setShow(false) } catch (e) { setProblem(errText(e)) } finally { setBusy(false) }
        }}>{busy ? 'Turning on…' : 'Turn on'}</button>}
      </div>
    </section>
  )
}

const KIND: Record<string, string> = { event: 'Event', crew: 'Crew', dm: 'DM' }

export function Messages() {
  const { data, isLoading, error } = useConversations()
  return (
    <main className="page">
      <Title size="lg">Messages</Title>
      <NotifyPrompt />
      {error && <p className="error">{errText(error)}</p>}
      {isLoading && <p className="muted">Loading…</p>}
      {!isLoading && (data ?? []).length === 0 && (
        <EmptyState scrawl="quiet out here" title="No chats yet">
          <p className="muted small">RSVP to an event or join a crew and its chat shows up here.</p>
        </EmptyState>
      )}
      {(data ?? []).map((c) => (
        <Link key={c.conversation_id!} to={`/messages/${c.conversation_id}`} className="card row" style={{ textDecoration: 'none' }}>
          <div className="grow">
            <div className="row" style={{ gap: 8 }}>
              <b className="grow" style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{c.title}</b>
              <span className="tiny muted">{c.last_message_at ? fmtDay(c.last_message_at) : ''}</span>
            </div>
            <div className="small muted">
              {KIND[c.kind!]}{c.is_incoming_request ? ' · message request' : ''}{c.is_read_only ? ' · read-only' : ''}
            </div>
          </div>
          {Number(c.unread_count) > 0 && <span className="badge bad">{c.unread_count}</span>}
        </Link>
      ))}
    </main>
  )
}
