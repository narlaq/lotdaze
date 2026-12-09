// Each kind of event asks for what fits it (event_type + event_type_detail, migration 031). These helpers
// keep the Host / Edit form in step when the host picks a kind, and check a detail the way the database
// does (fn_set_event_details), so mistakes show while typing.
import type { EventType, TypeDetail } from './api'

/** Checks one detail field. Null = fine. Same rules as fn_set_event_details. */
export function detailProblem(field: Pick<TypeDetail, 'kind' | 'label' | 'is_required'>, value: string | undefined): string | null {
  const v = (value ?? '').trim()
  if (!v) return field.is_required ? `Fill in ${field.label.toLowerCase()}` : null
  if (field.kind === 'url' && !/^https?:\/\/\S+$/i.test(v)) return 'A link starting with https://'
  if (field.kind === 'money' && !/^[0-9]{1,6}(\.[0-9]{1,2})?$/.test(v.replace(/^\$/, '').replace(/,/g, ''))) return 'An amount, like 20 or 12.50'
  if (v.length > (field.kind === 'url' ? 500 : 300)) return 'Too long'
  return null
}

/** How a saved detail reads on the event page. */
export function showDetail(kind: string, value: string): string {
  if (kind === 'money') return Number(value) === 0 ? 'Free' : `$${Number(value).toLocaleString(undefined, { minimumFractionDigits: value.includes('.') ? 2 : 0 })}`
  return value
}

type Switchable = { type: string; houseRules: string; requiresRsvp: boolean; revealAt: string; spotId: string; saveSpot: boolean
                    capacity: string; details: Record<string, string> }

/** Switch the form to another kind of event. House rules follow the kind unless the host wrote their own;
 *  spot rules start where the kind starts them (create only — an existing event keeps its own);
 *  fields the new kind doesn't use are cleared. */
export function switchKind<F extends Switchable>(f: F, from: EventType | undefined, to: EventType, fields: TypeDetail[], mode: 'create' | 'edit'): F {
  const untouched = !f.houseRules.trim() || f.houseRules === (from?.default_house_rules ?? '')
  const keep = new Set(fields.filter((d) => d.event_type_id === to.event_type_id).map((d) => d.key))
  return {
    ...f,
    type: to.code,
    houseRules: untouched ? to.default_house_rules ?? '' : f.houseRules,
    ...(mode === 'create' ? { requiresRsvp: to.spot_rules === 'hidden' } : {}),
    ...(to.spot_rules === 'none' ? { requiresRsvp: false, revealAt: '' } : {}),
    ...(to.uses_lot_permission ? {} : { spotId: '', saveSpot: false }),
    ...(to.uses_capacity ? {} : { capacity: '' }),
    details: Object.fromEntries(Object.entries(f.details).filter(([k]) => keep.has(k)))
  }
}
