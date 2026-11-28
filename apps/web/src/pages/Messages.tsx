import { Link } from 'react-router-dom'
import { EmptyState, Title } from '../components/Street'
import { useConversations } from '../lib/api'
import { errText, fmtDay } from '../lib/format'

const KIND: Record<string, string> = { event: 'Event', crew: 'Crew', dm: 'DM' }

export function Messages() {
  const { data, isLoading, error } = useConversations()
  return (
    <main className="page">
      <Title size="lg">Messages</Title>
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
