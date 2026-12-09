# Proper BoltStack — public pages and access without a LotDaze account

**Status:** plan written 2026-11-30, questions at the bottom. Built so far (025, 2026-11-30): the new
stack cards and the washer page — see "Built" below. Washer photos are designed and the database is
ready; uploads go to Cloudflare R2 (026).

Goal: anyone who earned washers can see their stack, and anyone can check that a washer is real, whether
or not they use LotDaze. LotDaze stays one way in, not the only way.

## Built (028, 2026-12-09): earning in the app

The whole path from "did it" to "proper", in LotDaze:

1. **Log** (`/me/boltstack/log`, `pages/LogAward.tsx`): pick from the list (search by name or number),
   when, where (town only), proof (someone saw it / video link / both), optional note. Or log it **for a
   friend** by their PB- code — then you're their first witness.
   Got a detail wrong? **Fix the details** on the award page (`/pbs/a/<id>/edit`) — any of them, until the
   first vouch (032). The first version stays in the record; the correction is added to it.
2. **Ask a witness** (`/pbs/a/<award id>`, `pages/AwardPage.tsx`): the award page shows the logged →
   witnessed → stamped steps and, for the holder, a share link + QR code. The award id is the link;
   anyone signed in who has it can open it (`fn_pbs_award`). The note and witness statements show only to
   the holder and staff.
3. **Vouch**: the witness opens the link and taps "I saw it". No stack yet? They start one right there.
4. **Stamp**: stampers get a queue (`/pbs/staff`, `fn_pbs_stamp_queue`) — witnessed first. On the award
   page: record a witness who told them in person, and stamp it with the next free serial, today's date
   and their last initials filled in (`fn_pbs_stamp_defaults`).
5. **Challenge**: anyone signed in, from the award page or the public washer page (by serial). PBS
   admins rule on the Challenges tab; upheld = voided. One open challenge per rider per award.
6. **Alerts** on Me: witnessed, stamped, challenged, ruled.

PBS admins also get **Moves** (account moves waiting on an admin, after the 7-day wait) and **Staff**
(add/remove stampers and admins by handle). **The list** (`/pbs/list`, public) shows every
accomplishment by vibe with your progress, and a **record check** that walks the hash chain
(`fn_pbs_verify_ledger`) for anyone.

## Built (025, 2026-11-30)

**Stack cards** (`/pbs/<code>`, `pages/PbsStack.tsx`): each washer shows a washer drawn in its vibe's
color, a colored edge, the list number and vibe ("#23 · STUNTS"), the accomplishment, and the stamped
date **with the year**. The serial links to the washer page. Tap a card to open the details: the full
accomplishment text, what counts as proof, when and where it was done, how many witnessed it.

**Washer page** (`/pbs/w/<serial>`, `pages/WasherPage.tsx`, `fn_pbs_washer`): VALID PROPER or
VOIDED (with the date) in big letters, the serial in stencil, the washer in its vibe color, list number,
accomplishment, who earned it (links to their stack), when, where, witnesses, stamped date, material,
and two photo slots: **Engraved** and **Stamped**. Works signed out. No stamper name.

**Catalog fields:** `pbs.accomplishment.number` (the permanent list number; set once, can't be
changed or reused) and `pbs.vibe.color` (#rrggbb). Set through `fn_pbs_upsert_accomplishment(...,
p_number)` and `fn_pbs_upsert_vibe(..., p_color)`. **Until the real list is imported, nothing has a
number or color**, so the cards show only the vibe name and a gray washer.

## Washer photos

Two optional photos per washer:

| Photo | What | Who can set it (025) |
|---|---|---|
| Engraved | the clean washer as engraved, before it's bought | stampers and PBS admins |
| Stamped | the washer after it's stamped; can be replaced later | stampers and PBS admins, or the holder (through their linked LotDaze account) |

- `pbs.washer_photo` keeps every change (append-only, in the ledger). The newest row of each kind is the
  one shown; a row with no path removes the photo. Voided washers take no new photos.
- `fn_pbs_set_washer_photo(serial, kind, path)` checks who's asking and that the path is
  `<SERIAL>/<kind>-<id>.<jpg|png|webp>`.
- Files would live in a **public** bucket `washers` (washer pages are public anyway). Photos are resized
  and stripped of location data on the phone before upload, like garage photos.
- **Not built:** the bucket and the upload buttons, until storage is decided.

**Storage sizing.** At 1200 px WebP a washer photo is about 150–250 KB, so 1 GB holds roughly 4,000–6,000
photos (2,000–3,000 washers with both photos).

| Option | Cost | Notes |
|---|---|---|
| Supabase Storage (what avatars and garage photos use) | Free plan: 1 GB total across all buckets; Pro is $25/mo for 100 GB | nothing new to set up; shares the 1 GB with the rest of LotDaze |
| Cloudflare R2 | 10 GB free per month, no download fees | separate service; needs a small upload step on the Cloudflare side; LotDaze already deploys there |

## What exists today

| Piece | Where | Who can use it |
|---|---|---|
| Stack page `/pbs/<PB-code>` | LotDaze app, works signed out | anyone with the code. Shows the holder's name and **stamped propers only** (accomplishment, vibe, serial, stamped date) |
| `fn_pbs_holder_stack(code)` | database, open to everyone | feeds the page above |
| `fn_pbs_verify_washer(serial)` | database, open to everyone | what a washer is for, the holder, when and where (city), how many witnessed it, stamped date, valid or voided. **No page uses it yet** |
| `fn_pbs_catalog()` | database, open to everyone | vibes and accomplishments — the list page `/pbs/list` (works signed out) |
| `fn_pbs_ledger_head()` / `fn_pbs_verify_ledger()` | database, open to everyone | proof the record hasn't been edited — "The record" card on `/pbs/list` |
| Award page `/pbs/a/<id>` | LotDaze app, signed in | the share link a holder sends a witness (028) |
| Me → Proper BoltStack | LotDaze app, signed in | your whole stack, including partials (logged, witnessed, waiting for a stamp) |
| Staff-made stacks | lot days | a card with a PB- code (public) and a one-time claim code (secret) to link the stack to an account later |

So a rider without LotDaze can already open `/pbs/<their code>` and see their stamped washers. They
can't see anything still in progress ("witnessed, waiting for a stamp"). Today only a linked LotDaze
account can see that.

## What's missing or risky

1. **Printed links are forever.** Cards and washers will carry a URL or QR code. Today that would be
   `lotdaze.recd-it.app/pbs/…`, which is a borrowed domain. If the address moves, every printed card breaks.
   This must be decided **before** cards with QR codes are printed.
2. **Rough page.** No grouping by vibe, no progress ("4 of 12 in Wheelies"), no link to verify a washer.
3. **No washer check page.** "Scan this washer → it's real, earned by X on Y" doesn't exist.
4. **The page looks like LotDaze.** Someone who only knows Proper BoltStack lands on another brand and
   may think they need a LotDaze account (which is 18+ and asks for terms).
5. **In-progress work is invisible without an account** (see above).
6. **Claim codes have no attempt limit.** Fine while they're one-time and only link an account. If they
   ever become a "view key" (option B below), they need an attempt limit.

## Proposed pages

All read-only and work signed out. Same data as now, through the open functions above.

**A. Stack page** `/pbs/<code>`
- Holder name, code, "stacking since", count of propers.
- Propers grouped by vibe, each vibe with progress (stamped / in the vibe). Season drops and limited
  editions tagged.
- Each washer: name, serial, stamped date, city, witness count. Tap → washer page.
- A share button and a QR code for this page (for the holder to show people).
- Footer: "Record checked: ledger intact as of <time>" (from `fn_pbs_verify_ledger`).
- If partials are allowed (question 3): a "Waiting for a stamp" section with the witnessed count.

**B. Washer page** `/pbs/w/<serial>` (what a washer's QR points to)
- Big VALID or VOIDED. What it was earned for, by whom (holder name, links to the stack), when, city,
  witnesses, stamped date. A voided washer shows when it was voided.
- No stamper name (the function doesn't return it, and it would reveal who is staff).

**C. Catalog** `/pbs/catalog`: vibes and accomplishments, current season drops, and "Propose one"
(links to the proposal form on the Proper BoltStack site).

**D. Lookup** `/pbs`: type a PB- code or a washer serial and go.

**Look:** Proper BoltStack branding on these pages (its own name and colors), no LotDaze tab bar, no
sign-in prompt. A small "Track your stack in LotDaze (18+)" link at the bottom is the only cross-sell.

## Where the pages live

| Option | How | Good | Not so good |
|---|---|---|---|
| 1. LotDaze app (today) | Routes in `apps/web`, signed-out | one codebase, already works | LotDaze's borrowed domain; LotDaze look unless styled separately |
| 2. The Proper BoltStack site | `properboltstack.github.io`, small JS calling the same open functions | its own brand, already exists | second codebase; GitHub Pages can't do `/pbs/<code>` paths cleanly (needs `?code=` or a 404 trick); the site's address is GitHub's, not yours |
| 3. **Own domain → same app** (recommended) | Buy e.g. `properboltstack.com` (~$10–15/yr), point it at the same Cloudflare Worker; the app shows only the PBS pages on that hostname | one codebase, its own brand, **permanent printed links you control** | a yearly domain bill. Buying it doesn't announce anything — the domain can sit quiet until launch |

Recommendation: build pages A–D in the app now (they're needed whichever option wins) with PBS styling.
Decide the domain before printing any QR codes. With option 3, `properboltstack.github.io` can keep the
catalog/proposal pages, or forward to the new domain.

## Access without a LotDaze account

| Option | What the holder gets | Work | Notes |
|---|---|---|---|
| **A. Public page only** (today) | stamped washers | none | in-progress stays hidden |
| **B. Card key** | everything on their stack, including in-progress, by entering the claim code from their card on the stack page | small: one read function + an attempt limit + "reissue code" for staff | the code keeps working as a view key until the stack is linked to an account; after that the account is the key. Lost card → staff reissue |
| **C. Proper BoltStack sign-in** | email code sign-in just for their stack, no LotDaze profile | large: every PBS function assumes a LotDaze rider today; adds emails to PBS | goes against "no separate PBS login" (concept.md). Not recommended now |
| **D. Show in-progress publicly** | everything, by code, no key | tiny | answers "what's public" (concept.md open question) the simple way; partials could be visible before they're proven |

Recommendation: **A now plus B**. B keeps in-progress work private without forcing an account, and it
uses the card people already get at lot days. If you'd rather make partials public (D), B isn't needed.

What a no-account holder still can't do (and doesn't need to): witness for others or log awards
themselves. Staff and friends with accounts do that for them (`p_for_holder_code`,
`fn_pbs_staff_record_witness`).

## Questions for Lucas

Answer inline (after each `>`), then I'll build.

1. **Permanent address for printed QR codes:** buy a Proper BoltStack domain (option 3), use
   `properboltstack.github.io` (option 2), or keep it under LotDaze for now and don't print QR codes yet?
   >
2. **Where pages live:** in the LotDaze app with PBS styling (recommended), or on the static site?
   >
3. **In-progress work public?** Show "witnessed, waiting for a stamp" on the public stack page, or keep it
   to the holder (account or card key)?
   >
4. **Card key (B):** let the claim code also open the full private view until the stack is linked?
   >
5. **Voided washers:** show them as VOIDED on the washer page (recommended, it's the point of
   verification), or hide them?
   >
6. **Ages:** LotDaze is 18+. Can Proper BoltStack holders be under 18 (staff-made stacks at a lot day)?
   If yes, public pages should show a nickname only, never a photo, and we should say so on the card.
   >
7. **Names on public pages:** the stack's display name is public. Keep it free choice, or guide staff to
   write a riding nickname rather than a real name on staff-made stacks?
   >

**Washer photos and numbers (added with 025), answered 2026-11-30:**

8. **Storage for washer photos:** Cloudflare R2 (10 GB free). Built in 026; see docs/pbs-catalog.md.
9. **Stamped photo:** the holder can add it. It's the back of the washer (stamped with a 6-digit date
   and 2–3 letter initials); the front is laser engraved.
10. **Replaced photos:** keep them. The original is the engraved photo Lucas takes while making the washer.
11. **Import the real list:** done in 026. The database is the source of truth; docs/pbs-catalog.md shows
    how to change it.
