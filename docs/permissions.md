# Lot permission — how it works today, and the build-out plan

**Status:** plan, waiting on Lucas's answers (questions at the bottom). Written 2026-11-29.

The idea (docs/concept.md, decorum): hosts get the property owner's OK for a lot and record it. Attendees
see only a badge ("Lot permission on file"), never the owner's name or number. The permission rate also
feeds the proving-ground stats we can show a city or police department.

## What exists (migration 006, database only)

**Saved spots — `public.spot`.** A place a rider or a crew reuses ("the usual lot"): name, kind (lot,
shop, track, venue, meet point, other), address, map pin, notes. Owned by one rider *or* one crew.
Private: only the owner (or the crew's admins) can read or change it (policy `p_spot_owner`).

**Permission records — `public.spot_permission`.** Any number per spot:

| Column | Meaning |
|---|---|
| `permission_type` | owner_written, owner_verbal, manager_written, manager_verbal, public_venue, permit, rented |
| `granted_by_name`, `granted_by_contact` | who said yes, and how to reach them. **Private to the spot's owner** |
| `granted_on`, `expires_on` | the date range it covers (`expires_on` empty = open-ended) |
| `scope_notes` | free text: "Sundays 10–4, stay off the grass" |
| `document_url` | meant for a photo/scan of written permission; there's no storage for it yet |
| `revoked_at`, `revoked_reason` | the owner pulled it |
| `recorded_by` | who entered it |

Every change goes to `audit_log`. Moderators can read records (for reports); nobody else can.

**Event status — `private.fn_event_permission_status(event)`.** Derived, never stored:

| Status | When |
|---|---|
| `not_applicable` | moving event (ride out, charity ride) |
| `confirmed` | the event's saved spot has a live record covering the event's date |
| `expired` | records exist, but none cover the date (lapsed or revoked) |
| `unconfirmed` | no saved spot on the event, or nothing on file |

Attendees see it through `vw_event_decorum.permission_status`. The public stats count the confirmed rate
for fixed-spot events (`fn_public_stats`).

**How it's managed today:** direct table writes. Spot owners can INSERT/UPDATE/DELETE their spots and
records (grants in 012, ownership enforced by RLS). There are no workflow functions for it.

## What's wrong or missing

1. **No screens at all.** You can't save a spot or record permission in the app.
2. **Events never link to a spot.** Host/Edit send a place name and address; `spot_id` is never set.
   So **every lot event shows "No lot permission on file"** to attendees, and the Manage checklist item
   "Lot permission on file" can never be ticked. Today the badge is misleading.
3. **Bug:** `fn_update_event` changes the spot's address/pin but keeps the old `spot_id`, so after an edit
   the status can come from a spot the event no longer uses.
4. **History can be rewritten.** Records are freely editable and deletable (only the audit log remembers).
   A permission is a fact about a date; changes should be a new record or a revoke.
5. **Dates only.** "Sundays 10–4" is free text, so an event at 9 pm on a Tuesday still shows confirmed.
6. **Time zone is hard-coded** to America/Detroit when working out the event's date. Wrong for a late
   event on the West Coast.
7. **No proof storage** (`document_url` has nowhere to point).
8. **No reminders** before a permission expires, or when an upcoming event's spot has nothing on file.
9. **Self-attested only.** Fine for now; no way for staff to mark one verified.

## Proposed build-out

**A. Spots screen** (Me → My spots; crew admins also get the crew's spots on the crew page).
List with each spot's current status ("Permission through Mar 1", "Expires in 9 days", "Nothing on
file"). Add/edit a spot: name, kind, address, pin on the map, notes.

**B. Permission records through functions** (not raw table writes):
- `fn_record_spot_permission(...)` adds a record. To renew, add a new one; history stays.
- `fn_revoke_spot_permission(record, reason)` revokes one.
- Records become append-only: no edits or deletes (revoke instead), like Proper BoltStack. A typo
  is fixed by revoking it with the reason "entered wrong" and adding a corrected record.
- `vw_my_spots` / `vw_spot_permissions` for the screens. Contact details are only ever shown to the owner.

**C. Optional structured window** (see question 3): allowed weekdays + start/end time, in the spot's
local time. The status gains `outside_window` ("permission on file, but not for this day/time").

**D. Events use saved spots.** Host/Edit get "Pick a saved spot" (or "Save this spot" when typing a new
one). `fn_update_event` learns `spot_id`; typing a new address detaches the old spot (fixes the bug).

**E. Badge that tells the truth.** Show the badge only when it means something (question 5).

**F. Proof photos** (optional, question 6): private Storage bucket `permission_docs`, readable by the
spot's owner and moderators only. Same handling as garage photos: resized on the phone, location data
stripped.

**G. Reminders** (in-app notifications): N days before a permission expires; when an upcoming event's
spot has nothing live on file (the Manage checklist already has the slot).

**H. Time zone:** add `time_zone` to `place` (the GeoNames data includes it) and work out the event's
date in the event area's zone.

Each piece gets scenario-test assertions; contact details stay invisible to everyone but the owner.

## Questions for Lucas

Answer inline (after each `>`), then I'll build.

1. **Append-only records?** No edits/deletes; fix by revoke + new record (B). Yes / no?
   >
2. **Who manages a crew's spots?** Today: crew owners/admins. Should any crew member be able to *use* a
   crew spot for an event they host, or only admins (who host as the crew)?
   >
3. **Structured window (C)?** Add weekdays + hours so "Sundays 10–4" is checked against the event time?
   Or keep dates + free-text notes for now?
   >
4. **Verbal permission:** count `owner_verbal` / `manager_verbal` as "confirmed", or show them as a
   weaker "verbal OK" badge?
   >
5. **Badge when there's no permission:** today attendees see "No lot permission on file" (warning). Keep
   that nudge, show nothing unless it's confirmed, or show it to the host only?
   >
6. **Proof photos (F):** build the private bucket now, or later with the rest of media?
   >
7. **Staff verification:** want a "verified" flag a moderator can set after seeing the proof? (later is
   fine)
   >
8. **Reminders (G):** how many days before expiry? (suggest 14 and 3)
   >
9. **Sharing a spot:** a shop owner might let several crews use their lot. Support sharing a spot (and
   its permission) with another rider/crew now, or later?
   >
10. **Time zone fix (H):** do it with this work? (small, and it affects the status for events outside
    Eastern time)
    >
