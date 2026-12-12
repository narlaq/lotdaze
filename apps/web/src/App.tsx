// Routes + the sign-in gate: no session -> sign in; session but no profile -> welcome; else the app.
import { useEffect, useState } from 'react'
import { BrowserRouter, Navigate, Route, Routes, useLocation, useNavigate } from 'react-router-dom'
import { useQueryClient } from '@tanstack/react-query'
import type { Session } from '@supabase/supabase-js'
import { TabBar } from './components/TabBar'
import { useMe, useMyStatus } from './lib/api'
import { errText } from './lib/format'
import { supabase } from './lib/supabase'
import { About } from './pages/About'
import { EventPage } from './pages/EventPage'
import { Home } from './pages/Home'
import { Host } from './pages/Host'
import { Me } from './pages/Me'
import { Messages } from './pages/Messages'
import { Near } from './pages/Near'
import { SignIn } from './pages/SignIn'
import { EventThread, ThreadRoute } from './pages/Thread'
import { EditEvent } from './pages/EditEvent'
import { Hosting } from './pages/Hosting'
import { Manage } from './pages/Manage'
import { Welcome } from './pages/Welcome'
import { AddByCode } from './pages/AddByCode'
import { MyCode } from './pages/MyCode'
import { People } from './pages/People'
import { Privacy } from './pages/Privacy'
import { Notifications } from './pages/Notifications'
import { refreshPush } from './lib/push'
import { RiderProfile } from './pages/RiderProfile'
import { BoltStack } from './pages/BoltStack'
import { CrewEdit } from './pages/CrewEdit'
import { CrewPage } from './pages/CrewPage'
import { PbsStack } from './pages/PbsStack'
import { WasherPage } from './pages/WasherPage'
import { MySpots } from './pages/MySpots'
import { SpotPage } from './pages/SpotPage'
import { AwardPage } from './pages/AwardPage'
import { EditAward, LogAward } from './pages/LogAward'
import { PbsCatalog } from './pages/PbsCatalog'
import { PbsStaff } from './pages/PbsStaff'
import { Admin, AdminFeedback, AdminReports } from './pages/Admin'
import { AdminData, AdminDataTable } from './pages/AdminData'
import { AdminRider, AdminRiders } from './pages/AdminRiders'
import { AdminLog, AdminStaff } from './pages/AdminStaff'
import { Feedback } from './pages/Feedback'
import { Stats } from './pages/Stats'

// A link opened before signing in (a witness link, an event, a friend's QR) is remembered here and
// opened once the rider is signed in and has a profile — the sign-in email link only goes to the
// home page. Kept for an hour.
const NEXT_KEY = 'lotdaze.after_sign_in'
function RememberPath() {
  const loc = useLocation()
  useEffect(() => {
    const path = loc.pathname + loc.search
    if (path === '/' || path.startsWith('/about')) return
    try { localStorage.setItem(NEXT_KEY, JSON.stringify({ path, at: Date.now() })) } catch { /* private mode: skip */ }
  }, [loc.pathname, loc.search])
  return null
}
function GoToRemembered() {
  const nav = useNavigate()
  useEffect(() => {
    try {
      const raw = localStorage.getItem(NEXT_KEY)
      if (!raw) return
      localStorage.removeItem(NEXT_KEY)
      const { path, at } = JSON.parse(raw) as { path: string; at: number }
      if (Date.now() - at < 60 * 60_000 && path.startsWith('/') && !path.startsWith('//')) nav(path, { replace: true })
    } catch { /* ignore */ }
  }, [nav])
  return null
}

function useSession() {
  const [session, setSession] = useState<Session | null | undefined>(undefined)
  const qc = useQueryClient()
  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => setSession(data.session))
    const { data } = supabase.auth.onAuthStateChange((_e, s) => { setSession(s); qc.invalidateQueries() })
    return () => data.subscription.unsubscribe()
  }, [qc])
  return session
}

/** Notifications (036): keeps this device's push address current, and when a notification arrives while
 *  the app is open, refreshes unread counts (and the open chat) right away. Opening one goes to its chat. */
function PushBridge() {
  const qc = useQueryClient()
  const nav = useNavigate()
  useEffect(() => { refreshPush() }, [])
  useEffect(() => {
    if (!('serviceWorker' in navigator)) return
    const onMessage = (e: MessageEvent) => {
      if (e.data?.type === 'lotdaze-push') {
        qc.invalidateQueries({ queryKey: ['conversations'] })
        if (e.data.conversation_id) qc.invalidateQueries({ queryKey: ['thread', e.data.conversation_id] })
      }
      if (e.data?.type === 'lotdaze-open' && typeof e.data.url === 'string') nav(new URL(e.data.url).pathname)
    }
    navigator.serviceWorker.addEventListener('message', onMessage)
    return () => navigator.serviceWorker.removeEventListener('message', onMessage)
  }, [qc, nav])
  return null
}

function Shell() {
  const loc = useLocation()
  const showTabs = ['/', '/people', '/messages', '/me'].includes(loc.pathname)
  return (
    <div className="app">
      <GoToRemembered />
      <PushBridge />
      <Routes>
        <Route path="/" element={<Home />} />
        <Route path="/near" element={<Near />} />
        <Route path="/host" element={<Host />} />
        <Route path="/e/:id" element={<EventPage />} />
        <Route path="/e/:id/chat" element={<EventThread />} />
        <Route path="/e/:id/manage" element={<Manage />} />
        <Route path="/e/:id/edit" element={<EditEvent />} />
        <Route path="/hosting" element={<Hosting />} />
        <Route path="/messages" element={<Messages />} />
        <Route path="/messages/:id" element={<ThreadRoute />} />
        <Route path="/people" element={<People />} />
        <Route path="/crews" element={<Navigate to="/people?tab=crews" replace />} />
        <Route path="/me/code" element={<MyCode />} />
        <Route path="/me/privacy" element={<Privacy />} />
        <Route path="/me/notifications" element={<Notifications />} />
        <Route path="/add/:code" element={<AddByCode />} />
        <Route path="/r/:handle" element={<RiderProfile />} />
        <Route path="/c/:slug" element={<CrewPage />} />
        <Route path="/c/:slug/edit" element={<CrewEdit />} />
        <Route path="/me/boltstack" element={<BoltStack />} />
        <Route path="/me/boltstack/log" element={<LogAward />} />
        <Route path="/pbs/a/:id" element={<AwardPage />} />
        <Route path="/pbs/a/:id/edit" element={<EditAward />} />
        <Route path="/pbs/list" element={<PbsCatalog />} />
        <Route path="/pbs/staff" element={<PbsStaff />} />
        <Route path="/me/feedback" element={<Feedback />} />
        <Route path="/admin" element={<Admin />} />
        <Route path="/admin/reports" element={<AdminReports />} />
        <Route path="/admin/riders" element={<AdminRiders />} />
        <Route path="/admin/riders/:id" element={<AdminRider />} />
        <Route path="/admin/log" element={<AdminLog />} />
        <Route path="/admin/feedback" element={<AdminFeedback />} />
        <Route path="/admin/data" element={<AdminData />} />
        <Route path="/admin/data/:entity" element={<AdminDataTable />} />
        <Route path="/admin/staff" element={<AdminStaff />} />
        <Route path="/stats" element={<Stats />} />
        <Route path="/me/spots" element={<MySpots />} />
        <Route path="/spots/:id" element={<SpotPage />} />
        <Route path="/pbs/:code" element={<PbsStack />} />
        <Route path="/pbs/w/:serial" element={<WasherPage />} />
        <Route path="/me" element={<Me />} />
        <Route path="/about" element={<About />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
      {showTabs && <TabBar />}
    </div>
  )
}

/** A suspended (or closed) account: say so, with the moderators' note, instead of offering to make a profile. */
function AccountBlocked({ status, reason, since }: { status: string; reason: string | null; since: string | null }) {
  return (
    <div className="app"><main className="page no-tabs">
      <h1 className="tag lg">{status === 'suspended' ? 'Account suspended' : 'Account closed'}</h1>
      {status === 'suspended' ? <>
        <p style={{ margin: 0 }}>LotDaze moderators suspended this account{since ? ` on ${new Date(since).toLocaleDateString()}` : ''}. While it’s
          suspended you can’t see events, chats or riders.</p>
        {reason && <div className="card small" style={{ whiteSpace: 'pre-wrap' }}><b>Their note:</b> {reason}</div>}
        <p className="small muted" style={{ margin: 0 }}>If you think this is a mistake, reach out to the LotDaze team.</p>
      </> : <p style={{ margin: 0 }}>This account was closed.</p>}
      <button className="btn block" onClick={() => supabase.auth.signOut()}>Sign out</button>
    </main></div>
  )
}

function Gate() {
  const session = useSession()
  const me = useMe()
  const noProfile = !!session && !me.isLoading && !me.error && !me.data
  const status = useMyStatus(noProfile)
  if (session === undefined || (session && me.isLoading) || (noProfile && status.isLoading)) return <div className="app"><p className="page muted">Loading…</p></div>
  if (!session) return (
    <Routes>
      <Route path="/about" element={<div className="app"><About /></div>} />
      <Route path="/pbs/:code" element={<div className="app"><PbsStack /></div>} />
      <Route path="/pbs/w/:serial" element={<div className="app"><WasherPage /></div>} />
      <Route path="/pbs/list" element={<div className="app"><PbsCatalog /></div>} />
      <Route path="/stats" element={<div className="app"><Stats /></div>} />
      <Route path="*" element={<><RememberPath /><SignIn /></>} />
    </Routes>
  )
  if (me.error) return (
    <div className="app"><main className="page no-tabs">
      <h1 className="tag lg">Hold up</h1>
      <p className="error" role="alert">Couldn't load your profile: {errText(me.error)}</p>
      <p className="small muted" style={{ margin: 0 }}>If the app was just updated, reloading picks up the new version.</p>
      <div className="row">
        <button className="btn paint grow" onClick={() => window.location.reload()}>Reload</button>
        <button className="btn grow" onClick={() => supabase.auth.signOut()}>Sign out</button>
      </div>
    </main></div>
  )
  if (!me.data && status.data && status.data.status !== 'active') return <AccountBlocked {...status.data} />
  if (!me.data) return (
    <Routes>
      <Route path="/about" element={<div className="app"><About /></div>} />
      <Route path="/pbs/:code" element={<div className="app"><PbsStack /></div>} />
      <Route path="/pbs/w/:serial" element={<div className="app"><WasherPage /></div>} />
      <Route path="/pbs/list" element={<div className="app"><PbsCatalog /></div>} />
      <Route path="*" element={<><RememberPath /><Welcome /></>} />
    </Routes>
  )
  return <Shell />
}

export function App() {
  return <BrowserRouter><Gate /></BrowserRouter>
}
