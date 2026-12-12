// Me → Notifications (/me/notifications, 036): turn notifications on for this device, choose which chats
// notify you, and what the lock screen shows. Default lock screen: who messaged, never what they said.
// The device part is lib/push.ts; the settings and the device list come from the database.
import { useEffect, useState, type ReactNode } from 'react'
import { Link } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { Title } from '../components/Street'
import { useNotificationSettings, usePushDevices, useRemovePushDevice, useSendTestPush, useSetNotificationSettings } from '../lib/api'
import { errText, fmtDate } from '../lib/format'
import { disablePush, enablePush, pushPermission, pushSupport, thisDeviceEndpoint } from '../lib/push'
import { useQueryClient } from '@tanstack/react-query'

function Switch({ label, note, checked, onChange, disabled }: { label: ReactNode; note: ReactNode; checked: boolean; onChange: (v: boolean) => void; disabled?: boolean }) {
  return (
    <label className="row" style={{ alignItems: 'flex-start', gap: 12, cursor: disabled ? 'default' : 'pointer' }}>
      <div className="grow"><b>{label}</b><div className="tiny muted">{note}</div></div>
      <input type="checkbox" role="switch" checked={checked} disabled={disabled} onChange={(e) => onChange(e.target.checked)}
        style={{ width: 24, height: 24, flex: 'none', accentColor: 'var(--ink)' }} />
    </label>
  )
}

export function Notifications() {
  const qc = useQueryClient()
  const settings = useNotificationSettings()
  const save = useSetNotificationSettings()
  const devices = usePushDevices()
  const remove = useRemovePushDevice()
  const test = useSendTestPush()
  const support = pushSupport()
  const [endpoint, setEndpoint] = useState<string | null | undefined>(undefined)
  const [permission, setPermission] = useState(pushPermission())
  const [busy, setBusy] = useState(false)
  const [problem, setProblem] = useState<string | null>(null)

  useEffect(() => { thisDeviceEndpoint().then(setEndpoint) }, [])
  const isOn = !!endpoint && (devices.data ?? []).some((d) => d.endpoint === endpoint)

  const turn = async (on: boolean) => {
    setBusy(true); setProblem(null)
    try {
      if (on) await enablePush(); else await disablePush()
    } catch (e) {
      setProblem(errText(e))
    } finally {
      setPermission(pushPermission())
      setEndpoint(await thisDeviceEndpoint())
      qc.invalidateQueries({ queryKey: ['push-devices'] })
      setBusy(false)
    }
  }
  const s = settings.data

  return (
    <main className="page no-tabs">
      <Link to="/me" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />Me</Link>
      <Title size="lg">Notifications</Title>
      <p className="small muted" style={{ margin: 0 }}>Get a notification on this phone or computer when someone messages you, even with LotDaze closed.</p>

      <section className="card stack" aria-label="This device">
        <b>This device</b>
        {s && !s.push_ready && <p className="small" style={{ margin: 0 }}>Notifications aren’t switched on for the app yet — the server side still needs setting up.</p>}
        {support === 'ios-needs-install' && (
          <p className="small" style={{ margin: 0 }}>On iPhone and iPad, notifications only work from the installed app: tap <b>Share</b> → <b>Add to Home Screen</b>,
            open LotDaze from the new icon, then come back here.</p>
        )}
        {support === 'unsupported' && <p className="small" style={{ margin: 0 }}>This browser can’t show notifications. Try Chrome, Edge, Firefox or Safari, or install the app.</p>}
        {support === 'ok' && permission === 'denied' && !isOn && (
          <p className="small" style={{ margin: 0 }}>Notifications are blocked for LotDaze on this device. Allow them in your phone or browser settings, then come back.</p>
        )}
        {support === 'ok' && endpoint === undefined && <p className="small muted" style={{ margin: 0 }}>Checking this device…</p>}
        {support === 'ok' && endpoint !== undefined && (isOn ? <>
          <p className="small" style={{ margin: 0 }}>✓ On for this device.</p>
          <div className="row">
            <button className="btn grow" disabled={test.isPending} onClick={() => test.mutate()}>{test.isPending ? 'Sending…' : 'Send me a test'}</button>
            <button className="btn grow" disabled={busy} onClick={() => turn(false)}>Turn off here</button>
          </div>
          {test.isSuccess && <p className="tiny muted" style={{ margin: 0 }}>Sent — it should show up within a few seconds.</p>}
          {test.error && <p className="error" role="alert">{errText(test.error)}</p>}
        </> : (
          <button className="btn paint block" disabled={busy || permission === 'denied' || (s && !s.push_ready)} onClick={() => turn(true)}>
            {busy ? 'Turning on…' : 'Turn on notifications'}</button>
        ))}
        {problem && <p className="error" role="alert">{problem}</p>}
      </section>

      <section className="card stack" aria-label="What notifies me">
        <b>What notifies me</b>
        {save.error && <p className="error" role="alert">{errText(save.error)}</p>}
        {s && <>
          <Switch label="Direct messages" note="Including message requests from riders you don’t know yet." checked={s.dm} onChange={(v) => save.mutate({ dm: v })} />
          <Switch label="Event chats" note="Chats for events you’re going to or hosting." checked={s.event_chat} onChange={(v) => save.mutate({ event_chat: v })} />
          <Switch label="Crew chats" note="Your crews’ group chats." checked={s.crew_chat} onChange={(v) => save.mutate({ crew_chat: v })} />
          <span className="tiny muted">Muted chats never notify — mute one from inside the chat.</span>
        </>}
      </section>

      <section className="card stack" aria-label="Lock screen">
        <b>On the lock screen</b>
        {s && (
          <Switch label="Show the chat and the message" checked={s.show_preview} onChange={(v) => save.mutate({ show_preview: v })}
            note={s.show_preview
              ? <>On: anyone who sees your screen can read it — e.g. <i>“Sunday stoppie session — @bree: meet at the plaza at 9”</i>.</>
              : <>Off: notifications only say <i>“New message from @bree”</i> — no chat name, no message. Open the app to read it.</>} />
        )}
        <span className="tiny muted">A shared spot never shows on the lock screen, either way.</span>
      </section>

      {(devices.data ?? []).length > 0 && (
        <section className="stack" aria-label="Devices">
          <h2 className="label">Devices with notifications on</h2>
          {(devices.data ?? []).map((d) => (
            <div key={d.push_subscription_id} className="card row small">
              <div className="grow"><b>{d.device ?? 'Device'}</b>{d.endpoint === endpoint && <span className="muted"> (this one)</span>}
                <div className="tiny muted">On since {fmtDate(d.created_at)}{d.last_success_at ? ` · last delivered ${fmtDate(d.last_success_at)}` : ''}</div></div>
              <button className="btn sm" disabled={remove.isPending || busy}
                onClick={() => d.endpoint === endpoint ? turn(false) : remove.mutate(d.push_subscription_id)}>Remove</button>
            </div>
          ))}
        </section>
      )}
    </main>
  )
}
