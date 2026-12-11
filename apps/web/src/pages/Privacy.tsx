// Privacy: who can find me, see my details, message me, and see me on guest lists. Plus blocked riders.
// Settings live in rider_privacy; the rules that use them are in migration 015 (fn_circle_ok etc.).
import { Link } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { RiderRow } from '../components/RiderRow'
import { Title } from '../components/Street'
import { useMe, usePeople, usePeopleAction, useUpdatePrivacy, type PrivacyPatch } from '../lib/api'
import { errText } from '../lib/format'

const CIRCLES = [['everyone', 'Everyone'], ['rode_with', 'Rode with'], ['friends', 'Friends']] as const

export function Privacy() {
  const { data: me } = useMe()
  const save = useUpdatePrivacy()
  const people = usePeople()
  const act = usePeopleAction()
  if (!me) return null
  const blocked = (people.data ?? []).filter((p) => p.relation === 'blocked')

  const Seg = ({ k, options }: { k: keyof PrivacyPatch; options: readonly (readonly [string, string])[] }) => (
    <div className="seg" role="group" aria-label={k}>
      {options.map(([v, label]) => (
        <button key={v} aria-pressed={String(me[k as keyof typeof me]) === v} disabled={save.isPending}
          onClick={() => save.mutate({ [k]: v } as PrivacyPatch)}>{label}</button>
      ))}
    </div>
  )
  const Setting = ({ title, note, children }: { title: string; note: string; children: React.ReactNode }) => (
    <section className="stack" style={{ gap: 6 }}>
      <b>{title}</b>
      {children}
      <span className="tiny muted">{note}</span>
    </section>
  )

  return (
    <main className="page no-tabs">
      <Link to="/me" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />Me</Link>
      <Title size="lg">Privacy</Title>
      <p className="small muted" style={{ margin: 0 }}>
        <b>Rode with</b> = riders in one of your crews, or who went to the same event as you in the last year. Friends always count.
        Everyone signed in can see your handle — nothing else unless you allow it.
      </p>
      {save.error && <p className="error" role="alert">{errText(save.error)}</p>}

      <section className="card row">
        <div className="grow"><b>Let riders find me in search</b>
          <div className="tiny muted">On: riders can find you by typing part of your handle or name on the People tab — they see your handle,
            name and picture, nothing else. Off: only people who know your exact @handle or scan your code can find you.</div></div>
        <input type="checkbox" role="switch" aria-label="Let riders find me in search" checked={!!me.findable}
          style={{ width: 24, height: 24, accentColor: 'var(--ink)' }} onChange={(e) => save.mutate({ findable: e.target.checked })} />
      </section>

      <Setting title="Garage, riding styles, Instagram" note="Who sees the details on your profile.">
        <Seg k="profile_circle" options={CIRCLES} /></Setting>
      <Setting title="Home city" note="Never more precise than the town.">
        <Seg k="home_circle" options={CIRCLES} /></Setting>
      <Setting title="Who can message me" note="Friends go straight to chat. Others arrive as a request you can accept or ignore.">
        <Seg k="dm_circle" options={CIRCLES} /></Setting>
      <Setting title="Show me on “who’s going”" note="Hosts always see their own guest list. Headcounts include you either way.">
        <Seg k="guest_list" options={[['everyone', 'Anyone'], ['friends', 'Friends'], ['host', 'Host only']]} /></Setting>

      <section aria-label="Blocked riders">
        <h2 className="label">Blocked</h2>
        {blocked.length === 0 && <p className="small muted">Nobody. Blocking hides you from each other everywhere.</p>}
        {blocked.map((b) => (
          <RiderRow key={b.rider_id!} handle={b.handle!} avatar={b.avatar_url}>
            <button className="btn" style={{ minHeight: 40 }} disabled={act.isPending}
              onClick={() => act.mutate({ action: 'unblock', riderId: b.rider_id! })}>Unblock</button>
          </RiderRow>
        ))}
      </section>
    </main>
  )
}
