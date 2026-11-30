// Routes + the sign-in gate: no session -> sign in; session but no profile -> welcome; else the app.
import { useEffect, useState } from 'react'
import { BrowserRouter, Navigate, Route, Routes, useLocation } from 'react-router-dom'
import { useQueryClient } from '@tanstack/react-query'
import type { Session } from '@supabase/supabase-js'
import { TabBar } from './components/TabBar'
import { useMe } from './lib/api'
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
import { RiderProfile } from './pages/RiderProfile'
import { BoltStack } from './pages/BoltStack'
import { CrewEdit } from './pages/CrewEdit'
import { CrewPage } from './pages/CrewPage'
import { PbsStack } from './pages/PbsStack'
import { WasherPage } from './pages/WasherPage'
import { MySpots } from './pages/MySpots'
import { SpotPage } from './pages/SpotPage'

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

function Shell() {
  const loc = useLocation()
  const showTabs = ['/', '/people', '/messages', '/me'].includes(loc.pathname)
  return (
    <div className="app">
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
        <Route path="/add/:code" element={<AddByCode />} />
        <Route path="/r/:handle" element={<RiderProfile />} />
        <Route path="/c/:slug" element={<CrewPage />} />
        <Route path="/c/:slug/edit" element={<CrewEdit />} />
        <Route path="/me/boltstack" element={<BoltStack />} />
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

function Gate() {
  const session = useSession()
  const me = useMe()
  if (session === undefined || (session && me.isLoading)) return <div className="app"><p className="page muted">Loading…</p></div>
  if (!session) return (
    <Routes>
      <Route path="/about" element={<div className="app"><About /></div>} />
      <Route path="/pbs/:code" element={<div className="app"><PbsStack /></div>} />
      <Route path="/pbs/w/:serial" element={<div className="app"><WasherPage /></div>} />
      <Route path="*" element={<SignIn />} />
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
  if (!me.data) return (
    <Routes>
      <Route path="/about" element={<div className="app"><About /></div>} />
      <Route path="/pbs/:code" element={<div className="app"><PbsStack /></div>} />
      <Route path="/pbs/w/:serial" element={<div className="app"><WasherPage /></div>} />
      <Route path="*" element={<Welcome />} />
    </Routes>
  )
  return <Shell />
}

export function App() {
  return <BrowserRouter><Gate /></BrowserRouter>
}
