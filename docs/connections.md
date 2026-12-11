# Connections — how riders link up, and who sees what

Status: **built** (migration 015 + People tab, 2026-11-29). Lucas answered Part 3: all six as
recommended ("rode with" kept as the default circle for now — may pull it back later). Part 1 describes
the state *before* 015. Rider profile page built in 017 (deliberately small: handle, garage, opted-in crews).
Not built yet from Part 2: crew pages/join flow,
"report a rider" in the app (the database `report` table already accepts rider targets),
and "view my profile as…".

---

## Part 1 — How it works today

### The pieces

| Thing | Table(s) | How it's made | Notes |
|---|---|---|---|
| **Rider** (account) | `rider` | `fn_create_profile` after email sign-in | One login = one rider. Handle, optional display name, bio, home city, Instagram. 18+ attested. |
| **Friends** | `connection` | `fn_request_connection` → `fn_respond_connection` | Mutual. One row per pair (low id / high id). States: pending, accepted, declined, blocked. |
| **Block** | `connection` (status `blocked`) | `fn_block_rider` / `fn_unblock_rider` | Hides profiles, events, DMs **both ways**. Beats everything except hosting. |
| **Crew / club / org** | `org`, `org_member` | `fn_create_org`, `fn_join_org`, `fn_invite_to_org`, `fn_review_join_request` | Roles owner/admin/member. Join policy open / request / invite-only. Listed or unlisted. Can nest (crew under a bigger org). |
| **DMs** | `conversation` (kind `dm`) | `fn_start_dm` | Friends → straight to chat. Anyone else → a *message request* the other rider accepts or declines. |
| **Event guests** | `event_invite`, `event_rsvp` | invites + RSVP | Who's going is visible to everyone who can see the event. |
| **Proper BoltStack holder** | `pbs.holder`, `pbs.holder_link` | self-create, or claim with a code | Separate identity that *links* to one rider at a time; can migrate to a new account. |

### What the app shows today
- Crews tab: list my crews, create one. No crew page, no join flow, no roster.
- Me: my handle, home city, garage, PBS count, settings.
- **No way in the app to find a rider, send a friend request, see your friends, or manage blocks.**
  The database functions exist; the screens don't.

### Gaps and problems found while reviewing

1. **The whole rider list can be downloaded.** The `rider` read policy lets any signed-in rider
   read every active rider (handle, home city, Instagram, bio). So could anyone with an account,
   including someone mapping the scene. Same for `bike` (the garage). **This should be fixed
   before there's a "find riders" screen**, because a search box makes it easy to do.
2. `is_discoverable` exists on `rider` but nothing uses it.
3. **Listed crew = public roster.** If a crew is listed, every signed-in rider can read its active
   member list. A crew may want to be findable without showing who's in it.
4. **Who's going is all-or-nothing.** On a public event, anyone sees every attendee's handle and
   bike. Some riders will want to go without being on a public list.
5. No "report a rider" (reports exist for messages and events only).
6. No in-person way to link up, even though in-person meetups are the point.

---

## Part 2 — Recommended design

### Principle: three circles, and the graph stays private
Riders already think in circles. Use them everywhere — profile details, DMs, guest lists — so
there is one mental model instead of a dozen toggles:

| Circle | Who | How you get in |
|---|---|---|
| **Friends** | People you both said yes to | Friend request, or scanning each other's QR in person |
| **Rode with** | Riders who checked in to the same event as you (last 12 months), plus your crews | Automatic — derived from check-ins and crew membership, nothing to manage |
| **Everyone** | Any signed-in rider | — |

**Friend lists are never shown to anyone else** — not even a count. For this scene a social graph
is a map of who rides with whom; it doesn't need to exist publicly. (Mutual friends could be shown
later, only between friends-of-friends, if it proves useful.)

### Linking up (the "easy" part)
1. **QR at the lot (the main way).** Me → "My rider code" shows a QR that changes every couple of
   minutes. The other rider scans it with their phone camera (it's a link to the app) and taps
   **Add**. Because you chose to show your code, that's an instant friendship — no pending request.
   Screenshots stop working after a few minutes, so a code can't be passed around.
2. **"You rode with…" after an event.** The day after, the event page and a card on Home list riders
   who checked in that you aren't friends with yet, each with one **Add** button. (They get a
   normal request.)
3. **Exact handle.** Type `@handle`, get that one rider or nothing. Works for everyone.
4. **Search.** Part of a handle or name finds riders who have "Let riders find me in search" on
   (`rider_privacy.findable`). **On by default since 035 (2026-12-11)** — it was opt-in, and finding people to
   friend was too hard. It shows handle, display name and picture only; the rest stays behind the profile circle.
   Riders who never touched the setting were switched on with an alert; anyone who had turned it off stayed off.
5. **Crews:** join from a crew page (open / request / invite-only as today); admins invite members
   by handle or by showing the crew QR.

### Managing connections — one "People" screen
Replace the Crews tab with **People** (Home · People · Messages · Me), with three sections:
- **Friends** — searchable list. Tap a friend: Message · Invite to an event · Remove · Block.
- **Requests** — incoming (Accept / Decline) and sent (Cancel). Message requests stay in Messages.
- **Crews** — my crews with my role; crew page shows roster (per crew setting), events, join
  requests for admins.
Blocked riders live under Me → Privacy → Blocked (with Unblock), out of the way.

### Visibility levels — one "Privacy" screen
Each setting picks a circle. Recommended defaults in **bold**:

| Setting | Choices | Default |
|---|---|---|
| Who can find me in search | **Everyone** · Nobody (handle + QR still work) | **Everyone** (was Nobody until 035) |
| Who can see my garage, crews and Instagram | Everyone · **Rode with** · Friends | **Rode with** |
| Who can see my home city | Everyone · **Rode with** · Friends | **Rode with** |
| Who can message me | Anyone (as a request) · **Rode with** (as a request) · Friends only | **Rode with** |
| Show me on guest lists | Everyone who can see the event · **Friends + host** · Host only | **Friends + host** |

What everyone always sees: your handle and avatar — enough to recognize you, nothing more.
Hosts always see their own guest list (they need it at the lot). Blocks override every setting.

Crew settings (admins): Listed / unlisted (exists) + **Roster visible to: Members only (default)
· Everyone**.

### How it lands in the database (SQL-first, same pattern as events)
- `private.fn_rode_with(a, b)` — shared check-in in the last 12 months or a shared active crew.
- `private.fn_circle_allows(viewer, owner, setting)` — one function every policy asks, like
  `fn_event_access` does for events (so the rules can't drift and can be previewed with
  "view my profile as…").
- `rider_privacy` table (one row per rider, the settings above), default row created with the profile.
- Tighten `p_rider_read` / `p_bike_read` to: yourself, friends, rode-with, or anyone you share an
  event or conversation with. Exact-handle lookup and search go through `fn_find_rider(handle)` /
  `fn_search_riders(text)` so they can enforce `is_discoverable` and return only safe columns.
- `rider_code` (short-lived tokens) + `fn_my_rider_code()` / `fn_redeem_rider_code(token)`.
- `vw_event_attendees` honors "show me on guest lists" (hidden riders count toward totals only).
- `report` gains a `rider` target.

### Proper BoltStack linking (already designed, needs screens)
Me → Proper BoltStack: shows "Linked as HOLDER-CODE" or two buttons — **Start my stack**
(self-create) and **I have a claim code** (claim). Moving to a new account stays an admin-assisted
migration (rules in docs/concept.md). The holder's public page shows stack + propers only — never
the rider's handle unless the rider turns that on.

---

## Part 3 — Decisions for Lucas
1. **Scanned QR = instant friends?** Recommended yes (you chose to show it).
2. **Replace the Crews tab with People** (Friends · Requests · Crews)? Recommended yes.
3. **"Rode with" circle** as the default for profile details and DMs? Or keep it simpler with only
   Friends / Everyone?
4. **Search default off** — riders opt in to being findable. Recommended yes. *(Reversed 2026-12-11, 035: on by
   default, a box on Welcome to turn it off, and the switch in Privacy.)*
5. **Crew rosters members-only by default.** Recommended yes.
6. Fix the "whole rider list is readable" gap now (before people screens), even if the rest waits.
   Recommended yes — it's a small migration.
