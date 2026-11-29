// Where a scanned QR code lands: /add/<code>. Shows who it is, then one tap = friends.
import { Link, useNavigate, useParams } from 'react-router-dom'
import { EmptyState, Title } from '../components/Street'
import { usePeekCode, useRedeemCode, useStartDm } from '../lib/api'
import { errText } from '../lib/format'
import { Avatar } from '../components/Avatar'

export function AddByCode() {
  const { code = '' } = useParams()
  const nav = useNavigate()
  const peek = usePeekCode(code)
  const redeem = useRedeemCode()
  const dm = useStartDm()
  const r = peek.data

  if (peek.isLoading) return <main className="page no-tabs"><p className="muted">Checking the code…</p></main>
  if (!r) return (
    <main className="page no-tabs">
      <EmptyState scrawl="expired" title="That code’s no good">
        <p className="muted small">Codes only last a few minutes. Ask them to open <b>My code</b> again and rescan.</p>
        <Link to="/people" className="btn">Go to People</Link>
      </EmptyState>
    </main>
  )

  const done = redeem.isSuccess || r.relation === 'friend'
  return (
    <main className="page no-tabs">
      <Title size="lg">{done ? 'Linked up' : 'Add rider'}</Title>
      <div className="card center stack" style={{ alignItems: 'center', padding: 24 }}>
        <Avatar handle={r.handle} path={r.avatar_url} size="lg" />
        <b style={{ fontSize: 22 }}>@{r.handle}</b>
        {r.display_name && <span className="muted">{r.display_name}</span>}
        {r.relation === 'me' && <span className="muted">That’s your own code.</span>}
      </div>
      {(redeem.error || dm.error) && <p className="error" role="alert">{errText(redeem.error ?? dm.error)}</p>}
      {r.relation !== 'me' && !done && (
        <button className="btn paint block" disabled={redeem.isPending} onClick={() => redeem.mutate(code)}>Add @{r.handle}</button>
      )}
      {done && (
        <>
          <p className="center" style={{ margin: 0 }}>You’re friends with <b>@{r.handle}</b>.</p>
          <div className="row">
            <button className="btn grow" disabled={dm.isPending}
              onClick={() => dm.mutate(r.rider_id, { onSuccess: (c) => nav(`/messages/${c.conversation_id}`) })}>Message</button>
            <Link to="/people" className="btn ink grow">Done</Link>
          </div>
        </>
      )}
    </main>
  )
}
