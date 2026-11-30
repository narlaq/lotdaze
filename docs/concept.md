# LotDaze — Concept

*Partnered with **Proper BoltStack** (PBS).*

## Why this exists

Stunt riding is where skateboarding was: popular, not mainstream, and judged by its worst
moments. LotDaze is a **digital proving ground** for the idea that when good examples become the
norm — permission for lots, coordination for ride outs, clean exits, no incidents — authorities
come around. The app makes doing it right the easy path, and turns that conduct into numbers a
city council or police department can look at.

## Four pillars

### 1. Offline is the goal
Success = events that happened, people who showed up, repeat attendance. Not time in app.
No infinite feed: home is *what's coming up and who's going*.

### 2. Decorum is built into the workflow (encourage, never force)
| Practice | How the app nudges it |
|---|---|
| Hide the spot until it's time | `event_location` reveal time + optional "RSVP to see it" (built in 003/004) |
| Permission for private lots | A saved spot can carry a **permission record** (who, written/verbal, granted/expires). Events at that spot show **Permission confirmed / expired / unconfirmed**. Never required to publish. |
| Coordinate ride outs with local officials | Optional **coordination record** (agency, who was contacted, permit #, escort) + roles: road captain, sweep, marshal |
| House rules | RSVP'ing *going/maybe* to an event with house rules = acknowledging them (timestamped) |
| Leave it better | Host files a short **after-event report** (Manage page, once the event starts; a nudge 3 hours after it ends): attendance, lot left clean, incidents, police contact. Only hosts and moderators read it; public stats use totals only |
| Grown adults only | 18+ self-attestation + terms acceptance at sign-up. Use at your own risk. |

### 3. Messaging serves the meetup
| Kind | Who's in it | Lifecycle |
|---|---|---|
| **Event chat** | Auto-created per event; RSVP going/maybe = member; hosts are admins | Read-only once the event ends → **hidden** from members after the host's choice of 1–7 days (default 1) → **purged at 30 days** after the event. The gap is the admin review window. |
| **Crew chat** | Auto-created per org; synced to active membership | Kept |
| **DM** | Friends: open. Non-friends: **message request** (one message, then they accept or decline) | Kept |
| Host updates | `event_update` (built in 003) | Kept with the event |

Spot details posted in an event chat follow the same reveal rule as the event's location.
Blocks apply everywhere. Anything can be reported; reports go to app moderators.

### 4. The proving ground
Aggregate-only stats by area and month: events held, headcount, % with confirmed lot permission,
% of lots left clean, incidents, police contacts and how they went. **On by default; any org or
rider-host can opt out in one toggle.** Small cells (fewer than 3 events) are suppressed so no single
event can be picked out. Intended use: justifying future events with the right people —
municipalities and police.

## Near me (without giving the spot away)
- Every event has an **area point** = the center of its town (`event.area_place_id`), never the lot.
  Search distances are measured to that point and returned in whole miles.
- Search from: **home city** (saved), **any city** (way-out-of-town rides), or **device location**
  (asked only on tap, rounded to ~1 km on the phone *and* again in the database, used for that one
  search, never stored). Range: 10 / 25 / 50 / 100 / 250 mi (server caps at 500).
- Access rules still apply to results: friends-only, crew-only, blocks and hidden spots all hold.
- Once a spot is revealed, **Navigate** opens the rider's own maps app (Apple Maps / default Android
  navigation app / Waze). Nothing opens before the reveal, because there's nothing to open.
- City list: GeoNames via the `cities.json` package, **CC BY 4.0 — the app must show
  "Place data © GeoNames (geonames.org), CC BY 4.0"** (About screen is enough).

## Proper BoltStack integration

**Separate but integrated.** A PBS *holder* (accomplishment profile) and a LotDaze *rider* each
exist on their own; they can be linked, and either can exist without the other.

- **Lifecycle of an accomplishment** — data for every stage is kept:
  1. **Logged** — someone recorded that it happened (partial)
  2. **Witnessed** — enough witnesses attested (partial — "witnessed, proper pending")
  3. **Proper** — an authorized **stamper** issued the stamped washer → *fully valid*
  4. *Voided* — only via an upheld challenge
- **Witness ≠ stamper.** Different people, different functions. Witnesses are the friends who saw
  it (eye witness or video). Stampers are people Lucas authorizes to issue propers.
- **Not gatekeeping.** Default is 1 witness; any accomplishment can require more.
- **Source of truth.** The catalog (vibes, 100 core accomplishments, season drops, limited
  editions) lives in the database. Every award, witness, stamp, link, migration and ruling is
  written to an **append-only ledger** where each entry carries a fingerprint (SHA-256) of the one
  before it — edits after the fact are detectable by `fn_pbs_verify_ledger()`.
- **Public verification.** Anyone can look up a washer serial or holder code and see what it was
  earned for, when, how many witnessed it, and when it was stamped (not by whom — that would reveal
  who is staff). Page plan: docs/boltstack-public.md.
- **One account per profile.** One active link per holder and per rider, enforced by the database.
- **Migration** (new account edge cases): confirmed by the old account, *or* approved by a PBS admin
  after a waiting period with a witness statement. Both sides notified; old link archived.
- **Holders without an account** are created on the spot at lot days by staff and get a claim code
  to link later.
- **There is no separate PBS login.** A holder is a profile; the LotDaze account linked to it is
  the key. In the app (Me → Proper BoltStack): *Start my stack*, *I got a card at a lot day*
  (holder code + one-time claim code), or *My stack is on another account* (old account confirms,
  or admin review with a vouching holder after the waiting period). Anyone, signed in or not, can
  view a holder's stamped propers at `/pbs/<code>`. If the Proper BoltStack website ever needs its
  own sign-in, it can use the same Supabase login (email code) rather than a second account system.

## Tunable rules — where they live

So they can be changed later without hunting through code:

| Rule | Current value | Where |
|---|---|---|
| Who approves a PBS migration when the old account is unreachable | `pbs_admin` only | `pbs.setting` key `migration_admin_role` |
| Waiting period for admin-approved migration | 7 days | `pbs.setting` key `migration_admin_wait_days` |
| Default witnesses per accomplishment | 1 | `pbs.setting` key `default_min_witnesses`; per item: `pbs.accomplishment.min_witnesses` |
| Event chat hidden after event | 1 day (host may pick 1–7) | `app_setting` key `event_chat_hide_days_default`; per event: `event.chat_hide_after_days` |
| Event chat purged after event | 30 days | `app_setting` key `event_chat_purge_days` |
| Stats small-cell suppression | 3 events | `app_setting` key `stats_min_events_per_cell` |
| Minimum age | 18 (self-attested) | `fn_create_profile` (`p_attest_18`) + `app_setting` key `terms_version` |

Change a value with an `UPDATE` in a new migration, so the change is tracked in git like
everything else.

## Open questions (later)
- What PBS partial states (logged / witnessed) are shown publicly vs. only to the holder.
- Selling washers (payments) — out of scope for the database for now.
- Which numbers police vs. municipality actually care about beyond headcount and incidents
  (start with what's collected; refine after first conversations).
