// Edit an event. Sends only what changed to fn_update_event, which tells attendees about time or
// spot changes, keeps current guests when you tighten who can see it, and fills open slots from the
// waitlist when you raise the cap.
import { Link, useNavigate, useParams } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { EventForm, type EventFormValues, type Visibility } from '../components/EventForm'
import { Title } from '../components/Street'
import { useEvent, useEventDetails, useEventForEdit, useSaveSpot, useSetEventDetails, useUpdateEvent } from '../lib/api'
import { errText, fromLocalInput, toLocalInput } from '../lib/format'

export function EditEvent() {
  const { id = '' } = useParams()
  const nav = useNavigate()
  const src = useEventForEdit(id)
  const card = useEvent(id)
  const update = useUpdateEvent()
  const saveSpot = useSaveSpot()
  const details = useEventDetails(id)
  const setDetails = useSetEventDetails()

  if (src.isLoading || card.isLoading || details.isLoading) return <main className="page no-tabs"><p className="muted">Loading…</p></main>
  if (src.error || !src.data || !card.data?.card.i_can_manage)
    return <main className="page no-tabs"><p className="error">{src.error ? errText(src.error) : 'Only the host can edit this event.'}</p></main>

  const { event: e, location: loc } = src.data
  const c = card.data.card
  const hasPin = loc?.latitude != null && loc?.longitude != null
  const initial: EventFormValues = {
    type: (e.event_type as unknown as { code: string })?.code ?? 'LOT_DAY',
    title: e.title, start: toLocalInput(e.starts_at), end: toLocalInput(e.ends_at),
    visibility: e.visibility as Visibility, hostOrgId: e.host_org_id ?? '',
    description: e.description ?? '', houseRules: e.house_rules ?? '',
    revealAt: toLocalInput(e.location_reveal_at), requiresRsvp: e.location_requires_rsvp,
    capacity: e.capacity ? String(e.capacity) : '',
    placeName: loc?.place_name ?? '', address: loc?.address ?? '', meetNotes: loc?.meet_notes ?? '',
    spotId: loc?.spot_id ?? '', saveSpot: false,
    area: { label: e.general_area, placeId: e.area_place_id ?? undefined },
    pin: hasPin ? { lat: Number(loc!.latitude), lng: Number(loc!.longitude) } : null,
    details: Object.fromEntries((details.data ?? []).map((d) => [d.key, d.value]))
  }

  // Compare form to what's saved; only changed fields go to the database.
  const save = async (f: EventFormValues) => {
    if (!f.spotId && f.saveSpot && f.placeName.trim()) {
      const s = await saveSpot.mutateAsync({ name: f.placeName.trim(), address: f.address.trim(), lat: f.pin?.lat, lng: f.pin?.lng })
        .catch(() => null)
      if (!s) return
      f = { ...f, spotId: s.spot_id }
    }
    const ch: Record<string, unknown> = {}
    const diff = (key: string, before: unknown, after: unknown) => { if ((before ?? null) !== (after ?? null)) ch[key] = after ?? null }
    diff('event_type_code', initial.type, f.type)
    diff('title', initial.title, f.title.trim())
    diff('starts_at', initial.start, f.start); if ('starts_at' in ch) ch.starts_at = fromLocalInput(f.start)
    diff('ends_at', initial.end, f.end || null); if ('ends_at' in ch) ch.ends_at = fromLocalInput(f.end) ?? null
    diff('visibility', initial.visibility, f.visibility)
    diff('description', initial.description, f.description)
    diff('house_rules', initial.houseRules, f.houseRules)
    diff('location_reveal_at', initial.revealAt, f.revealAt || null); if ('location_reveal_at' in ch) ch.location_reveal_at = fromLocalInput(f.revealAt) ?? null
    diff('location_requires_rsvp', initial.requiresRsvp, f.requiresRsvp)
    diff('capacity', initial.capacity || null, f.capacity || null); if ('capacity' in ch) ch.capacity = f.capacity ? Number(f.capacity) : null
    if (f.area && f.area.label !== initial.area?.label) { ch.general_area = f.area.label; ch.area_place_id = f.area.placeId ?? null }

    const anySpot = !!(f.spotId || f.placeName.trim() || f.address.trim() || f.meetNotes.trim() || f.pin)
    if (!anySpot && loc) ch.spot = null                                   // everything cleared = remove the spot
    else if (anySpot) {
      // A saved spot brings its own place, address and pin; anything typed unlinks it (fn_update_event).
      diff('spot_id', initial.spotId || null, f.spotId || null)
      if (!f.spotId) {
        diff('place_name', initial.placeName, f.placeName.trim())
        diff('address', initial.address, f.address.trim())
        diff('latitude', initial.pin?.lat, f.pin?.lat)
        diff('longitude', initial.pin?.lng, f.pin?.lng)
      }
      diff('meet_notes', initial.meetNotes, f.meetNotes.trim())
    }
    // The kind's own details are saved whole after the event (a new kind can ask for different ones).
    const nextDetails = Object.fromEntries(Object.entries(f.details).filter(([, v]) => v.trim()))
    const detailsChanged = 'event_type_code' in ch || JSON.stringify(nextDetails) !== JSON.stringify(initial.details)
    const saveDetails = () => (detailsChanged ? setDetails.mutateAsync({ eventId: id, details: nextDetails }) : Promise.resolve())
    if (Object.keys(ch).length === 0) return saveDetails().then(() => nav(`/e/${id}/manage`), () => undefined)
    update.mutate({ eventId: id, changes: ch }, {
      onSuccess: () => saveDetails().then(() => nav(`/e/${id}/manage`, { replace: true }), () => undefined)
    })
  }

  return (
    <main className="page no-tabs">
      <Link to={`/e/${id}/manage`} className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />Manage</Link>
      <Title size="lg">Edit event</Title>
      <p className="small muted" style={{ margin: 0 }}>Changing the time or the spot posts a note to everyone who can see the event (it never includes the spot itself).</p>
      <EventForm mode="edit" initial={initial} homeLabel={initial.area?.label ?? ''}
        hostLabel={c.host_org_name ?? undefined}
        pending={update.isPending || saveSpot.isPending || setDetails.isPending} error={saveSpot.error ?? update.error ?? setDetails.error} submitLabel={() => 'Save changes'} onSubmit={save} />
    </main>
  )
}
