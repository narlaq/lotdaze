# Lot permission — how it works

**Status:** built in migration 022 (2026-11-29), from the plan and Lucas's answers below.
Proof photos and a staff "verified" flag come later.

The idea (docs/concept.md, decorum): hosts get the property owner's OK for a lot and record it. Attendees
see only a badge, never the owner's name or number. The permission rate also feeds the proving-ground
stats we can show a city or police department.

## The pieces

**Saved spots — `public.spot`.** A place a rider or a crew reuses ("the usual lot"): name, kind (lot,
shop, track, venue, meet point, other), address, map pin, private notes (gate code, where to park).
Owned by one rider *or* one crew. `archived_at` hides it from pickers without losing its history.

**Who manages a spot** (`private.fn_can_manage_spot`): the rider who owns it, or the **owner** of the
crew that owns it. Managing = edit it, keep its permission records, share it, pick crew hosts, archive.

**Who can use a spot for an event** (`private.fn_can_use_spot`):
- its manager;
- for a crew spot, a member the crew owner picked to host there (`spot_access.access_kind = 'crew_host'`),
  while they're still an active member;
- a rider it's shared with (`access_kind = 'shared'`, `rider_id`);
- an admin of a crew it's shared with, for that crew's events (`access_kind = 'shared'`, `org_id`).

Archived spots can't be picked. The same rule guards `event_location.spot_id` with a trigger, so
writing the row directly can't link someone else's spot either.

**Who can see a spot** (`private.fn_can_see_spot`): its manager and everyone it was given to.
Sharing opens the sharer's handle to the person they shared with (so they know whose lot it is), not
the other way round.

**Permission records — `public.spot_permission`.** Any number per spot:

| Column | Meaning |
|---|---|
| `permission_type` | owner_written, manager_written, owner_verbal, manager_verbal, permit, rented, public_venue |
| `granted_by_name`, `granted_by_contact` | who said yes and how to reach them. **Only the spot's manager (and moderators) can read these** |
| `granted_on`, `expires_on` | the dates it covers (`expires_on` empty = open-ended) |
| `scope_notes` | free text: "Sundays 10–4, stay off the grass" |
| `document_url` | a link to proof for now; photo storage comes later |
| `revoked_at`, `revoked_reason` | the owner took it back |
| `recorded_by`, `updated_by`, `updated_at` | who entered it, who last edited it |

**Status** (derived, never stored) — `private.fn_spot_permission_status(spot, day)`, and for an event
`private.fn_event_permission_status(event)`:

| Status | When | Badge |
|---|---|---|
| `not_applicable` | moving event (ride out, charity ride) | none |
| `confirmed` | a live written record, permit, rental or public venue covers the day | ✓ Lot permission on file |
| `confirmed_verbal` | only a verbal OK covers the day | ✓ Verbal OK on file (weaker, amber) |
| `expired` | records exist but none covers the day (lapsed or revoked) | ! Lot permission has expired |
| `unconfirmed` | no saved spot on the event, or nothing on file | ! No lot permission on file |

"The day" is the event's local date in its area's time zone (`place.time_zone`, see below).
Attendees see the status through `vw_event_decorum.permission_status`. **Stats:** the public confirmed
rate (`fn_public_stats` via `fn_permission_status_internal`) counts `confirmed_verbal` as confirmed —
the event did have the owner's OK.

## Functions (the only way to write)

Direct INSERT/UPDATE/DELETE on `spot` and `spot_permission` is revoked from the app.

| Function | Who | What |
|---|---|---|
| `fn_save_spot(name, kind, address, lat, lng, notes, p_spot, p_owner_org)` | anyone / manager / crew owner | add a spot (`p_spot` null), edit one, or add a crew spot |
| `fn_archive_spot(spot, archived)` | manager | hide from pickers / bring back |
| `fn_record_spot_permission(spot, type, granted_on, expires_on, name, contact, scope, document_url)` | manager | add a record |
| `fn_update_spot_permission(record, changes jsonb)` | manager | edit a live record (renew, fix a typo, add proof). Revoked records are final |
| `fn_revoke_spot_permission(record, reason)` | manager | the owner took it back; stays on file |
| `fn_delete_spot_permission(record, reason)` | platform admin | delete outright (mistakes, abuse) |
| `fn_delete_spot(spot, reason)` | platform admin | delete a spot and its records; events keep their place, lose the link |
| `fn_share_spot(spot, p_rider \| p_org, note)` | manager | share with one rider or one crew; they get a notification |
| `fn_set_spot_host(spot, rider, allowed)` | crew owner | let a crew member host at a crew spot (or stop) |
| `fn_remove_spot_access(access)` | manager, or the grantee | unshare / give it back |

Every change lands in `audit_log`; the admin deletes add a row with who and why.

Reads for the screens: `vw_my_spots` (every spot I can see, with `i_manage`, `i_can_host`,
`shared_with_my_crews` and today's status + the record behind it — no contact details) and
`vw_spot_access` (who a spot is shared with / who may host). Managers read `spot_permission` directly.

**Events.** `fn_create_event(p_spot_id => …)` and `fn_update_event({"spot_id": …})` take a saved spot;
its place, address and pin come with it. Typing a different place, address or pin (or `"spot_id": null`)
unlinks the spot, so its permission no longer shows (this was a bug: the old `spot_id` used to stay).
The spot's private notes are no longer copied into the event's meet notes.

**Reminders.** `private.fn_run_permission_reminders()` runs daily through pg_cron
(`lotdaze-permission-reminders`, 13:23 UTC). It sends the spot's manager an in-app notification
(`kind = 'spot_permission_expiring'`) when a live record ends in 14 or 3 days
(`app_setting.permission_reminder_days`), once per record per step.

**Time zones.** `place.time_zone` holds the IANA zone of every town (worked out from its coordinates;
states that span two zones have per-town exceptions, e.g. Michigan's Upper Peninsula border towns are
Central). An event's date comes from its area's zone (`private.fn_event_local_date`), not Detroit's.

## In the app

- **Me → My spots** (`/me/spots`): yours, your crews' (as crew owner), and ones you can host at, each
  with its badge and "ends in N days". Add a spot.
- **A spot** (`/spots/:id`): today's status; for the manager, the records (add, edit/renew, revoke),
  sharing by `@handle` or crew link, crew hosts (tick members), edit, archive. Others can give it back.
- **Crew page**: the owner sees the crew's spots and "+ Add".
- **Host / Edit**: pick a saved spot (shows its status), or tick "Save this spot" for a typed one.
- **Badges** on the event page, home feed and the Manage checklist, including the weaker Verbal OK.
- **Alerts** on Me: spot shared with you, permission ending soon.

## Decisions (Lucas, 2026-11-29)

1. **Records:** not append-only. The manager can edit (new dates, updated proof) and revoke; only a
   platform admin (`app_admin`) deletes. Edits go through functions and stay in the audit log.
2. **Crew spots:** the crew **owner** manages them and picks which members may host there.
   (Before 022, crew admins could also use crew spots; now an admin needs to be picked like anyone else.)
3. **Structured window (weekdays/hours):** no — dates plus free-text notes.
4. **Verbal permission:** shown as the weaker "Verbal OK" badge (`confirmed_verbal`).
5. **No permission:** keep the "No lot permission on file" warning.
6. **Proof photos:** later. `document_url` takes a link meanwhile.
7. **Staff "verified" flag:** later. It would be a nullable `verified_at` / `verified_by` on
   `spot_permission`, set by a moderator function, plus a badge variant.
8. **Reminders:** 14 and 3 days before expiry.
9. **Sharing:** built (rider or crew; contact details stay private).
10. **Time zone fix:** not answered; built anyway because the status was wrong outside Eastern time.

## Later

- Proof photos: private Storage bucket `permission_docs`, readable by the spot's manager and moderators,
  resized and location-stripped on the phone like garage photos.
- Staff verification (above).
- Reminder when an upcoming event's spot has nothing live on file.
- Push notifications (today alerts show in the app only).
