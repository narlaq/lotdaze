// Host an event. Private by default: a new event is invite-only and its spot stays locked until a
// rider is invited AND RSVPs. The host opens it up on purpose (Limited or Public).
// Using "my current location" stores the precise spot — on purpose, because the host is choosing to
// share it under the reveal rules. (Riders' own locations are never stored; see lib/location.ts.)
import { useNavigate, Link } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { EventForm, blankEvent, type EventFormValues } from '../components/EventForm'
import { Title } from '../components/Street'
import { useCreateEvent, useMe, useSaveSpot, useSetEventDetails } from '../lib/api'
import { fromLocalInput } from '../lib/format'

export function Host() {
  const nav = useNavigate()
  const { data: me } = useMe()
  const create = useCreateEvent()
  const saveSpot = useSaveSpot()
  const setDetails = useSetEventDetails()
  const homeLabel = me?.home ? `${me.home.name}, ${me.home.state}` : ''

  // "Save this spot" first (so the event links to it), then post.
  const post = async (f: EventFormValues) => {
    let spotId = f.spotId || undefined
    if (!spotId && f.saveSpot && f.placeName.trim()) {
      const s = await saveSpot.mutateAsync({ name: f.placeName.trim(), address: f.address.trim(), lat: f.pin?.lat, lng: f.pin?.lng })
        .catch(() => null)
      if (!s) return
      spotId = s.spot_id
    }
    create.mutate({
      type: f.type, title: f.title.trim(), startsAt: fromLocalInput(f.start)!, endsAt: fromLocalInput(f.end),
      areaLabel: f.area!.label, areaPlaceId: f.area?.placeId,
      visibility: f.visibility, hostOrgId: f.hostOrgId || undefined,
      description: f.description, houseRules: f.houseRules, revealAt: fromLocalInput(f.revealAt), requiresRsvp: f.requiresRsvp,
      capacity: f.capacity ? Number(f.capacity) : undefined, placeName: f.placeName.trim() || (f.pin ? 'Spot' : undefined),
      address: f.address, meetNotes: f.meetNotes, lat: f.pin?.lat, lng: f.pin?.lng, spotId
    }, {
      // Then the kind's own details (checked on the form already; if the database still says no, the
      // event exists, so open it in Edit to fix them). Invite-only events open onto the invite box.
      onSuccess: async (e) => {
        const details = Object.fromEntries(Object.entries(f.details).filter(([, v]) => v.trim()))
        if (Object.keys(details).length) {
          const okDetails = await setDetails.mutateAsync({ eventId: e.event_id, details }).then(() => true, () => false)
          if (!okDetails) return nav(`/e/${e.event_id}/edit`, { replace: true })
        }
        nav(`/e/${e.event_id}/manage${f.visibility === 'invite_only' ? '?invite=1' : ''}`, { replace: true })
      }
    })
  }

  return (
    <main className="page no-tabs">
      <Link to="/" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />Home</Link>
      <Title size="lg">Host something</Title>
      <EventForm mode="create" initial={blankEvent()} homeLabel={homeLabel} homePlaceId={me?.home_place_id} myHandle={me?.handle}
        pending={create.isPending || saveSpot.isPending || setDetails.isPending} error={saveSpot.error ?? create.error}
        submitLabel={(f) => (f.visibility === 'invite_only' ? 'Post it, then invite' : 'Post it')}
        onSubmit={post} />
    </main>
  )
}
