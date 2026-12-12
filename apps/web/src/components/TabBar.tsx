import { useEffect } from 'react'
import { NavLink } from 'react-router-dom'
import { useConversations, usePeople } from '../lib/api'
import { setIconBadge } from '../lib/push'
import { ChatIcon, CrewIcon, HomeIcon, MeIcon } from './Icons'

export function TabBar() {
  const { data: convs } = useConversations()
  const unread = (convs ?? []).reduce((n, c) => n + (c.muted ? 0 : Number(c.unread_count ?? 0)), 0)
  // The same number on the installed app's icon (where the phone or computer supports it).
  useEffect(() => { if (convs) setIconBadge(unread) }, [convs, unread])
  const people = usePeople()
  const requests = (people.data ?? []).filter((p) => p.relation === 'incoming').length
  const cls = ({ isActive }: { isActive: boolean }) => (isActive ? 'active' : '')
  return (
    <div className="tabbar">
      <nav aria-label="Main">
        <NavLink to="/" end className={cls}><HomeIcon />Home</NavLink>
        <NavLink to="/people" className={cls}>
          <CrewIcon />People
          {requests > 0 && <span className="count" aria-label={`${requests} friend requests`}>{requests}</span>}
        </NavLink>
        <NavLink to="/messages" className={cls}>
          <ChatIcon />Messages
          {unread > 0 && <span className="count" aria-label={`${unread} unread`}>{unread > 99 ? '99+' : unread}</span>}
        </NavLink>
        <NavLink to="/me" className={cls}><MeIcon />Me</NavLink>
      </nav>
    </div>
  )
}
