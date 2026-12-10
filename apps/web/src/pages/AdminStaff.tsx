// /admin/staff — app admins add and remove moderators and app admins by handle (fn_set_platform_role).
// Nobody can remove their own app admin role, so there's always one left.
// /admin/log — every staff action and data edit (fn_staff_actions): what, on what, who, why, and for
// edits the fields before and after.
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { MOD_ACTIONS, usePlatformStaff, useSetPlatformRole, useStaffActions } from '../lib/api'
import type { Json } from '../lib/database.types'
import { errText, fmtDate, fmtDayTime } from '../lib/format'
import { StaffPage } from './Admin'

const ROLE_LABEL: Record<string, string> = {
  moderator: 'Moderator — reports, riders, the log',
  app_admin: 'App admin — everything, incl. the data editor and staff'
}

export function AdminStaff() {
  const staff = usePlatformStaff()
  const set = useSetPlatformRole()
  const [handle, setHandle] = useState('')
  const [role, setRole] = useState<'moderator' | 'app_admin'>('moderator')
  return (
    <StaffPage need="app_admin" title="Staff">
      <p className="small muted" style={{ margin: 0 }}>Moderators act on reports and riders. App admins also see tester feedback,
        the data editor and this page. Proper BoltStack stampers are separate (Proper BoltStack staff page).</p>
      {staff.error && <p className="error">{errText(staff.error)}</p>}
      {set.error && <p className="error" role="alert">{errText(set.error)}</p>}
      {(['app_admin', 'moderator'] as const).map((r) => (
        <section key={r} className="stack" aria-label={r}>
          <h2 className="label">{r === 'app_admin' ? 'App admins' : 'Moderators'}</h2>
          {(staff.data ?? []).filter((s) => s.role === r).map((s) => (
            <div key={s.rider_id + s.role} className="card row small">
              <div className="grow"><Link to={`/admin/riders/${s.rider_id}`}><b>@{s.handle}</b></Link>{s.is_me && <span className="muted"> (you)</span>}
                <div className="tiny muted">Since {fmtDate(s.granted_at)}{s.granted_by_handle ? ` · added by @${s.granted_by_handle}` : ''}</div></div>
              {!(s.is_me && r === 'app_admin') && (
                <button className="btn sm" disabled={set.isPending}
                  onClick={() => { if (window.confirm(`Remove @${s.handle} as ${r === 'app_admin' ? 'an app admin' : 'a moderator'}?`)) set.mutate({ handle: s.handle, role: r, grant: false }) }}>
                  Remove</button>
              )}
            </div>
          ))}
          {(staff.data ?? []).every((s) => s.role !== r) && !staff.isLoading && <p className="small muted" style={{ margin: 0 }}>None.</p>}
        </section>
      ))}
      <form className="card stack" onSubmit={(e) => { e.preventDefault(); set.mutate({ handle: handle.trim(), role, grant: true }, { onSuccess: () => setHandle('') }) }}>
        <b>Add someone</b>
        <input className="input" value={handle} onChange={(e) => setHandle(e.target.value)} placeholder="@handle" aria-label="Handle" autoCapitalize="none" />
        <select className="input" value={role} onChange={(e) => setRole(e.target.value as 'moderator' | 'app_admin')} aria-label="Role">
          <option value="moderator">{ROLE_LABEL.moderator}</option>
          <option value="app_admin">{ROLE_LABEL.app_admin}</option>
        </select>
        <button className="btn ink" disabled={!handle.trim() || set.isPending}>Add</button>
      </form>
    </StaffPage>
  )
}

// =============================================================================
// Action log
// =============================================================================
const KIND_FILTERS: [string | undefined, string][] = [[undefined, 'All'], ['rider', 'Riders'], ['event', 'Events'], ['message', 'Messages'], ['org', 'Crews']]
const ACTION_LABEL: Record<string, string> = {
  ...Object.fromEntries(Object.entries(MOD_ACTIONS).map(([k, v]) => [k, v.label])),
  grant_role: 'Staff role added', revoke_role: 'Staff role removed', edit: 'Edited', create: 'Added', delete: 'Deleted'
}
const show = (v: Json | undefined) => v === undefined || v === null ? '—' : typeof v === 'string' ? v : JSON.stringify(v)

/** The fields an edit changed, as "field: before → after". */
function changes(before: Json | null, after: Json | null) {
  const b = (before ?? {}) as Record<string, Json>
  const a = (after ?? {}) as Record<string, Json>
  return Object.keys({ ...b, ...a }).filter((k) => JSON.stringify(b[k]) !== JSON.stringify(a[k]))
    .map((k) => `${k}: ${show(b[k])} → ${show(a[k])}`)
}

export function AdminLog() {
  const [kind, setKind] = useState<string | undefined>(undefined)
  const q = useStaffActions(kind)
  return (
    <StaffPage title="Action log">
      <div className="badges" role="group" aria-label="Show">
        {KIND_FILTERS.map(([k, label]) => (
          <button key={label} type="button" className="chip" aria-pressed={kind === k}
            style={{ minHeight: 34, border: 0, cursor: 'pointer', ...(kind === k ? { background: 'var(--ink)', color: 'var(--ground)' } : {}) }}
            onClick={() => setKind(k)}>{label}</button>
        ))}
      </div>
      {q.isLoading && <p className="muted">Loading…</p>}
      {q.error && <p className="error">{errText(q.error)}</p>}
      {(q.data ?? []).length === 0 && !q.isLoading && <p className="small muted" style={{ margin: 0 }}>Nothing yet.</p>}
      {(q.data ?? []).map((a) => {
        const diff = a.action === 'edit' ? changes(a.before_row, a.after_row) : []
        return (
          <div key={a.staff_action_id} className="card stack small" style={{ gap: 4 }}>
            <div className="row" style={{ alignItems: 'baseline' }}>
              <b className="grow">{ACTION_LABEL[a.action] ?? a.action}: {a.target_kind === 'rider' && a.target_id.length === 36
                ? <Link to={`/admin/riders/${a.target_id}`}>{a.target_label}</Link> : a.target_label ?? a.target_kind}</b>
              <span className="tiny muted">{fmtDayTime(a.acted_at)}</span>
            </div>
            {a.reason && <span>{a.reason}</span>}
            {diff.map((d) => <span key={d} className="tiny" style={{ fontFamily: 'ui-monospace, monospace', wordBreak: 'break-word' }}>{d}</span>)}
            <span className="tiny muted">@{a.acted_by_handle ?? 'unknown'} · {a.target_kind}{a.report_id ? ' · from a report' : ''}</span>
          </div>
        )
      })}
    </StaffPage>
  )
}
