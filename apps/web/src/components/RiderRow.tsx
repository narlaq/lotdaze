// One rider in a list: initials avatar, handle, a line of detail, and whatever buttons the caller passes.
import type { ReactNode } from 'react'
import { Avatar } from './Avatar'

export function RiderRow({ handle, avatar, sub, children, onClick }: {
  handle: string; avatar?: string | null; sub?: ReactNode; children?: ReactNode; onClick?: () => void
}) {
  return (
    <div className="row" style={{ padding: '8px 2px', borderBottom: '1px solid var(--line)' }}>
      <button type="button" className="row grow" onClick={onClick}
        style={{ border: 0, background: 'none', padding: 0, textAlign: 'left', cursor: onClick ? 'pointer' : 'default', minHeight: 44 }}>
        <Avatar handle={handle} path={avatar} />
        <span className="grow" style={{ minWidth: 0 }}>
          <b>@{handle}</b>
          {sub && <span className="small muted" style={{ display: 'block' }}>{sub}</span>}
        </span>
      </button>
      {children}
    </div>
  )
}
