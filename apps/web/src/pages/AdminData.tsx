// /admin/data — the data editor for app admins, like Rec'd It's. The database decides what's editable:
// fn_admin_spec() lists each editable table, its fields and their kinds, and every read and write goes
// through fn_admin_list / _record / _edit / _create / _delete, which only touch what the spec lists and
// log every change (before and after) in the action log. This page just draws forms from the spec.
//   /admin/data           the tables, grouped
//   /admin/data/:entity   search a table, open a row (?id=…), edit it, add one, delete one
import { useEffect, useMemo, useState } from 'react'
import { Link, useParams, useSearchParams } from 'react-router-dom'
import { useAdminCreate, useAdminDelete, useAdminEdit, useAdminList, useAdminRecord, useAdminSpec,
         type AdminEntity, type AdminField, type AdminKey } from '../lib/api'
import type { Json } from '../lib/database.types'
import { errText, fmtDayTime } from '../lib/format'
import { StaffPage } from './Admin'

export function AdminData() {
  const spec = useAdminSpec()
  const groups = useMemo(() => {
    const out = new Map<string, AdminEntity[]>()
    for (const e of spec.data ?? []) out.set(e.group, [...(out.get(e.group) ?? []), e])
    return [...out.entries()]
  }, [spec.data])
  return (
    <StaffPage need="app_admin" title="Data editor">
      <p className="small muted" style={{ margin: 0 }}>Changes take effect right away and are kept in the action log with what they replaced.</p>
      {spec.error && <p className="error">{errText(spec.error)}</p>}
      {groups.map(([group, entities]) => (
        <section key={group} className="stack" aria-label={group}>
          <h2 className="label">{group}</h2>
          {entities.map((e) => (
            <Link key={e.entity} to={`/admin/data/${e.entity}`} className="card row" style={{ textDecoration: 'none' }}>
              <div className="grow"><b>{e.plural}</b>{e.note && <div className="small muted">{e.note}</div>}</div>
              <span aria-hidden>›</span>
            </Link>
          ))}
        </section>
      ))}
    </StaffPage>
  )
}

const parseKey = (raw: string | null): AdminKey | null => {
  if (!raw) return null
  try { return JSON.parse(raw) as AdminKey } catch { return null }
}

export function AdminDataTable() {
  const { entity = '' } = useParams()
  const spec = useAdminSpec()
  const e = spec.data?.find((x) => x.entity === entity)
  const [params, setParams] = useSearchParams()
  const id = parseKey(params.get('id'))
  const adding = params.get('new') === '1'
  const [q, setQ] = useState('')
  const [search, setSearch] = useState('')
  const list = useAdminList(e?.entity, search)
  const open = (key: AdminKey | null, isNew = false) =>
    setParams(key ? { id: JSON.stringify(key) } : isNew ? { new: '1' } : {})

  return (
    <StaffPage need="app_admin" title={e?.plural ?? 'Data editor'} back="/admin/data" backLabel="Data editor">
      {spec.isLoading && <p className="muted">Loading…</p>}
      {spec.data && !e && <p className="error">No such table in the editor.</p>}
      {e && <>
        {e.note && <p className="small muted" style={{ margin: 0 }}>{e.note}</p>}
        {id ? <RecordEditor e={e} id={id} onClose={() => open(null)} />
          : adding ? <NewRecord e={e} onDone={(key) => open(key)} onCancel={() => open(null)} />
          : <>
            <form className="row" onSubmit={(ev) => { ev.preventDefault(); setSearch(q.trim()) }}>
              <input className="input grow" value={q} onChange={(ev) => setQ(ev.target.value)} placeholder="Search" aria-label="Search" />
              <button className="btn ink">Find</button>
            </form>
            {e.can_create && <button className="btn" onClick={() => open(null, true)}>Add a {e.singular.toLowerCase()}</button>}
            {list.isLoading && <p className="muted">Loading…</p>}
            {list.error && <p className="error">{errText(list.error)}</p>}
            {(list.data ?? []).length === 0 && !list.isLoading && <p className="small muted" style={{ margin: 0 }}>Nothing matches.</p>}
            {(list.data ?? []).map((row) => (
              <button key={JSON.stringify(row.id)} className="card row" style={{ textAlign: 'left', cursor: 'pointer', width: '100%' }} onClick={() => open(row.id)}>
                <div className="grow"><b>{row.label}</b>{row.sub && <div className="small muted">{row.sub}</div>}</div>
                <span aria-hidden>›</span>
              </button>
            ))}
            {(list.data ?? []).length === 200 && <span className="tiny muted">Showing the first 200 — search to narrow it down.</span>}
          </>}
      </>}
    </StaffPage>
  )
}

// ---------- One field, drawn from its spec ----------
/** What a form holds for one field. JSON fields are edited as text and parsed on save. */
type Draft = Record<string, Json | undefined>

function toForm(f: AdminField, v: Json | undefined): Json | undefined {
  if (f.type === 'json') return v === undefined ? '' : JSON.stringify(v)
  return v
}
/** The value to send, or an error to show. */
function fromForm(f: AdminField, v: Json | undefined): { value?: Json; error?: string } {
  if (f.type === 'json') {
    const text = String(v ?? '').trim()
    if (!text) return { value: null }
    try { return { value: JSON.parse(text) as Json } } catch { return { error: `${f.label}: not valid JSON` } }
  }
  if (f.type === 'number') return { value: v === '' || v === undefined || v === null ? null : Number(v) }
  if (f.type === 'text' || f.type === 'textarea') return { value: typeof v === 'string' && v.trim() === '' ? null : (v ?? null) }
  return { value: v ?? null }
}

function FieldInput({ f, value, onChange, disabled }: { f: AdminField; value: Json | undefined; onChange: (v: Json) => void; disabled?: boolean }) {
  const refList = useAdminList(f.type === 'ref' ? f.ref : undefined, '')
  const label = <span className="small"><b>{f.label}</b>{f.required ? ' *' : ''}{f.hint && <span className="muted"> — {f.hint}</span>}</span>
  switch (f.type) {
    case 'boolean':
      return <label className="check"><input type="checkbox" checked={!!value} disabled={disabled} onChange={(e) => onChange(e.target.checked)} />{label}</label>
    case 'textarea':
      return <label className="field">{label}<textarea className="input" rows={4} maxLength={f.max} disabled={disabled}
        value={String(value ?? '')} onChange={(e) => onChange(e.target.value)} /></label>
    case 'json':
      return <label className="field">{label}<textarea className="input" rows={2} disabled={disabled} style={{ fontFamily: 'ui-monospace, monospace' }}
        value={String(value ?? '')} onChange={(e) => onChange(e.target.value)} /></label>
    case 'number':
      return <label className="field">{label}<input className="input" type="number" disabled={disabled}
        value={value === null || value === undefined ? '' : String(value)} onChange={(e) => onChange(e.target.value)} /></label>
    case 'choice':
      return <label className="field">{label}<select className="input" disabled={disabled} value={String(value ?? '')} onChange={(e) => onChange(e.target.value)}>
        {value === undefined || value === null ? <option value="">Pick one</option> : null}
        {(f.options ?? []).map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select></label>
    case 'multi': {
      const picked = Array.isArray(value) ? (value as string[]) : []
      return (
        <fieldset className="stack" style={{ border: 0, padding: 0, margin: 0, gap: 4 }}><legend>{label}</legend>
          {(f.options ?? []).map(([v, l]) => (
            <label key={v} className="check"><input type="checkbox" disabled={disabled} checked={picked.includes(v)}
              onChange={(e) => onChange(e.target.checked ? [...picked, v] : picked.filter((x) => x !== v))} /><span>{l}</span></label>
          ))}
        </fieldset>
      )
    }
    case 'ref':
      return <label className="field">{label}<select className="input" disabled={disabled} value={value === null || value === undefined ? '' : String(value)}
        onChange={(e) => { const row = refList.data?.find((r) => String(Object.values(r.id)[0]) === e.target.value); if (row) onChange(Object.values(row.id)[0]) }}>
        <option value="">Pick one</option>
        {(refList.data ?? []).map((r) => { const v = String(Object.values(r.id)[0]); return <option key={v} value={v}>{r.label}</option> })}</select></label>
    default:
      return <label className="field">{label}<input className="input" maxLength={f.max} disabled={disabled}
        value={String(value ?? '')} onChange={(e) => onChange(e.target.value)} /></label>
  }
}

// ---------- Editing a row ----------
function RecordEditor({ e, id, onClose }: { e: AdminEntity; id: AdminKey; onClose: () => void }) {
  const rec = useAdminRecord(e.entity, id)
  const edit = useAdminEdit()
  const del = useAdminDelete()
  const [draft, setDraft] = useState<Draft>({})
  const [reason, setReason] = useState('')
  const [problem, setProblem] = useState<string | null>(null)
  const [saved, setSaved] = useState(false)
  const [deleting, setDeleting] = useState(false)

  // Fill the form whenever the row (re)loads.
  useEffect(() => {
    if (!rec.data) return
    setDraft(Object.fromEntries(e.fields.map((f) => [f.name, toForm(f, rec.data.values[f.name])])))
  }, [rec.data, e.fields])

  if (rec.isLoading) return <p className="muted">Loading…</p>
  if (rec.error) return <><p className="error">{errText(rec.error)}</p><button className="btn" onClick={onClose}>Back to the list</button></>
  if (!rec.data) return null

  const original = Object.fromEntries(e.fields.map((f) => [f.name, toForm(f, rec.data.values[f.name])]))
  const changed = e.fields.filter((f) => !f.create_only && JSON.stringify(draft[f.name] ?? null) !== JSON.stringify(original[f.name] ?? null))

  const save = () => {
    setProblem(null); setSaved(false)
    const patch: Record<string, Json> = {}
    for (const f of changed) {
      const r = fromForm(f, draft[f.name])
      if (r.error) { setProblem(r.error); return }
      patch[f.name] = r.value ?? null
    }
    edit.mutate({ entity: e.entity, id: rec.data.id, patch, reason: reason.trim() }, { onSuccess: () => { setReason(''); setSaved(true) } })
  }

  return (
    <section className="stack">
      <button className="link-btn" style={{ alignSelf: 'flex-start' }} onClick={onClose}>‹ All {e.plural.toLowerCase()}</button>
      <div className="card stack">
        <b>{rec.data.label}</b>
        {e.fields.map((f) => (
          <FieldInput key={f.name} f={f} value={draft[f.name]} disabled={f.create_only}
            onChange={(v) => { setSaved(false); setDraft({ ...draft, [f.name]: v }) }} />
        ))}
        {e.fields.some((f) => f.create_only) && <span className="tiny muted">Greyed-out fields are set when it’s added and can’t change.</span>}
        <input className="input" value={reason} maxLength={1000} onChange={(ev) => setReason(ev.target.value)} placeholder="Why (optional, kept in the log)" aria-label="Why" />
        {problem && <p className="error" role="alert">{problem}</p>}
        {edit.error && <p className="error" role="alert">{errText(edit.error)}</p>}
        {saved && <p className="small" role="status" style={{ margin: 0 }}>Saved ✓</p>}
        <button className="btn ink" disabled={changed.length === 0 || edit.isPending} onClick={save}>
          {edit.isPending ? 'Saving…' : changed.length ? `Save ${changed.length} change${changed.length === 1 ? '' : 's'}` : 'No changes'}</button>
      </div>

      {e.can_delete && (deleting ? (
        <div className="card stack" style={{ borderColor: 'var(--stop)' }}>
          <b>Delete {rec.data.label}?</b>
          <input className="input" value={reason} maxLength={1000} onChange={(ev) => setReason(ev.target.value)} placeholder="Why (kept in the log)" aria-label="Why delete" />
          {del.error && <p className="error" role="alert">{errText(del.error)}</p>}
          <div className="row">
            <button className="btn grow" onClick={() => setDeleting(false)}>Keep it</button>
            <button className="btn paint grow" disabled={reason.trim().length < 3 || del.isPending}
              onClick={() => del.mutate({ entity: e.entity, id: rec.data.id, reason: reason.trim() }, { onSuccess: onClose })}>Delete</button>
          </div>
        </div>
      ) : <button className="btn" onClick={() => setDeleting(true)}>Delete this {e.singular.toLowerCase()}…</button>)}

      <section className="stack" aria-label="History">
        <h2 className="label">History</h2>
        {rec.data.history.length === 0 && <p className="small muted" style={{ margin: 0 }}>No changes through the editor yet.</p>}
        {rec.data.history.map((h, i) => (
          <div key={i} className="small" style={{ borderLeft: '3px solid var(--line)', paddingLeft: 8 }}>
            <b>{h.action === 'edit' ? 'Edited' : h.action === 'create' ? 'Added' : h.action}</b> by @{h.by ?? 'unknown'} · <span className="muted">{fmtDayTime(h.at)}</span>
            {h.reason && <div>{h.reason}</div>}
            {h.action === 'edit' && Object.keys(h.after ?? {}).filter((k) => JSON.stringify(h.before?.[k]) !== JSON.stringify(h.after?.[k])).map((k) => (
              <div key={k} className="tiny" style={{ fontFamily: 'ui-monospace, monospace', wordBreak: 'break-word' }}>
                {k}: {JSON.stringify(h.before?.[k] ?? null)} → {JSON.stringify(h.after?.[k] ?? null)}</div>
            ))}
          </div>
        ))}
      </section>
    </section>
  )
}

// ---------- Adding a row ----------
function NewRecord({ e, onDone, onCancel }: { e: AdminEntity; onDone: (key: AdminKey) => void; onCancel: () => void }) {
  const create = useAdminCreate()
  const [draft, setDraft] = useState<Draft>(() => Object.fromEntries(e.fields.map((f) => [f.name, f.type === 'boolean' ? false : f.type === 'multi' ? [] : undefined])))
  const [problem, setProblem] = useState<string | null>(null)
  const submit = () => {
    setProblem(null)
    const values: Record<string, Json> = {}
    for (const f of e.fields) {
      const r = fromForm(f, draft[f.name])
      if (r.error) { setProblem(r.error); return }
      if (r.value !== null && r.value !== undefined) values[f.name] = r.value
    }
    create.mutate({ entity: e.entity, values }, { onSuccess: (res) => onDone(res.id) })
  }
  return (
    <section className="card stack">
      <b>New {e.singular.toLowerCase()}</b>
      {e.fields.map((f) => <FieldInput key={f.name} f={f} value={draft[f.name]} onChange={(v) => setDraft({ ...draft, [f.name]: v })} />)}
      {problem && <p className="error" role="alert">{problem}</p>}
      {create.error && <p className="error" role="alert">{errText(create.error)}</p>}
      <div className="row">
        <button className="btn grow" onClick={onCancel}>Cancel</button>
        <button className="btn ink grow" disabled={create.isPending} onClick={submit}>{create.isPending ? 'Adding…' : 'Add'}</button>
      </div>
    </section>
  )
}
