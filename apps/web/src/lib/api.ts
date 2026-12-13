// Every database call the app makes lives in this file. Reads are views (vw_*) or tables guarded by
// RLS; writes are the fn_* workflow functions from supabase/migrations. If you know the SQL, you can
// read this file top to bottom and see exactly what the app asks Postgres for.
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { supabase, supabaseAnonKey, type EventCard, type RsvpResponse, type Tables, type Views } from './supabase'
import type { Json } from './database.types'
import { prepareImage } from './images'

/** Throw database errors so React Query (and our screens) can show them. */
function ok<T>(r: { data: T; error: unknown }): NonNullable<T> {
  if (r.error) throw r.error
  return r.data as NonNullable<T>
}
/** Same, for single-row reads where "no row" (null) is a normal answer. */
function maybe<T>(r: { data: T; error: unknown }): T {
  if (r.error) throw r.error
  return r.data
}

// =============================================================================
// Me
// =============================================================================
// My own row comes from vw_me (all my columns + privacy settings). Other riders' personal
// columns aren't readable from the rider table at all — see migration 015.
type MeRow = Views<'vw_me'>
export type Me = Omit<MeRow, 'rider_id' | 'handle' | 'share_stats'> & {
  rider_id: string; handle: string; share_stats: boolean; home?: Tables<'place'> | null
}

export async function fetchMe(): Promise<Me | null> {
  const { data: u } = await supabase.auth.getUser()
  if (!u.user) return null
  const rider = maybe(await supabase.from('vw_me').select('*').maybeSingle())
  if (!rider?.rider_id) return null
  const home = rider.home_place_id
    ? maybe(await supabase.from('place').select('*').eq('place_id', rider.home_place_id).maybeSingle())
    : null
  return { ...rider, rider_id: rider.rider_id, handle: rider.handle as string, share_stats: !!rider.share_stats, home }
}

/** My rider id (for updates to my own row). */
async function myId(): Promise<string> {
  const r = maybe(await supabase.from('vw_me').select('rider_id').maybeSingle())
  if (!r?.rider_id) throw new Error('Not signed in')
  return r.rider_id
}

export const useMe = () => useQuery({ queryKey: ['me'], queryFn: fetchMe })

export function useCreateProfile() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { handle: string; displayName?: string; homePlaceId: number; homeLabel: string; findable?: boolean }) => {
      ok(await supabase.rpc('fn_create_profile', {
        p_handle: v.handle, p_attest_18: true, p_accept_terms: true,
        p_display_name: v.displayName || undefined, p_home_area: v.homeLabel
      }))
      const id = await myId()
      ok(await supabase.from('rider').update({ home_place_id: v.homePlaceId }).eq('rider_id', id))
      // Search is on by default (035); unticking the box on Welcome turns it off right away.
      if (v.findable === false) ok(await supabase.from('rider_privacy').update({ findable: false }).eq('rider_id', id))
    },
    onSuccess: () => qc.invalidateQueries({ queryKey: ['me'] })
  })
}

export function useUpdateMe() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (patch: { home_place_id?: number; home_area?: string; share_stats?: boolean; bio?: string }) => {
      ok(await supabase.from('rider').update(patch).eq('rider_id', await myId()))
    },
    onSuccess: () => qc.invalidateQueries()
  })
}

// =============================================================================
// Places (city picker)
// =============================================================================
export type Place = { place_id: number; name: string; state: string; label: string }

export function usePlaceSearch(q: string) {
  return useQuery({
    queryKey: ['places', q],
    enabled: q.trim().length >= 2,
    queryFn: async () => ok(await supabase.rpc('fn_search_places', { p_query: q, p_limit: 8 })) as Place[]
  })
}

// =============================================================================
// Events near …  (see 010_geo.sql: distances go to the town, never the spot)
// =============================================================================
export type NearOrigin =
  | { kind: 'home' }
  | { kind: 'place'; placeId: number; label: string }
  | { kind: 'device'; lat: number; lng: number }        // already rounded; never stored

export type NearEvent = { event_id: string; distance_miles: number; area_label: string; card: EventCard }

export function useEventsNear(origin: NearOrigin | null, miles: number) {
  return useQuery({
    queryKey: ['near', origin, miles],
    enabled: !!origin,
    queryFn: async (): Promise<NearEvent[]> => {
      const r =
        origin!.kind === 'home' ? await supabase.rpc('fn_events_near_home', { p_miles: miles })
        : origin!.kind === 'place' ? await supabase.rpc('fn_events_near_place', { p_place_id: origin!.placeId, p_miles: miles })
        : await supabase.rpc('fn_events_near', { p_lat: origin!.lat, p_lng: origin!.lng, p_miles: miles })
      return (ok(r) as unknown as NearEvent[])
    }
  })
}

/** Badges for a set of events in one call (permission / officials / house rules). */
export function useDecorum(ids: string[]) {
  return useQuery({
    queryKey: ['decorum', ids],
    enabled: ids.length > 0,
    queryFn: async () => {
      const rows = ok(await supabase.from('vw_event_decorum').select('*').in('event_id', ids))
      return new Map(rows.map((r) => [r.event_id!, r]))
    }
  })
}

// =============================================================================
// One event
// =============================================================================
export function useEvent(id: string) {
  return useQuery({
    queryKey: ['event', id],
    queryFn: async () => {
      const card = maybe(await supabase.from('vw_event_card').select('*').eq('event_id', id).maybeSingle())
      if (!card) return null
      const decorum = maybe(await supabase.from('vw_event_decorum').select('*').eq('event_id', id).maybeSingle())
      const extra = maybe(await supabase.from('event').select('location_requires_rsvp, house_rules').eq('event_id', id).maybeSingle())
      return { card, decorum, requiresRsvp: !!extra?.location_requires_rsvp }
    }
  })
}

export function useAttendees(id: string) {
  return useQuery({
    queryKey: ['attendees', id],
    queryFn: async () => ok(await supabase.from('vw_event_attendees').select('*').eq('event_id', id).order('responded_at'))
  })
}

export function useRsvp() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { eventId: string; response: RsvpResponse; ackRules?: boolean }) =>
      ok(await supabase.rpc('fn_submit_rsvp', { p_event: v.eventId, p_response: v.response, p_ack_rules: !!v.ackRules })),
    onSuccess: () => qc.invalidateQueries()   // tallies, my RSVP, chat membership, spot visibility
  })
}

export type NewEvent = {
  type: string; title: string; startsAt: string; endsAt?: string; areaLabel: string; areaPlaceId?: number
  visibility: 'public' | 'friends' | 'org' | 'invite_only'; hostOrgId?: string
  description?: string; houseRules?: string; revealAt?: string; requiresRsvp?: boolean; capacity?: number
  placeName?: string; address?: string; lat?: number; lng?: number; meetNotes?: string
  spotId?: string            // a saved spot: its place, address and pin come from the spot
}

export function useCreateEvent() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: NewEvent) => {
      const e = ok(await supabase.rpc('fn_create_event', {
        p_event_type_code: v.type, p_title: v.title, p_starts_at: v.startsAt, p_general_area: v.areaLabel,
        p_visibility: v.visibility, p_host_org_id: v.hostOrgId, p_ends_at: v.endsAt || undefined,
        p_description: v.description || undefined, p_house_rules: v.houseRules || undefined,
        p_location_reveal_at: v.revealAt || undefined, p_location_requires_rsvp: !!v.requiresRsvp,
        p_capacity: v.capacity || undefined, p_place_name: v.placeName || undefined, p_address: v.address || undefined,
        p_latitude: v.lat, p_longitude: v.lng, p_meet_notes: v.meetNotes || undefined,
        p_spot_id: v.spotId || undefined
      }))
      if (v.areaPlaceId) ok(await supabase.from('event').update({ area_place_id: v.areaPlaceId }).eq('event_id', e.event_id))
      return e
    },
    onSuccess: () => qc.invalidateQueries()
  })
}

// ---------- Hosting: list, edit, updates, view-as ----------
/** Every event I can manage — drafts, upcoming and past. */
export const useHostedEvents = () =>
  useQuery({
    queryKey: ['hosted'],
    queryFn: async () => ok(await supabase.from('vw_my_hosted_events').select('*').order('starts_at', { ascending: true }))
  })

export const useHostedEvent = (id: string) =>
  useQuery({
    queryKey: ['hosted', id],
    queryFn: async () => maybe(await supabase.from('vw_my_hosted_events').select('*').eq('event_id', id).maybeSingle())
  })

// ---------- After-event report (006, 024) ----------
// Hosts file it once the event has started; filing again amends it. Only hosts and moderators can
// read it; the public stats use totals only.
export type EventReport = Tables<'event_report'>
export const useEventReport = (eventId: string) =>
  useQuery({
    queryKey: ['event_report', eventId],
    queryFn: async () => maybe(await supabase.from('event_report').select('*').eq('event_id', eventId).maybeSingle())
  })

export type EventReportInput = {
  eventId: string; attendance: number | null; lotLeftClean: boolean | null; incidentCount: number
  incidentSummary: string; policeContact: string; notes: string
}
export function useFileEventReport() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: EventReportInput) =>
      ok(await supabase.rpc('fn_file_event_report', {
        p_event: v.eventId, p_attendance_estimate: v.attendance as number, p_lot_left_clean: v.lotLeftClean ?? undefined,
        p_incident_count: v.incidentCount, p_incident_summary: v.incidentSummary || undefined,
        p_police_contact: v.policeContact, p_notes: v.notes || undefined
      })),
    onSuccess: (_r, v) => {
      qc.invalidateQueries({ queryKey: ['event_report', v.eventId] })
      qc.invalidateQueries({ queryKey: ['hosted'] })
      qc.invalidateQueries({ queryKey: ['notifications'] })
    }
  })
}

/** The raw event + spot, for the edit form (hosts can read both). */
export function useEventForEdit(id: string) {
  return useQuery({
    queryKey: ['event-edit', id],
    queryFn: async () => {
      const event = ok(await supabase.from('event').select('*, event_type(code)').eq('event_id', id).single())
      const location = maybe(await supabase.from('event_location').select('*').eq('event_id', id).maybeSingle())
      return { event, location }
    }
  })
}

/**
 * Save edits. `changes` holds only what changed, e.g. { title: 'New name', ends_at: null }.
 * The database (fn_update_event) tells attendees about time/spot changes, keeps current
 * guests when you tighten who can see it, and promotes the waitlist if you raise the cap.
 */
export function useUpdateEvent() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { eventId: string; changes: Record<string, unknown> }) =>
      ok(await supabase.rpc('fn_update_event', { p_event: v.eventId, p_changes: v.changes as Json })),
    onSuccess: () => qc.invalidateQueries()
  })
}

export function useEventUpdates(eventId: string) {
  return useQuery({
    queryKey: ['event-updates', eventId],
    queryFn: async () => ok(await supabase.from('event_update').select('*').eq('event_id', eventId).order('created_at', { ascending: false }))
  })
}

/** Post a note to everyone who can see the event. kind 'canceled' also cancels it. */
export function usePostEventUpdate() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { eventId: string; body: string; kind: 'info' | 'heads_up' | 'canceled' }) =>
      ok(await supabase.rpc('fn_post_event_update', { p_event: v.eventId, p_body: v.body, p_kind: v.kind })),
    onSuccess: () => qc.invalidateQueries()
  })
}

export type Audience = 'stranger' | 'friend' | 'crew' | 'invited' | 'going'
export type ViewAs = { audience: Audience; at: string; rsvp: 'going' | null; sees_event: boolean; sees_spot: boolean; reason: string }

/** Host preview: what a made-up rider of this kind would see, now or at a given time. */
export function useViewAs(eventId: string, audience: Audience | null, at?: string) {
  return useQuery({
    queryKey: ['view-as', eventId, audience, at],
    enabled: !!audience,
    queryFn: async () => ok(await supabase.rpc('fn_event_view_as', { p_event: eventId, p_audience: audience!, p_at: at })) as unknown as ViewAs
  })
}

// ---------- Invites ----------
// Who's been invited to an event. RLS shows the host side every invite; a guest sees only their own.
export type EventInvite = Tables<'event_invite'> & { label: string; kind: 'rider' | 'crew' }

export function useEventInvites(eventId: string, enabled: boolean) {
  return useQuery({
    queryKey: ['invites', eventId],
    enabled,
    queryFn: async () => {
      const rows = ok(await supabase.from('event_invite').select('*').eq('event_id', eventId)
        .neq('status', 'revoked').order('created_at'))
      const riderIds = rows.flatMap((r) => (r.invited_rider_id ? [r.invited_rider_id] : []))
      const orgIds = rows.flatMap((r) => (r.invited_org_id ? [r.invited_org_id] : []))
      const riders = riderIds.length ? ok(await supabase.from('rider').select('rider_id, handle').in('rider_id', riderIds)) : []
      const orgs = orgIds.length ? ok(await supabase.from('org').select('org_id, name').in('org_id', orgIds)) : []
      const handle = new Map(riders.map((r) => [r.rider_id, r.handle as string]))
      const name = new Map(orgs.map((o) => [o.org_id, o.name]))
      return rows.map((r): EventInvite => r.invited_rider_id
        ? { ...r, kind: 'rider', label: handle.get(r.invited_rider_id) ?? 'rider' }
        : { ...r, kind: 'crew', label: name.get(r.invited_org_id!) ?? 'crew' })
    }
  })
}

/** Invite one rider (by exact handle) or one crew you admin. The database decides who may invite. */
export function useInvite() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { eventId: string; handle?: string; orgId?: string }) => {
      let riderId: string | undefined
      if (v.handle) {
        const h = v.handle.trim().replace(/^@/, '')
        const r = ok(await supabase.rpc('fn_find_rider', { p_handle: h }))[0]
        if (!r) throw new Error(`No rider called @${h}`)
        riderId = r.rider_id
      }
      return ok(await supabase.rpc('fn_invite_to_event', { p_event: v.eventId, p_rider: riderId, p_org: v.orgId }))
    },
    onSuccess: (_d, v) => qc.invalidateQueries({ queryKey: ['invites', v.eventId] })
  })
}

export function useRevokeInvite() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { eventId: string; inviteId: string }) =>
      ok(await supabase.rpc('fn_revoke_event_invite', { p_invite: v.inviteId })),
    onSuccess: (_d, v) => qc.invalidateQueries({ queryKey: ['invites', v.eventId] })
  })
}

/** The kinds of event, with what each one asks for (labels, spot rules, lot permission, route, jobs…; 031). */
export function useEventTypes() {
  return useQuery({
    queryKey: ['event_types'],
    staleTime: Infinity,
    queryFn: async () => ok(await supabase.from('event_type').select('*').order('sort_order'))
  })
}
export type EventType = Tables<'event_type'>

/** The extra fields each kind of event asks for (who a memorial ride is for, track fee, …). */
export function useTypeDetails() {
  return useQuery({
    queryKey: ['event_type_details'],
    staleTime: Infinity,
    queryFn: async () => ok(await supabase.from('event_type_detail').select('*').order('sort_order'))
  })
}
export type TypeDetail = Tables<'event_type_detail'>

/** An event's answers to those fields. A detail that gives away a location (a ride's destination)
 *  only comes back to riders who can see the spot (fn_event_details). */
export const useEventDetails = (eventId: string) =>
  useQuery({ queryKey: ['event-details', eventId], queryFn: async () => ok(await supabase.rpc('fn_event_details', { p_event: eventId })) })

/** Save an event's details — the whole set; anything left out is cleared. The database checks each field. */
export function useSetEventDetails() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { eventId: string; details: Record<string, string> }) =>
      ok(await supabase.rpc('fn_set_event_details', { p_event: v.eventId, p_details: v.details })),
    onSuccess: (_d, v) => qc.invalidateQueries({ queryKey: ['event-details', v.eventId] })
  })
}

// =============================================================================
// Messaging
// =============================================================================
export const useConversations = () =>
  useQuery({
    queryKey: ['conversations'],
    queryFn: async () => ok(await supabase.from('vw_my_conversations').select('*').order('last_message_at', { ascending: false, nullsFirst: false }))
  })

export function useEventConversationId(eventId: string) {
  return useQuery({
    queryKey: ['event-conv', eventId],
    queryFn: async () => maybe(await supabase.from('conversation').select('conversation_id').eq('event_id', eventId).maybeSingle())?.conversation_id ?? null
  })
}

export type ThreadMessage = Tables<'message'> & { handle: string | null }

export function useThread(conversationId: string | undefined) {
  return useQuery({
    queryKey: ['thread', conversationId],
    enabled: !!conversationId,
    queryFn: async () => {
      const conv = maybe(await supabase.from('vw_my_conversations').select('*').eq('conversation_id', conversationId!).maybeSingle())
      const msgs = ok(await supabase.from('message').select('*').eq('conversation_id', conversationId!).order('created_at').limit(300))
      const ids = [...new Set(msgs.map((m) => m.sender_id).filter(Boolean))] as string[]
      const riders = ids.length ? ok(await supabase.from('rider').select('rider_id, handle').in('rider_id', ids)) : []
      const handle = new Map(riders.map((r) => [r.rider_id, r.handle as string]))
      return { conv, messages: msgs.map((m) => ({ ...m, handle: m.sender_id ? handle.get(m.sender_id) ?? null : null })) as ThreadMessage[] }
    }
  })
}

export function useSendMessage(conversationId: string) {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { body: string; kind?: 'text' | 'location'; replyTo?: string }) =>
      ok(await supabase.rpc('fn_send_message', { p_conv: conversationId, p_body: v.body, p_kind: v.kind ?? 'text', p_reply_to: v.replyTo })),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ['thread', conversationId] })
      qc.invalidateQueries({ queryKey: ['conversations'] })
    }
  })
}

export async function markRead(conversationId: string) {
  await supabase.rpc('fn_mark_read', { p_conv: conversationId })
}

export async function deleteMessage(messageId: string) {
  ok(await supabase.rpc('fn_delete_message', { p_message: messageId }))
}

export const useFriends = () =>
  useQuery({
    queryKey: ['friends'],
    queryFn: async () => ok(await supabase.from('vw_my_connections').select('*').eq('status', 'accepted'))
  })

// =============================================================================
// People: friends, requests, blocks, finding riders, QR codes, privacy
// =============================================================================
/** Everyone I'm connected to: friends ('accepted'), requests ('incoming' / 'outgoing'), and riders I blocked. */
export const usePeople = () =>
  useQuery({
    queryKey: ['people'],
    queryFn: async () => ok(await supabase.from('vw_my_connections').select('*').order('handle'))
  })

export type FoundRider = { rider_id: string; handle: string; display_name: string | null; avatar_url: string | null; relation: string }

/** Exact @handle — always works, one rider or none. */
export function useFindRider(handle: string, enabled = true) {
  const h = handle.trim().replace(/^@/, '')
  return useQuery({
    queryKey: ['find-rider', h.toLowerCase()],
    enabled: enabled && h.length >= 3,
    queryFn: async () => (ok(await supabase.rpc('fn_find_rider', { p_handle: h }))[0] ?? null) as FoundRider | null
  })
}

/** Search by part of a handle or name — riders with "Let riders find me" on (the default since 035). */
export function useSearchRiders(q: string) {
  const s = q.trim().replace(/^@/, '')
  return useQuery({
    queryKey: ['search-riders', s.toLowerCase()],
    enabled: s.length >= 2,
    queryFn: async () => ok(await supabase.rpc('fn_search_riders', { p_query: s })) as FoundRider[]
  })
}

export const useRodeWith = () =>
  useQuery({
    queryKey: ['rode-with'],
    queryFn: async () => ok(await supabase.rpc('fn_rode_with_suggestions', {}))
  })

/** One hook for every friend action; each is a database function that checks the rules. */
export function usePeopleAction() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { action: 'request' | 'accept' | 'decline' | 'remove' | 'block' | 'unblock'; riderId: string }) => {
      const p = { p_other: v.riderId }
      switch (v.action) {
        case 'request': return ok(await supabase.rpc('fn_request_connection', p))
        case 'accept':  return ok(await supabase.rpc('fn_respond_connection', { ...p, p_accept: true }))
        case 'decline': return ok(await supabase.rpc('fn_respond_connection', { ...p, p_accept: false }))
        case 'remove':  return ok(await supabase.rpc('fn_remove_connection', p))
        case 'block':   return ok(await supabase.rpc('fn_block_rider', p))
        case 'unblock': return ok(await supabase.rpc('fn_unblock_rider', p))
      }
    },
    onSuccess: () => qc.invalidateQueries()
  })
}

// ---------- Rider profile (017): handle, garage, crews they chose to show ----------
export type ProfileBike = { bike_id: string; make: string; model: string; year: number | null; nickname: string | null; photo_url: string | null; is_primary: boolean }
export type ProfileCrew = { org_id: string; name: string; slug: string; org_type: string; role: string }
export type RiderProfile = Omit<Views<'vw_rider_profile'>, 'garage' | 'crews'> & { garage: ProfileBike[] | null; crews: ProfileCrew[] | null }

/** One rider's profile as I'm allowed to see it (null = not visible to me / doesn't exist). */
export function useRiderProfile(handle: string) {
  return useQuery({
    queryKey: ['profile', handle.toLowerCase()],
    queryFn: async () => maybe(await supabase.from('vw_rider_profile').select('*').eq('handle', handle).maybeSingle()) as RiderProfile | null
  })
}

export function useShowCrewOnProfile() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { orgId: string; show: boolean }) =>
      ok(await supabase.rpc('fn_show_crew_on_profile', { p_org: v.orgId, p_show: v.show })),
    onSuccess: () => qc.invalidateQueries({ queryKey: ['orgs'] })
  })
}

/** Open (or find) a DM. Non-friends get a message request, if their DM setting allows it. */
export function useStartDm() {
  return useMutation({
    mutationFn: async (riderId: string) => ok(await supabase.rpc('fn_start_dm', { p_other: riderId }))
  })
}

/** My QR code. Each code lasts 3 minutes; refetches itself before it runs out. */
export function useMyRiderCode() {
  return useQuery({
    queryKey: ['my-code'],
    queryFn: async () => ok(await supabase.rpc('fn_my_rider_code', {}))[0],
    refetchInterval: 60_000
  })
}

export function usePeekCode(code: string) {
  return useQuery({
    queryKey: ['peek-code', code],
    queryFn: async () => (ok(await supabase.rpc('fn_peek_rider_code', { p_code: code }))[0] ?? null) as FoundRider | null
  })
}

export function useRedeemCode() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (code: string) => ok(await supabase.rpc('fn_redeem_rider_code', { p_code: code })),
    onSuccess: () => qc.invalidateQueries()
  })
}

export type PrivacyPatch = Partial<Pick<Tables<'rider_privacy'>, 'findable' | 'profile_circle' | 'home_circle' | 'dm_circle' | 'guest_list'>>

export function useUpdatePrivacy() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (patch: PrivacyPatch) =>
      ok(await supabase.from('rider_privacy').update(patch).eq('rider_id', await myId())),
    onSuccess: () => qc.invalidateQueries({ queryKey: ['me'] })
  })
}

// =============================================================================
// Crews
// =============================================================================
export const useMyOrgs = () =>
  useQuery({ queryKey: ['orgs'], queryFn: async () => ok(await supabase.from('vw_my_orgs').select('*').order('name')) })

export function useCreateOrg() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { name: string; slug: string; type: string; joinPolicy: 'open' | 'request' | 'invite_only'; homeArea?: string }) =>
      ok(await supabase.rpc('fn_create_org', { p_name: v.name, p_slug: v.slug, p_org_type: v.type, p_join_policy: v.joinPolicy, p_home_area: v.homeArea })),
    onSuccess: () => qc.invalidateQueries()
  })
}

// ---------- One crew: page, roster, edit, membership (018) ----------
export const useOrg = (slug: string) =>
  useQuery({
    queryKey: ['org', slug],
    queryFn: async () => maybe(await supabase.from('vw_org_card').select('*').eq('slug', slug).maybeSingle())
  })

/** Who's in it. The database decides what I may see (members / open roster / admins see requests too). */
export const useOrgRoster = (orgId?: string | null) =>
  useQuery({
    queryKey: ['org-roster', orgId],
    enabled: !!orgId,
    queryFn: async () => ok(await supabase.from('vw_org_roster').select('*').eq('org_id', orgId!).order('handle'))
  })

export type OrgPatch = Partial<Pick<Tables<'org'>, 'name' | 'org_type' | 'bio' | 'home_area' | 'instagram' | 'join_policy' | 'is_listed' | 'roster_public'>>

/** Admins edit details directly; RLS (p_org_update) + column grants say who and which fields. */
export function useUpdateOrg() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { orgId: string; patch: OrgPatch }) => {
      const rows = ok(await supabase.from('org').update(v.patch).eq('org_id', v.orgId).select('org_id'))
      if (!rows.length) throw new Error('Only crew admins can change this')
    },
    onSuccess: () => qc.invalidateQueries()
  })
}

type OrgAction =
  | { action: 'join' | 'leave' | 'close'; orgId: string }
  | { action: 'invite'; orgId: string; handle: string }
  | { action: 'approve' | 'deny'; orgId: string; riderId: string }
  | { action: 'role'; orgId: string; riderId: string; role: 'owner' | 'admin' | 'member' }
  | { action: 'remove' | 'ban'; orgId: string; riderId: string }

/** Every membership action is a database function that checks who may do it. */
export function useOrgAction() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: OrgAction) => {
      switch (v.action) {
        case 'join':  return ok(await supabase.rpc('fn_join_org', { p_org: v.orgId }))
        case 'leave': return ok(await supabase.rpc('fn_leave_org', { p_org: v.orgId }))
        case 'close': return ok(await supabase.rpc('fn_close_org', { p_org: v.orgId }))
        case 'invite': {
          const h = v.handle.trim().replace(/^@/, '')
          const r = ok(await supabase.rpc('fn_find_rider', { p_handle: h }))[0]
          if (!r) throw new Error(`No rider called @${h}`)
          return ok(await supabase.rpc('fn_invite_to_org', { p_org: v.orgId, p_rider: r.rider_id }))
        }
        case 'approve':
        case 'deny': return ok(await supabase.rpc('fn_review_join_request', { p_org: v.orgId, p_rider: v.riderId, p_approve: v.action === 'approve' }))
        case 'role':  return ok(await supabase.rpc('fn_set_member_role', { p_org: v.orgId, p_rider: v.riderId, p_role: v.role }))
        case 'remove':
        case 'ban':   return ok(await supabase.rpc('fn_remove_member', { p_org: v.orgId, p_rider: v.riderId, p_ban: v.action === 'ban' }))
      }
    },
    onSuccess: () => qc.invalidateQueries()
  })
}

/** Find crews, clubs, shops, orgs, promoters (038). Nothing typed = the ones around your home area first. */
export type OrgResult = { org_id: string; name: string; slug: string; org_type: string; bio: string | null; home_area: string | null
  avatar_url: string | null; join_policy: 'open' | 'request' | 'invite_only'; member_count: number; friends_in: number; my_status: string | null }
export function useSearchOrgs(query: string, type: string | null) {
  const q = query.trim()
  return useQuery({
    queryKey: ['search-orgs', q.toLowerCase(), type],
    enabled: q.length === 0 || q.replace(/^@/, '').length >= 2,
    placeholderData: (previous) => previous,
    queryFn: async () => ok(await supabase.rpc('fn_search_orgs', { p_query: q, p_type: type ?? undefined })) as OrgResult[]
  })
}

// =============================================================================
// Saved spots + lot permission (022)
// =============================================================================
// A spot is managed by the rider who saved it, or (crew spots) by the crew's OWNER. Others can use
// it when the owner shares it with them, or a crew owner picks them to host at a crew spot.
// Everything is written through fn_* functions; nobody but the manager reads the permission records
// (they hold the owner's contact details). vw_my_spots carries the status and the record behind it.
export type MySpot = Views<'vw_my_spots'>
export type SpotPermission = Tables<'spot_permission'>
export type SpotAccess = Views<'vw_spot_access'>

export const useMySpots = () =>
  useQuery({ queryKey: ['spots'], queryFn: async () => ok(await supabase.from('vw_my_spots').select('*').order('name')) })

/** One spot: the spot, its records (managers only — RLS returns none to anyone else), and who it's shared with. */
export function useSpot(id: string) {
  return useQuery({
    queryKey: ['spots', id],
    queryFn: async () => {
      const spot = maybe(await supabase.from('vw_my_spots').select('*').eq('spot_id', id).maybeSingle())
      if (!spot) return null
      const records = ok(await supabase.from('spot_permission').select('*').eq('spot_id', id)
        .order('revoked_at', { ascending: true, nullsFirst: true }).order('granted_on', { ascending: false }))
      const access = ok(await supabase.from('vw_spot_access').select('*').eq('spot_id', id).order('created_at'))
      return { spot, records, access }
    }
  })
}

export type SpotInput = {
  spotId?: string; name: string; kind?: string; address?: string; lat?: number | null; lng?: number | null
  notes?: string; ownerOrgId?: string
}

/** Add a spot (no spotId) or edit one I manage. ownerOrgId = a crew spot (crew owner only). */
export function useSaveSpot() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: SpotInput) =>
      ok(await supabase.rpc('fn_save_spot', {
        p_name: v.name, p_spot_kind: v.kind || 'lot', p_address: v.address || undefined,
        p_latitude: v.lat ?? undefined, p_longitude: v.lng ?? undefined, p_notes: v.notes || undefined,
        p_spot: v.spotId, p_owner_org: v.ownerOrgId
      })),
    onSuccess: () => qc.invalidateQueries({ queryKey: ['spots'] })
  })
}

export type PermissionInput = {
  type: string; grantedOn?: string; expiresOn?: string | null
  grantedByName?: string; grantedByContact?: string; scopeNotes?: string; documentUrl?: string
}

type SpotAction =
  | { action: 'archive' | 'unarchive'; spotId: string }
  | { action: 'record'; spotId: string; p: PermissionInput }
  | { action: 'edit_record'; permissionId: string; changes: Record<string, unknown> }
  | { action: 'revoke'; permissionId: string; reason?: string }
  | { action: 'share_rider'; spotId: string; handle: string; note?: string }
  | { action: 'share_crew'; spotId: string; slug: string; note?: string }
  | { action: 'host'; spotId: string; riderId: string; allowed: boolean }
  | { action: 'remove_access'; accessId: string }

/** Every change to a spot or its permission is a database function that checks who may do it. */
export function useSpotAction() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: SpotAction) => {
      switch (v.action) {
        case 'archive':
        case 'unarchive':
          return ok(await supabase.rpc('fn_archive_spot', { p_spot: v.spotId, p_archived: v.action === 'archive' }))
        case 'record':
          return ok(await supabase.rpc('fn_record_spot_permission', {
            p_spot: v.spotId, p_permission_type: v.p.type, p_granted_on: v.p.grantedOn || undefined,
            p_expires_on: v.p.expiresOn || undefined, p_granted_by_name: v.p.grantedByName || undefined,
            p_granted_by_contact: v.p.grantedByContact || undefined, p_scope_notes: v.p.scopeNotes || undefined,
            p_document_url: v.p.documentUrl || undefined
          }))
        case 'edit_record':
          return ok(await supabase.rpc('fn_update_spot_permission', { p_permission: v.permissionId, p_changes: v.changes as Json }))
        case 'revoke':
          return ok(await supabase.rpc('fn_revoke_spot_permission', { p_permission: v.permissionId, p_reason: v.reason || undefined }))
        case 'share_rider': {
          const h = v.handle.trim().replace(/^@/, '')
          const r = ok(await supabase.rpc('fn_find_rider', { p_handle: h }))[0]
          if (!r) throw new Error(`No rider called @${h}`)
          return ok(await supabase.rpc('fn_share_spot', { p_spot: v.spotId, p_rider: r.rider_id, p_note: v.note || undefined }))
        }
        case 'share_crew': {
          const slug = v.slug.trim().replace(/^.*\/c\//, '').toLowerCase()
          const o = maybe(await supabase.from('vw_org_card').select('org_id').eq('slug', slug).maybeSingle())
          if (!o?.org_id) throw new Error(`No crew at /c/${slug}`)
          return ok(await supabase.rpc('fn_share_spot', { p_spot: v.spotId, p_org: o.org_id, p_note: v.note || undefined }))
        }
        case 'host':
          return ok(await supabase.rpc('fn_set_spot_host', { p_spot: v.spotId, p_rider: v.riderId, p_allowed: v.allowed }))
        case 'remove_access':
          return ok(await supabase.rpc('fn_remove_spot_access', { p_access: v.accessId }))
      }
    },
    onSuccess: () => qc.invalidateQueries({ queryKey: ['spots'] })
  })
}

// ---------- Notifications (spot shared with me, a permission running out, a report due) ----------
export type Notice = Tables<'notification'>
/** The alerts the Me page knows how to show (see NoticeRow in pages/Me.tsx). */
export const NOTICE_KINDS = ['spot_shared', 'spot_permission_expiring', 'event_report_due', 'event_role', 'feedback_update', 'moderator_note', 'privacy_update',
  'org_join_request', 'org_join_approved', 'org_invite',
  'pbs_witnessed', 'pbs_stamped', 'pbs_challenged', 'pbs_challenge_ruled', 'pbs_migration_requested', 'pbs_migration_completed', 'pbs_migration_rejected']
export const useNotifications = () =>
  useQuery({
    queryKey: ['notifications'],
    queryFn: async () => ok(await supabase.from('notification').select('*').is('read_at', null)
      .in('kind', NOTICE_KINDS).order('created_at', { ascending: false }).limit(20))
  })

export function useMarkNoticeRead() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (id: string) =>
      ok(await supabase.from('notification').update({ read_at: new Date().toISOString() }).eq('notification_id', id).select('notification_id')),
    onSuccess: () => qc.invalidateQueries({ queryKey: ['notifications'] })
  })
}

// ---------- Proper BoltStack link (019) ----------
export type PbsMe = {
  holder: { code: string; name: string; linked_at: string; link_method: string; status: string } | null
  counts: { proper: number; witnessed: number; logged: number }
  roles: string[]
  to_answer: { migration_id: string; method: string; requested_at: string; to_handle: string }[]
  my_request: { migration_id: string; holder_code: string; method: string; status: string; eligible_at: string | null; requested_at: string } | null
}
export const usePbsMe = () =>
  useQuery({ queryKey: ['pbs-me'], queryFn: async () => ok(await supabase.rpc('fn_pbs_me')) as unknown as PbsMe })

type PbsAction =
  | { action: 'start'; name: string }
  | { action: 'claim'; code: string; claimCode: string }
  | { action: 'move'; code: string; method: 'old_account_confirm' | 'admin_review'; witnessCode?: string; statement?: string }
  | { action: 'cancel_move'; migrationId: string }
  | { action: 'answer_move'; migrationId: string; confirm: boolean }
  | { action: 'rename'; name: string }
  | { action: 'staff_create'; name: string }

export function usePbsAction() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: PbsAction): Promise<unknown> => {
      switch (v.action) {
        case 'start':       return ok(await supabase.rpc('fn_pbs_create_my_holder', { p_display_name: v.name }))
        case 'claim':       return ok(await supabase.rpc('fn_pbs_claim_holder', { p_public_code: v.code, p_claim_code: v.claimCode }))
        case 'move':        return ok(await supabase.rpc('fn_pbs_request_migration', { p_holder_code: v.code, p_method: v.method, p_witness_code: v.witnessCode, p_witness_statement: v.statement }))
        case 'cancel_move': return ok(await supabase.rpc('fn_pbs_cancel_migration', { p_migration: v.migrationId }))
        case 'answer_move': return ok(await supabase.rpc('fn_pbs_answer_migration', { p_migration: v.migrationId, p_confirm: v.confirm }))
        case 'rename':      return ok(await supabase.rpc('fn_pbs_rename_my_holder', { p_display_name: v.name }))
        case 'staff_create': return ok(await supabase.rpc('fn_pbs_staff_create_holder', { p_display_name: v.name }))[0]
      }
    },
    onSuccess: () => qc.invalidateQueries()
  })
}

// ---------- Proper BoltStack: earning + staff screens (028) ----------
/** Refresh every Proper BoltStack read after a change (they all start with 'pbs'). */
const pbsKeys = { predicate: (q: { queryKey: readonly unknown[] }) => String(q.queryKey[0]).startsWith('pbs') }

/** The list, grouped by vibe — public (signed out too). */
export const usePbsCatalog = () =>
  useQuery({ queryKey: ['pbs-catalog'], staleTime: 10 * 60_000, queryFn: async () => ok(await supabase.rpc('fn_pbs_catalog')) })
export type CatalogItem = NonNullable<ReturnType<typeof usePbsCatalog>['data']>[number]

/** My accomplishments, every stage. Off when signed out. */
export const useMyAwardList = (enabled = true) =>
  useQuery({ queryKey: ['pbs-awards'], enabled, queryFn: async () => ok(await supabase.rpc('fn_pbs_my_awards')) })
export type MyAward = NonNullable<ReturnType<typeof useMyAwardList>['data']>[number]

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

/** One award by its share-link id: what it is, its stage, its witnesses, and whether I can vouch. */
export const useAward = (id: string) =>
  useQuery({
    queryKey: ['pbs-award', id],
    queryFn: async () => (UUID.test(id) ? ok(await supabase.rpc('fn_pbs_award', { p_award: id }))[0] ?? null : null)
  })
export type Award = NonNullable<NonNullable<ReturnType<typeof useAward>['data']>>
export type AwardWitness = { name: string; code: string; via: 'app' | 'staff_entry'; at: string; statement: string | null }

/** Log an accomplishment — mine, or a friend's by their PB- code (then I'm their first witness). Returns the award id. */
export function useLogAward() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { code: string; performedAt: string; evidenceKind: 'eyewitness' | 'video' | 'both'; evidenceUrl?: string
                            forHolder?: string; area?: string; note?: string; eventId?: string }) =>
      ok(await supabase.rpc('fn_pbs_log_award', {
        p_accomplishment_code: v.code, p_performed_at: v.performedAt, p_evidence_kind: v.evidenceKind,
        p_evidence_url: v.evidenceUrl || undefined, p_for_holder_code: v.forHolder || undefined,
        p_area: v.area || undefined, p_note: v.note || undefined, p_event_id: v.eventId || undefined
      })) as string,
    onSuccess: () => qc.invalidateQueries(pbsKeys)
  })
}

/** Fix a logged accomplishment — only the stack's owner, only before anyone has vouched (fn_pbs_edit_award, 032).
 *  The original stays in the record; the award reads as the latest edit. */
export function useEditAward() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { awardId: string; code: string; performedAt: string; evidenceKind: 'eyewitness' | 'video' | 'both'
                            evidenceUrl?: string; area?: string; note?: string }) =>
      ok(await supabase.rpc('fn_pbs_edit_award', {
        p_award: v.awardId, p_accomplishment_code: v.code, p_performed_at: v.performedAt, p_evidence_kind: v.evidenceKind,
        p_evidence_url: v.evidenceUrl || undefined, p_area: v.area || undefined, p_note: v.note || undefined
      })),
    onSuccess: () => qc.invalidateQueries(pbsKeys)
  })
}

type PbsEarn =
  | { action: 'witness'; awardId: string; statement?: string }
  | { action: 'staff_witness'; awardId: string; witnessCode: string; statement: string }
  | { action: 'stamp'; awardId: string; serial: string; material: 'steel' | 'printed' | 'other'; stampedOn: string; initials: string }
  | { action: 'challenge'; awardId: string; reason: string; evidenceUrl?: string }
  | { action: 'challenge_washer'; serial: string; reason: string; evidenceUrl?: string }
  | { action: 'rule'; challengeId: string; uphold: boolean; ruling: string }
  | { action: 'decide_move'; migrationId: string; approve: boolean; note: string }
  | { action: 'set_role'; handle: string; role: 'stamper' | 'pbs_admin'; grant: boolean }

/** Every Proper BoltStack change the earning and staff screens make. Each one is checked in the database. */
export function usePbsEarn() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: PbsEarn): Promise<unknown> => {
      switch (v.action) {
        case 'witness':       return ok(await supabase.rpc('fn_pbs_witness', { p_award: v.awardId, p_statement: v.statement || undefined }))
        case 'staff_witness': return ok(await supabase.rpc('fn_pbs_staff_record_witness', { p_award: v.awardId, p_witness_code: v.witnessCode, p_statement: v.statement }))
        case 'stamp':         return ok(await supabase.rpc('fn_pbs_stamp', { p_award: v.awardId, p_serial: v.serial, p_material: v.material, p_stamped_on: v.stampedOn, p_initials: v.initials }))
        case 'challenge':     return ok(await supabase.rpc('fn_pbs_challenge', { p_award: v.awardId, p_reason: v.reason, p_evidence_url: v.evidenceUrl || undefined }))
        case 'challenge_washer': return ok(await supabase.rpc('fn_pbs_challenge_washer', { p_serial: v.serial, p_reason: v.reason, p_evidence_url: v.evidenceUrl || undefined }))
        case 'rule':          return ok(await supabase.rpc('fn_pbs_rule_challenge', { p_challenge: v.challengeId, p_uphold: v.uphold, p_ruling: v.ruling }))
        case 'decide_move':   return ok(await supabase.rpc('fn_pbs_decide_migration', { p_migration: v.migrationId, p_approve: v.approve, p_note: v.note }))
        case 'set_role':      return ok(await supabase.rpc('fn_pbs_set_role', { p_handle: v.handle, p_role: v.role, p_grant: v.grant }))
      }
    },
    onSuccess: () => qc.invalidateQueries(pbsKeys)
  })
}

// Staff reads. Each function refuses anyone without the role, so these are only turned on for staff.
export const useStampQueue = (enabled: boolean) =>
  useQuery({ queryKey: ['pbs-queue'], enabled, queryFn: async () => ok(await supabase.rpc('fn_pbs_stamp_queue')) })
export const useStampDefaults = (enabled: boolean) =>
  useQuery({ queryKey: ['pbs-stamp-defaults'], enabled, queryFn: async () => ok(await supabase.rpc('fn_pbs_stamp_defaults'))[0] ?? null })
export const usePbsChallenges = (enabled: boolean, openOnly: boolean) =>
  useQuery({ queryKey: ['pbs-challenges', openOnly], enabled, queryFn: async () => ok(await supabase.rpc('fn_pbs_challenges', { p_open_only: openOnly })) })
export const useMovesToDecide = (enabled: boolean) =>
  useQuery({ queryKey: ['pbs-moves'], enabled, queryFn: async () => ok(await supabase.rpc('fn_pbs_moves_to_decide')) })
export const usePbsStaffList = (enabled: boolean) =>
  useQuery({ queryKey: ['pbs-staff'], enabled, queryFn: async () => ok(await supabase.rpc('fn_pbs_staff_list')) })

/** The hash-chained record: walk it and check every link (anyone can, signed out too). */
export const useLedgerCheck = () =>
  useQuery({
    queryKey: ['pbs-ledger'],
    staleTime: 5 * 60_000,
    queryFn: async () => {
      const [check, head] = await Promise.all([supabase.rpc('fn_pbs_verify_ledger'), supabase.rpc('fn_pbs_ledger_head')])
      return { check: ok(check)[0] ?? null, head: ok(head)[0] ?? null }
    }
  })

/** Public stack by holder code — works signed out too (anon may call fn_pbs_holder_stack). */
export const useHolderStack = (code: string) =>
  useQuery({ queryKey: ['pbs-stack', code], queryFn: async () => ok(await supabase.rpc('fn_pbs_holder_stack', { p_holder_code: code })) })
export type StackWasher = NonNullable<ReturnType<typeof useHolderStack>['data']>[number]

/** One washer by serial — valid or voided, signed out too (025). */
export const useWasher = (serial: string) =>
  useQuery({
    queryKey: ['pbs-washer', serial.toUpperCase()],
    queryFn: async () => ok(await supabase.rpc('fn_pbs_washer', { p_serial: serial }))[0] ?? null
  })

/** Washer photos live in Cloudflare R2 and are served by the LotDaze Worker at /washers/<path>
 *  (apps/web/worker/washers.ts). Paths look like <SERIAL>/<engraved|stamped>-<id>.<ext>. */
export const washerPhotoSrc = (path?: string | null) => (path ? `/washers/${path}` : null)

/** Which washer photos I may add or replace (none when signed out). */
export const useWasherPhotoRights = (serial: string) =>
  useQuery({
    queryKey: ['pbs-washer-rights', serial.toUpperCase()],
    queryFn: async () => {
      const { data } = await supabase.auth.getSession()
      if (!data.session) return null
      return ok(await supabase.rpc('fn_pbs_washer_photo_rights', { p_serial: serial }))[0] ?? null
    }
  })

/** Upload a washer photo: resized and stripped of location on the phone, then sent to the Worker,
 *  which checks with the database, stores it in R2 and records it. */
export function useUploadWasherPhoto() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { serial: string; kind: 'engraved' | 'stamped'; file: File }) => {
      const img = await prepareImage(v.file, 1600)
      const { data } = await supabase.auth.getSession()
      if (!data.session) throw new Error('Sign in first')
      const form = new FormData()
      form.append('serial', v.serial)
      form.append('kind', v.kind)
      form.append('file', new File([img.blob], `photo.${img.ext}`, { type: img.contentType }))
      const res = await fetch('/api/washer-photo', {
        method: 'POST', body: form,
        headers: { authorization: `Bearer ${data.session.access_token}`, apikey: supabaseAnonKey }
      })
      const body = (await res.json().catch(() => ({}))) as { path?: string; error?: string }
      if (!res.ok) throw new Error(body.error ?? 'Upload failed')
      return body.path!
    },
    onSuccess: () => { qc.invalidateQueries({ queryKey: ['pbs-washer'] }); qc.invalidateQueries({ queryKey: ['pbs-stack'] }) }
  })
}

/** Take a washer photo down (the file and its history stay on record). */
export function useRemoveWasherPhoto() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { serial: string; kind: 'engraved' | 'stamped' }) =>
      ok(await supabase.rpc('fn_pbs_set_washer_photo', { p_serial: v.serial, p_kind: v.kind })),
    onSuccess: () => { qc.invalidateQueries({ queryKey: ['pbs-washer'] }); qc.invalidateQueries({ queryKey: ['pbs-stack'] }) }
  })
}

// =============================================================================
// Garage + Proper BoltStack
// =============================================================================
export const useMyBikes = (riderId?: string) =>
  useQuery({
    queryKey: ['bikes', riderId],
    enabled: !!riderId,
    queryFn: async () => ok(await supabase.from('bike').select('*').eq('rider_id', riderId!).order('is_primary', { ascending: false }))
  })

export function useAddBike() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { riderId: string; make: string; model: string; year?: number; nickname?: string }) =>
      ok(await supabase.from('bike').insert({ rider_id: v.riderId, make: v.make, model: v.model, model_year: v.year, nickname: v.nickname })),
    onSuccess: () => qc.invalidateQueries({ queryKey: ['bikes'] })
  })
}

// ---------- Photos (Supabase Storage; migration 016) ----------
// rider.avatar_url / bike.photo_url hold a PATH inside a bucket, not a URL.
// avatars = public bucket (handle + picture are visible to everyone signed in anyway).
// garage  = private bucket; a photo opens only through a short-lived signed link, and only for
//           riders your profile circle allows (the storage policy checks that, not this code).

/** Public URL for a profile picture path (no network call). */
export const avatarSrc = (path?: string | null) =>
  path ? supabase.storage.from('avatars').getPublicUrl(path).data.publicUrl : null

async function uploadPhoto(bucket: 'avatars' | 'garage', file: File, maxSide: number, square: boolean) {
  const img = await prepareImage(file, maxSide, square)
  const path = `${await myId()}/${crypto.randomUUID()}.${img.ext}`
  ok(await supabase.storage.from(bucket).upload(path, img.blob, { contentType: img.contentType, upsert: false }))
  return path
}

export function useSetAvatar() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { file: File | null; oldPath?: string | null }) => {
      const path = v.file ? await uploadPhoto('avatars', v.file, 512, true) : null
      ok(await supabase.from('rider').update({ avatar_url: path }).eq('rider_id', await myId()))
      if (v.oldPath) await supabase.storage.from('avatars').remove([v.oldPath])     // best effort
    },
    onSuccess: () => qc.invalidateQueries()
  })
}

/** One photo per bike: a new one replaces the old. file = null removes it. */
export function useSetBikePhoto() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { bikeId: string; file: File | null; oldPath?: string | null }) => {
      const path = v.file ? await uploadPhoto('garage', v.file, 1600, false) : null
      ok(await supabase.from('bike').update({ photo_url: path }).eq('bike_id', v.bikeId))
      if (v.oldPath) await supabase.storage.from('garage').remove([v.oldPath])
    },
    onSuccess: () => qc.invalidateQueries({ queryKey: ['bikes'] })
  })
}

/** Signed links (1 hour) for garage photos the database lets me see. */
export function useGaragePhotos(paths: string[]) {
  const key = [...paths].sort()
  return useQuery({
    queryKey: ['garage-photos', key],
    enabled: key.length > 0,
    staleTime: 30 * 60_000,
    queryFn: async () => {
      const rows = ok(await supabase.storage.from('garage').createSignedUrls(key, 3600))
      return new Map(rows.filter((r) => r.signedUrl && r.path).map((r) => [r.path as string, r.signedUrl]))
    }
  })
}

// ---------- Routes (migration 016) ----------
export type RouteGeometry = { type: 'LineString'; coordinates: number[][] } | { type: 'MultiLineString'; coordinates: number[][][] }
export type EventRoute = Omit<Tables<'event_route'>, 'geometry'> & { geometry: RouteGeometry }

/** The route, if I'm allowed to see it — same rule as the spot. */
export function useEventRoute(eventId: string) {
  return useQuery({
    queryKey: ['route', eventId],
    queryFn: async () => maybe(await supabase.from('event_route').select('*').eq('event_id', eventId).maybeSingle()) as EventRoute | null
  })
}

export function useSetRoute() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { eventId: string; geometry: RouteGeometry | null; name?: string; source?: string }) => v.geometry
      ? ok(await supabase.rpc('fn_set_event_route', { p_event: v.eventId, p_geometry: v.geometry as unknown as Json, p_name: v.name, p_source: v.source }))
      : ok(await supabase.rpc('fn_remove_event_route', { p_event: v.eventId })),
    onSuccess: (_d, v) => { qc.invalidateQueries({ queryKey: ['route', v.eventId] }); qc.invalidateQueries({ queryKey: ['event-updates', v.eventId] }) }
  })
}

/** Same list as useMyAwardList (shared cache); kept for the Me page's counts. */
export const useMyAwards = () => useMyAwardList()

// =============================================================================
// Staff, reports, feedback (029)
// =============================================================================
/** Which staff roles I hold — decides which staff screens the app shows. The database checks again on every call. */
export const useMyStaff = () =>
  useQuery({
    queryKey: ['my-staff'],
    staleTime: 5 * 60_000,
    queryFn: async () => ok(await supabase.rpc('fn_my_staff')) as unknown as { platform: string[]; pbs: string[] }
  })

export const REPORT_REASONS = [
  { value: 'harassment', label: 'Harassment or threats' },
  { value: 'location_leak', label: 'Posting a private spot or someone’s location' },
  { value: 'unsafe_conduct', label: 'Unsafe riding or conduct' },
  { value: 'impersonation', label: 'Pretending to be someone' },
  { value: 'underage', label: 'Looks under 18' },
  { value: 'illegal_activity', label: 'Illegal activity (beyond the riding)' },
  { value: 'spam', label: 'Spam or scams' },
  { value: 'other', label: 'Something else' }
] as const
export type ReportReason = (typeof REPORT_REASONS)[number]['value']
export type ReportTarget = 'rider' | 'event' | 'org' | 'message' | 'conversation'

/** Report a rider, event, crew, message or chat to the moderators. Reporting the same thing twice returns the first report. */
export function useReport() {
  return useMutation({
    mutationFn: async (v: { kind: ReportTarget; id: string; reason: ReportReason; details?: string }) =>
      ok(await supabase.rpc('fn_report', { p_target_kind: v.kind, p_target_id: v.id, p_reason: v.reason, p_details: v.details || undefined }))
  })
}

export const useReports = (enabled: boolean, openOnly: boolean) =>
  useQuery({ queryKey: ['reports', openOnly], enabled, queryFn: async () => ok(await supabase.rpc('fn_reports', { p_open_only: openOnly })) })
export type ModReport = NonNullable<ReturnType<typeof useReports>['data']>[number]

export function useReviewReport() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { reportId: string; status: 'open' | 'actioned' | 'dismissed'; resolution: string }) =>
      ok(await supabase.rpc('fn_review_report', { p_report: v.reportId, p_status: v.status, p_resolution: v.resolution })),
    onSuccess: () => qc.invalidateQueries({ queryKey: ['reports'] })
  })
}

/** A moderator reads a reported chat. Every read is logged with the reason, so it's a button, never automatic. */
export function useModeratorReadChat() {
  return useMutation({
    mutationFn: async (v: { conversationId: string; reason: string }) =>
      ok(await supabase.rpc('fn_moderator_read_chat', { p_conv: v.conversationId, p_reason: v.reason }))
  })
}

export const FEEDBACK_KINDS = [
  { value: 'bug', label: 'Something broke' },
  { value: 'confusing', label: 'Confusing / felt off' },
  { value: 'idea', label: 'Idea' },
  { value: 'praise', label: 'This was good' },
  { value: 'other', label: 'Other' }
] as const
export type FeedbackKind = (typeof FEEDBACK_KINDS)[number]['value']
export const FEEDBACK_STATUS: Record<string, string> = { new: 'New', seen: 'Seen', planned: 'Planned', fixed: 'Fixed', wont_fix: 'Won’t fix' }

export function useSendFeedback() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { kind: FeedbackKind; body: string; page?: string }) =>
      ok(await supabase.rpc('fn_send_feedback', {
        p_kind: v.kind, p_body: v.body, p_page: v.page || undefined,
        p_device: navigator.userAgent.slice(0, 300), p_app_version: __APP_VERSION__
      })),
    onSuccess: () => qc.invalidateQueries({ queryKey: ['feedback'] })
  })
}

/** What I've sent, with its status and any reply. */
export const useMyFeedback = (riderId?: string) =>
  useQuery({
    queryKey: ['feedback', 'mine', riderId],
    enabled: !!riderId,
    queryFn: async () => ok(await supabase.from('feedback').select('*').eq('rider_id', riderId!).order('created_at', { ascending: false }).limit(50))
  })

export const useFeedbackList = (enabled: boolean, status: string | null) =>
  useQuery({ queryKey: ['feedback', 'all', status], enabled, queryFn: async () => ok(await supabase.rpc('fn_feedback_list', { p_status: status ?? undefined })) })

export function useReviewFeedback() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { id: string; status: string; note?: string }) =>
      ok(await supabase.rpc('fn_review_feedback', { p_feedback: v.id, p_status: v.status, p_note: v.note || undefined })),
    onSuccess: () => qc.invalidateQueries({ queryKey: ['feedback'] })
  })
}

// =============================================================================
// Notifications (036): settings and this rider's devices. Turning a device on/off is lib/push.ts.
// =============================================================================
export type NotificationSettings = { show_preview: boolean; dm: boolean; event_chat: boolean; crew_chat: boolean; push_ready: boolean }
export const useNotificationSettings = () =>
  useQuery({
    queryKey: ['notification-settings'],
    queryFn: async () => ok(await supabase.rpc('fn_notification_settings'))[0] as NotificationSettings
  })

export function useSetNotificationSettings() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: Partial<Pick<NotificationSettings, 'show_preview' | 'dm' | 'event_chat' | 'crew_chat'>>) =>
      ok(await supabase.rpc('fn_set_notification_settings', {
        p_show_preview: v.show_preview, p_dm: v.dm, p_event_chat: v.event_chat, p_crew_chat: v.crew_chat
      })),
    onSuccess: () => qc.invalidateQueries({ queryKey: ['notification-settings'] })
  })
}

export const usePushDevices = () =>
  useQuery({ queryKey: ['push-devices'], queryFn: async () => ok(await supabase.rpc('fn_push_devices')) })

export function useRemovePushDevice() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (id: string) => ok(await supabase.rpc('fn_push_remove_device', { p_device: id })),
    onSuccess: () => qc.invalidateQueries({ queryKey: ['push-devices'] })
  })
}

export const useSendTestPush = () =>
  useMutation({ mutationFn: async () => ok(await supabase.rpc('fn_push_test')) as number })

// =============================================================================
// Admin panel (034): acting on reports, riders, platform staff, the action log, the data editor
// =============================================================================
/** Why the app can't load my profile: 'suspended' (with the moderators' note) or 'deleted'. No row = no profile yet. */
export const useMyStatus = (enabled: boolean) =>
  useQuery({ queryKey: ['my-status'], enabled, queryFn: async () => ok(await supabase.rpc('fn_my_status'))[0] ?? null })

export type ModAction = 'warn' | 'suspend' | 'unsuspend' | 'remove_message' | 'take_down_event' | 'restore_event' | 'hide_crew' | 'restore_crew'
export type ModTarget = 'rider' | 'message' | 'event' | 'org'
/** What each action is called on screen, what it's done to, and what it does — the moderator reads this before acting. */
export const MOD_ACTIONS: Record<ModAction, { kind: ModTarget; label: string; does: string; danger?: boolean }> = {
  warn: { kind: 'rider', label: 'Warn', does: 'They get an alert with your note.' },
  suspend: { kind: 'rider', label: 'Suspend', does: 'They’re locked out of everything until it’s lifted. They see your note.', danger: true },
  unsuspend: { kind: 'rider', label: 'Lift suspension', does: 'They can use the app again.' },
  remove_message: { kind: 'message', label: 'Remove message', does: 'The message is gone for everyone in the chat.', danger: true },
  take_down_event: { kind: 'event', label: 'Take the event down', does: 'Canceled (guests are told) and hidden for everyone.', danger: true },
  restore_event: { kind: 'event', label: 'Restore event', does: 'Visible again, still canceled.' },
  hide_crew: { kind: 'org', label: 'Hide crew', does: 'The crew and its page are hidden from everyone.', danger: true },
  restore_crew: { kind: 'org', label: 'Restore crew', does: 'The crew is back.' }
}

/** Act on a rider, message, event or crew. Every action needs a reason; given a report, it closes that report too. */
export function useModerate() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { action: ModAction; kind: ModTarget; id: string; reason: string; reportId?: string }) =>
      ok(await supabase.rpc('fn_moderate', { p_action: v.action, p_target_kind: v.kind, p_target_id: v.id, p_reason: v.reason, p_report: v.reportId })),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ['reports'] })
      qc.invalidateQueries({ queryKey: ['staff-actions'] })
      qc.invalidateQueries({ queryKey: ['admin-rider'] })
      qc.invalidateQueries({ queryKey: ['admin-riders'] })
    }
  })
}

export const useRiderSearch = (q: string, enabled = true) =>
  useQuery({ queryKey: ['admin-riders', q], enabled, queryFn: async () => ok(await supabase.rpc('fn_admin_rider_search', { p_search: q })) })

export type AdminRider = {
  rider_id: string; handle: string; display_name: string | null; status: string; home_area: string | null; created_at: string
  staff: string[]; events_hosted: number; reports_filed: number
  reports_about: { report_id: string; target_kind: string; reason: string; details: string | null; status: string; resolution: string | null; created_at: string }[]
  actions: { action: string; reason: string | null; by: string | null; at: string }[]
}
export const useAdminRider = (riderId: string) =>
  useQuery({ queryKey: ['admin-rider', riderId], queryFn: async () => ok(await supabase.rpc('fn_admin_rider', { p_rider: riderId })) as unknown as AdminRider })

export const useStaffActions = (kind?: string, id?: string) =>
  useQuery({
    queryKey: ['staff-actions', kind ?? null, id ?? null],
    queryFn: async () => ok(await supabase.rpc('fn_staff_actions', { p_target_kind: kind, p_target_id: id }))
  })

export const usePlatformStaff = (enabled = true) =>
  useQuery({ queryKey: ['platform-staff'], enabled, queryFn: async () => ok(await supabase.rpc('fn_platform_staff_list')) })

export function useSetPlatformRole() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { handle: string; role: 'moderator' | 'app_admin'; grant: boolean }) =>
      ok(await supabase.rpc('fn_set_platform_role', { p_handle: v.handle, p_role: v.role, p_grant: v.grant })),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ['platform-staff'] })
      qc.invalidateQueries({ queryKey: ['staff-actions'] })
      qc.invalidateQueries({ queryKey: ['my-staff'] })
    }
  })
}

// ---------- Data editor (app admins): the database's spec says what can be edited ----------
export type AdminField = {
  name: string; label: string; type: 'text' | 'textarea' | 'number' | 'boolean' | 'json' | 'choice' | 'multi' | 'ref'
  max?: number; hint?: string; options?: [string, string][]; ref?: string; create_only?: boolean; required?: boolean
}
export type AdminEntity = {
  entity: string; group: string; singular: string; plural: string; pk: string[]; note?: string
  can_create: boolean; can_delete: boolean; fields: AdminField[]
}
/** A row's key: its key columns and values, e.g. { event_type_id: 3 }. */
export type AdminKey = Record<string, Json>
export type AdminRecord = {
  id: AdminKey; label: string; values: Record<string, Json>
  history: { action: string; by: string | null; at: string; reason: string | null; before: Record<string, Json> | null; after: Record<string, Json> | null }[]
}

export const useAdminSpec = () =>
  useQuery({ queryKey: ['admin-spec'], staleTime: Infinity, queryFn: async () => ok(await supabase.rpc('fn_admin_spec')) as unknown as AdminEntity[] })

export const useAdminList = (entity: string | undefined, search: string) =>
  useQuery({
    queryKey: ['admin-list', entity, search],
    enabled: !!entity,
    queryFn: async () => (ok(await supabase.rpc('fn_admin_list', { p_entity: entity!, p_search: search })) as { id: Json; label: string; sub: string }[])
      .map((r) => ({ ...r, id: r.id as AdminKey }))
  })

export const useAdminRecord = (entity: string | undefined, id: AdminKey | null) =>
  useQuery({
    queryKey: ['admin-record', entity, id],
    enabled: !!entity && !!id,
    queryFn: async () => ok(await supabase.rpc('fn_admin_record', { p_entity: entity!, p_id: id! })) as unknown as AdminRecord
  })

function useAdminInvalidate() {
  const qc = useQueryClient()
  return () => {
    qc.invalidateQueries({ queryKey: ['admin-list'] })
    qc.invalidateQueries({ queryKey: ['admin-record'] })
    qc.invalidateQueries({ queryKey: ['staff-actions'] })
  }
}
export function useAdminEdit() {
  const done = useAdminInvalidate()
  return useMutation({
    mutationFn: async (v: { entity: string; id: AdminKey; patch: Record<string, Json>; reason?: string }) =>
      ok(await supabase.rpc('fn_admin_edit', { p_entity: v.entity, p_id: v.id, p_patch: v.patch, p_reason: v.reason || undefined })),
    onSuccess: done
  })
}
export function useAdminCreate() {
  const done = useAdminInvalidate()
  return useMutation({
    mutationFn: async (v: { entity: string; values: Record<string, Json> }) =>
      ok(await supabase.rpc('fn_admin_create', { p_entity: v.entity, p_values: v.values })) as unknown as { id: AdminKey },
    onSuccess: done
  })
}
export function useAdminDelete() {
  const done = useAdminInvalidate()
  return useMutation({
    mutationFn: async (v: { entity: string; id: AdminKey; reason: string }) =>
      ok(await supabase.rpc('fn_admin_delete', { p_entity: v.entity, p_id: v.id, p_reason: v.reason })),
    onSuccess: done
  })
}

// =============================================================================
// At the event: check-in, turnout, officials coordination, jobs (006 + 030)
// =============================================================================
/** Have I checked in? (I can always read my own check-in.) */
export const useMyCheckIn = (eventId: string, riderId?: string) =>
  useQuery({
    queryKey: ['checkin', eventId, riderId],
    enabled: !!riderId,
    queryFn: async () => maybe(await supabase.from('event_checkin').select('checked_in_at').eq('event_id', eventId).eq('rider_id', riderId!).maybeSingle())
  })

/** "I'm here" — opens 2 hours before the start and closes 12 hours after the end (fn_check_in decides). */
export function useCheckIn() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (eventId: string) => ok(await supabase.rpc('fn_check_in', { p_event: eventId })),
    onSuccess: (_d, eventId) => { qc.invalidateQueries({ queryKey: ['checkin', eventId] }); qc.invalidateQueries({ queryKey: ['turnout', eventId] }) }
  })
}

/** Hosts only (the view shows nothing to anyone else): said going, checked in, walk-ins, no-shows. */
export const useTurnout = (eventId: string) =>
  useQuery({ queryKey: ['turnout', eventId], queryFn: async () => maybe(await supabase.from('vw_event_turnout').select('*').eq('event_id', eventId).maybeSingle()) })

/** Who the host talked to (police, parks, the city). Contact details stay with the hosts; riders see a badge. */
export const useCoordination = (eventId: string) =>
  useQuery({ queryKey: ['coordination', eventId], queryFn: async () => maybe(await supabase.from('event_coordination').select('*').eq('event_id', eventId).maybeSingle()) })
export type Coordination = Tables<'event_coordination'>

export function useSaveCoordination() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { eventId: string; remove?: boolean; row?: Omit<Coordination, 'event_id' | 'recorded_by' | 'created_at' | 'updated_at'> }) => {
      if (v.remove) { ok(await supabase.from('event_coordination').delete().eq('event_id', v.eventId).select('event_id')); return }
      ok(await supabase.from('event_coordination').upsert({ ...v.row!, event_id: v.eventId, recorded_by: await myId() }).select('event_id'))
    },
    onSuccess: (_d, v) => { qc.invalidateQueries({ queryKey: ['coordination', v.eventId] }); qc.invalidateQueries({ queryKey: ['event', v.eventId] }) }
  })
}

/** Every job there is. Which ones a host can hand out depends on the kind of event (event_type.jobs). */
export const EVENT_JOBS = [
  { value: 'road_captain', label: 'Road captain' }, { value: 'sweep', label: 'Sweep' }, { value: 'corker', label: 'Corker' },
  { value: 'marshal', label: 'Marshal' }, { value: 'lot_lead', label: 'Lot lead' }, { value: 'medic', label: 'Medic' },
  { value: 'photographer', label: 'Photographer' }
] as const
export const jobLabel = (v: string) => EVENT_JOBS.find((j) => j.value === v)?.label ?? v

/** Give a rider who's going a job at the event (or take it back). */
export function useSetEventRole() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { eventId: string; handle: string; role: string; assign: boolean }) =>
      ok(await supabase.rpc('fn_set_event_role', { p_event: v.eventId, p_handle: v.handle, p_role: v.role, p_assign: v.assign })),
    onSuccess: (_d, v) => qc.invalidateQueries({ queryKey: ['event', v.eventId] })
  })
}

// =============================================================================
// Proving ground: public totals, track records (009)
// =============================================================================
/** Public, signed out too. Months with too few events are left out so no single event can be picked out. */
export const usePublicStats = (area?: string) =>
  useQuery({ queryKey: ['public-stats', area ?? ''], queryFn: async () => ok(await supabase.rpc('fn_public_stats', { p_area: area || undefined })) })

export const useTrackRecord = (who: { riderId?: string; orgId?: string }) =>
  useQuery({
    queryKey: ['track-record', who.riderId ?? '', who.orgId ?? ''],
    enabled: !!(who.riderId || who.orgId),
    queryFn: async () => ok(await supabase.rpc('fn_track_record', { p_host_rider: who.riderId, p_host_org: who.orgId }))[0] ?? null
  })

export function useSetOrgStatsSharing() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { orgId: string; share: boolean }) => ok(await supabase.rpc('fn_set_org_stats_sharing', { p_org: v.orgId, p_share: v.share })),
    onSuccess: (_d, v) => qc.invalidateQueries({ queryKey: ['org-share', v.orgId] })
  })
}
export const useOrgStatsSharing = (orgId: string) =>
  useQuery({ queryKey: ['org-share', orgId], queryFn: async () => maybe(await supabase.from('org').select('share_stats').eq('org_id', orgId).maybeSingle())?.share_stats ?? true })

// =============================================================================
// Chat mute, riding styles, platform-admin removals
// =============================================================================
export function useSetMuted() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { conversationId: string; muted: boolean }) => ok(await supabase.rpc('fn_set_muted', { p_conv: v.conversationId, p_muted: v.muted })),
    onSuccess: () => qc.invalidateQueries({ queryKey: ['conversations'] })
  })
}

export const useRidingStyles = () =>
  useQuery({ queryKey: ['riding-styles'], staleTime: 60 * 60_000, queryFn: async () => ok(await supabase.from('riding_style').select('*').order('riding_style_id')) })
export const useMyRidingStyles = (riderId?: string) =>
  useQuery({
    queryKey: ['my-riding-styles', riderId],
    enabled: !!riderId,
    queryFn: async () => ok(await supabase.from('rider_riding_style').select('riding_style_id').eq('rider_id', riderId!)).map((r) => r.riding_style_id)
  })
export function useToggleRidingStyle() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { riderId: string; styleId: number; on: boolean }) => {
      if (v.on) ok(await supabase.from('rider_riding_style').insert({ rider_id: v.riderId, riding_style_id: v.styleId }).select('rider_id'))
      else ok(await supabase.from('rider_riding_style').delete().eq('rider_id', v.riderId).eq('riding_style_id', v.styleId).select('rider_id'))
    },
    onSuccess: () => { qc.invalidateQueries({ queryKey: ['my-riding-styles'] }); qc.invalidateQueries({ queryKey: ['profile'] }) }
  })
}

/** Platform admins: take down a spot or a permission record (logged with the reason). */
export function useAdminDeleteSpot() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { spotId?: string; permissionId?: string; reason: string }) => v.permissionId
      ? ok(await supabase.rpc('fn_delete_spot_permission', { p_permission: v.permissionId, p_reason: v.reason }))
      : ok(await supabase.rpc('fn_delete_spot', { p_spot: v.spotId!, p_reason: v.reason })),
    onSuccess: () => { qc.invalidateQueries({ queryKey: ['spot'] }); qc.invalidateQueries({ queryKey: ['my-spots'] }) }
  })
}

// =============================================================================
// Address search as you type (worker/places.ts → Geoapify, Photon as backup; docs/address-search.md)
// =============================================================================
export type AddressSuggestion = { label: string; address: string; lat: number; lng: number }
export type AddressAnswer = { results: AddressSuggestion[]; provider: 'geoapify' | 'photon' | 'none'; attribution: string }

/** The center of a town from the places list — where address search looks first. */
export const usePlacePoint = (placeId?: number | null) =>
  useQuery({
    queryKey: ['place-point', placeId],
    enabled: !!placeId,
    staleTime: Infinity,
    queryFn: async () => maybe(await supabase.from('place').select('latitude, longitude').eq('place_id', placeId!).maybeSingle())
  })

/** Suggestions for what's typed so far. Waits for 3 characters; the box waits for a pause in typing. */
export const useAddressSearch = (q: string, near?: { lat: number; lng: number } | null) =>
  useQuery({
    queryKey: ['address-search', q.trim().toLowerCase(), near?.lat, near?.lng],
    enabled: q.trim().length >= 3,
    staleTime: 5 * 60_000,
    retry: false,
    queryFn: async ({ signal }): Promise<AddressAnswer> => {
      const { data } = await supabase.auth.getSession()
      if (!data.session) throw new Error('Sign in first')
      const u = new URLSearchParams({ q: q.trim() })
      if (near) { u.set('lat', String(near.lat)); u.set('lng', String(near.lng)) }
      const res = await fetch(`/api/places?${u}`, { signal, headers: { authorization: `Bearer ${data.session.access_token}`, apikey: supabaseAnonKey } })
      const body = (await res.json().catch(() => ({}))) as AddressAnswer & { error?: string }
      if (!res.ok) throw new Error(body.error ?? 'Address search isn’t answering right now — type it in.')
      return body
    }
  })

/** Delete a canceled event: hosts, or an app admin (with a reason). It disappears for everyone, hosts too;
 *  its chat closes. Kept in the database for the record (fn_delete_event, 033). */
export function useDeleteEvent() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (v: { eventId: string; reason?: string }) =>
      ok(await supabase.rpc('fn_delete_event', { p_event: v.eventId, p_reason: v.reason || undefined })),
    onSuccess: () => { qc.invalidateQueries({ queryKey: ['hosted'] }); qc.invalidateQueries({ queryKey: ['near'] }); qc.invalidateQueries({ queryKey: ['conversations'] }) }
  })
}
