# LotDaze

*Meet-up coordination for stunt riders and bike life — lot days, ride outs, shows, hang outs.*

Built the same way as Rec'd It: Postgres-first on Supabase, the data model built up from the rider,
business rules living in the database, and the app as a thin client on top.

**Database map:** [docs/schema](docs/schema/README.md) — every table, column and function, how they connect (diagrams), and where the app uses each one. Generated from the migrations.

## Data model

```
rider ─┬─ bike (the garage)
       ├─ rider_riding_style ── riding_style (lookup)
       ├─ connection (friends: pending / accepted / declined / blocked — one row per pair)
       ├─ org_member ── org (crew / club / org / shop / promoter; parent_org_id = crews under orgs)
       ├─ event_rsvp ─────┐
       ├─ event_checkin ──┼── event ── event_type (Lot Day │ Ride Out │ Show │ Hang Out │ …)
       ├─ event_invite ───┤     ├── host: a rider OR an org (exactly one)
       └─ spot (saved)    │     ├── event_location (exact spot — separate access rule)
                          └─────└── event_update (host posts; Realtime feed)
```

1. **`rider` is the atom.** Handles, not legal names. No emails, phones, or addresses stored on the
   profile — `home_area` is city-level. Login lives in Supabase Auth and links via `auth_subject`.
2. **Friends without a group.** `connection` stores each pair once (lower id first), so A→B and B→A
   can't both exist. Blocking is a status on the same row and overrides everything else.
3. **Orgs at every size.** One self-referencing `org` table handles a 5-person crew, a club, or a
   regional org with crews under it. A trigger blocks hierarchy loops. Join policy is `open`,
   `request`, or `invite_only`. Exactly one owner per org (enforced by a unique index).
4. **Events have one host** — a rider or an org — and a visibility: `public`, `friends`, `org`,
   or `invite_only`. Invites go to a rider or a whole org.
5. **The spot is protected separately.** `event_location` has its own access rule: the event can be
   visible while the exact spot stays hidden until `location_reveal_at`, and optionally only to riders
   who RSVP'd (`location_requires_rsvp`). Canceled/postponed events hide the spot.
6. **RSVP with capacity + waitlist.** Plus-ones count against capacity. When someone drops, the oldest
   waitlisted rider is promoted automatically.
7. **Monitoring** is views: `vw_upcoming_events` (home feed), `vw_event_card`, `vw_event_attendees`,
   `vw_event_turnout` (said going vs. showed up), `vw_my_connections`, `vw_my_orgs`, `vw_rider_profile`.

## Security stance

The database is the security boundary. Every table has RLS on; `anon` sees nothing.
Writes that carry rules (friend requests, joins, invites, RSVPs, check-ins, host updates) go only
through `fn_*` functions, and those functions work out the caller from the login token — the app never
says "act as rider X." Blocks hide events, profiles, garages, and attendee rows in both directions.

## Files

| File | Contents |
|---|---|
| `supabase/migrations/…01_foundation_riders.sql` | Enums, audit log, rider, bike, riding styles, connections |
| `supabase/migrations/…02_crews_orgs.sql` | Orgs (with hierarchy) and membership |
| `supabase/migrations/…03_events.sql` | Event types, saved spots, events, locations, invites, RSVPs, check-ins, updates |
| `supabase/migrations/…04_access_rules.sql` | Visibility helpers + RLS policies on every table |
| `supabase/migrations/…05_views_functions.sql` | Workflow functions (the write API) + read views |
| `supabase/migrations/…06_decorum.sql` | 18+ sign-up, settings, staff roles, lot permission, officials coordination, house-rules ack, after-event report |
| `supabase/migrations/…07_messaging.sql` | Event/crew/DM chats, message requests, staged deletion, reports, moderator review |
| `supabase/migrations/…08_proper_boltstack.sql` | Proper BoltStack source of truth (`pbs` schema) + public verification |
| `supabase/migrations/…09_proving_ground.sql` | Aggregate stats for municipalities/police, opt-out, host track record |
| `supabase/migrations/…10_geo.sql` | Places, home city, event area point, near-me search (home / chosen city / device) |
| `supabase/migrations/…12_api_grants.sql` | Explicit Data API privileges (new Supabase projects don't auto-grant) |
| `supabase/migrations/…11_place_seed.sql` | 17,343 US cities and towns (GeoNames, CC BY 4.0 — attribution required in the app) |
| `supabase/migrations/…22_lot_permissions.sql` | Saved spots + lot permission through functions, sharing, crew hosts, Verbal OK, reminders, town time zones (`docs/permissions.md`) |
| `apps/web/` | The web app (PWA) — see `apps/web/README.md` |
| `docs/concept.md` | What LotDaze is for, the four pillars, PBS lifecycle, where tunable rules live |
| `supabase/migrations/…24_event_report.sql` | After-event report: text limits, ride outs skip "lot left clean", one nudge to hosts 3 hours after the end (pg_cron) |
| `supabase/migrations/…25_pbs_washer_pages.sql` | Washer pages: permanent list numbers, vibe colors, washer photos (append-only), `fn_pbs_washer` |
| `supabase/migrations/…26_pbs_catalog_and_washer_uploads.sql` | The real Proper BoltStack list (7 vibes, 100 numbered), capstones, permanent numbers / no deletes, washer photo rights (`docs/pbs-catalog.md`) |
| `supabase/migrations/…27_pbs_stamp_dates.sql` | Each proper keeps the stamping date (besides the accomplishment date) and the stamper's 2–3 letter initials |
| `apps/web/worker/` | Cloudflare Worker: washer photo upload/read in R2 (`/api/washer-photo`, `/washers/*`); everything else is the static app |
| `supabase/tests/scenario_test.sql` | Rider walkthrough, 314 checks across everything above, incl. must-fail and tamper checks |
| `supabase/tests/ci_bootstrap.sql` | Stand-ins for Supabase roles + `auth.uid()` so tests run on plain Postgres |
| `supabase/config.toml` | Supabase CLI project config (from `supabase init`) |
| `.github/workflows/database.yml` | Test every change; deploy `uat` to the UAT project (and `main` to prod, once it exists) after tests pass |
| `docs/branching.md` | dev / UAT / production branches and how a change gets promoted |
| `CLAUDE.md` | Working notes so any Claude session can pick the project up |

## Workflow functions (the write API)

| Area | Functions |
|---|---|
| Profile | `fn_create_profile` (then edit your own row directly; `bike`, `rider_riding_style` are direct-edit too) |
| Spots + lot permission | `fn_save_spot`, `fn_archive_spot`, `fn_record_spot_permission`, `fn_update_spot_permission`, `fn_revoke_spot_permission`, `fn_share_spot`, `fn_set_spot_host`, `fn_remove_spot_access`; platform admins: `fn_delete_spot_permission`, `fn_delete_spot` (see `docs/permissions.md`) |
| Friends | `fn_request_connection`, `fn_respond_connection`, `fn_remove_connection`, `fn_block_rider`, `fn_unblock_rider` |
| Orgs | `fn_create_org`, `fn_join_org`, `fn_invite_to_org`, `fn_review_join_request`, `fn_set_member_role`, `fn_leave_org`, `fn_remove_member` |
| Events | `fn_create_event` (`p_spot_id` = a saved spot), `fn_update_event`, `fn_invite_to_event`, `fn_submit_rsvp` (pass `p_ack_rules`), `fn_check_in`, `fn_post_event_update`, `fn_file_event_report` |
| Messaging | `fn_start_dm`, `fn_respond_dm_request`, `fn_send_message`, `fn_delete_message`, `fn_mark_read`, `fn_set_muted`, `fn_report` |
| Moderation | `fn_reports`, `fn_review_report`, `fn_moderator_read_chat` (logged), `fn_moderate`, `fn_admin_rider_search`, `fn_admin_rider`, `fn_staff_actions`, `fn_my_status` |
| App admin | `fn_platform_staff_list`, `fn_set_platform_role`, `fn_feedback_list`, `fn_review_feedback`, `fn_admin_spec`, `fn_admin_list`, `fn_admin_record`, `fn_admin_edit`, `fn_admin_create`, `fn_admin_delete` |
| Proper BoltStack | `fn_pbs_create_my_holder`, `fn_pbs_claim_holder`, `fn_pbs_log_award`, `fn_pbs_witness`, `fn_pbs_stamp`, `fn_pbs_challenge`, `fn_pbs_request_migration`, `fn_pbs_answer_migration`, `fn_pbs_my_awards`, `fn_rider_propers`, `fn_pbs_set_washer_photo`, `fn_pbs_washer_photo_rights` |
| PBS staff | `fn_pbs_staff_create_holder`, `fn_pbs_staff_record_witness`, `fn_pbs_rule_challenge`, `fn_pbs_decide_migration`, `fn_pbs_upsert_vibe`, `fn_pbs_upsert_accomplishment`, `fn_pbs_grant_role` |
| Public (no login) | `fn_pbs_verify_washer`, `fn_pbs_washer`, `fn_pbs_holder_stack`, `fn_pbs_catalog`, `fn_pbs_ledger_head`, `fn_pbs_verify_ledger`, `fn_public_stats` |
| Stats | `fn_set_my_stats_sharing`, `fn_set_org_stats_sharing`, `fn_track_record` |
| Near me | `fn_search_places`, `fn_events_near_home`, `fn_events_near_place`, `fn_events_near` (device, rounded); set `rider.home_place_id`, `event.area_place_id` directly |

Call from the client with `supabase.rpc('fn_submit_rsvp', { p_event, p_response: 'going', p_ack_rules: true })`.

## Turning on deploys

The test job runs on every push and PR right away. The deploy job is skipped until you configure it:

1. Create a Supabase project (free tier is fine to start). Note its **project ref** (in the URL / Project Settings) and the **database password**.
2. **Create a scoped personal access token** (this is what lets GitHub Actions log in to Supabase as you):
   1. Go to <https://supabase.com/dashboard/account/tokens> (avatar → Account → **Access Tokens**) → **Generate new token**.
   2. **Name:** `lotdaze-github-deploy` — so you know what it's for when you see it later.
   3. **Expires in:** pick the longest you're comfortable with (max is 1 year). Put a reminder on your
      calendar a week before; when it expires, deploys fail until you swap in a new one.
   4. **Resources:** *selected projects* → only the LotDaze project. Not the whole org.
   5. **Permissions:** start from the **No access** preset (the *Read-only* preset includes secrets),
      then set these to **Read**: **Project Settings**, **API Keys**, **API Key Secrets**, **Database**.
      `supabase link` needs all four. Without **Database: Read** it links "successfully" but can't
      fetch the IPv4 pooler address, and the deploy then fails with *IPv6 is not supported* —
      GitHub's runners are IPv4-only. The migrations themselves run over the database connection
      using `SUPABASE_DB_PASSWORD`, not through this token.
   6. Check the review screen, generate, and **copy the token right away** (starts with `sbp_`) —
      it's shown once. If you lose it, delete it and make another.
   7. Don't create a *legacy* (full-account) token for this, and never paste the token in a file in the repo.
3. In this repo: **Settings → Secrets and variables → Actions**
   - *Secrets*: `SUPABASE_ACCESS_TOKEN`, `SUPABASE_DB_PASSWORD`
   - *Variables*: `UAT_SUPABASE_PROJECT_ID` = the project ref (the current project is UAT;
     production gets `PROD_SUPABASE_PROJECT_ID` later — see docs/branching.md)
4. **Pooler host**: the deploy connects through Supabase's IPv4 *session pooler* (GitHub's runners
   only speak IPv4). Its host is set as `SUPABASE_POOLER_HOST` in `.github/workflows/database.yml`
   (Supabase → **Connect** → Session pooler → `host`). The workflow builds the connection string
   from that, the project ref, and the `SUPABASE_DB_PASSWORD` secret (any characters are fine).
5. Re-run the **Database** workflow on `uat` (Actions tab → Run workflow) or push a change under `supabase/` to `uat`.

## Web app hosting (Cloudflare Workers — free, already where recd-it.app's DNS lives)

`apps/web/wrangler.jsonc` tells Cloudflare what to upload (`./dist`) and to serve the app for every
address (single-page app). Setup, once:

1. Cloudflare → **Workers & Pages → Create → Import a repository** → `narlaq/lotdaze`.
2. Project name `lotdaze` · Build command **`npm run build`** · Deploy command **`npx wrangler deploy`** ·
   Advanced settings → **Path `apps/web`**.
3. **Build** variables (needed while building, not at runtime):
   `VITE_SUPABASE_URL` = `https://patqhjoxxicpmohrepfu.supabase.co` and `VITE_SUPABASE_ANON_KEY` =
   the **anon public** key (Supabase → Project Settings → API). Both are safe in a browser app; RLS
   does the protecting. Never put the `service_role` key in the web app. If you add them after the
   first deploy: the Worker → **Settings → Build → Variables and secrets**, then retry the build.
   (The build fails with a clear message if they're missing.)
4. The Worker → **Settings → Domains & Routes → Add → Custom domain** → `lotdaze.recd-it.app`.
5. Supabase → **Authentication → URL Configuration**: Site URL `https://lotdaze.recd-it.app`;
   Redirect URLs add `https://lotdaze.recd-it.app/**`, `http://localhost:5173/**` and
   `https://*-lotdaze.*.workers.dev/**` (preview builds).

6. The Worker → **Settings → Build → Branch control**: production branch **`uat`** (docs/branching.md).

Every push to `uat` then rebuilds and redeploys; every other branch (and pull request) gets a preview URL.
GitHub Actions (`web.yml`) separately typechecks, tests and builds every change.

## Sign-in (email: code + link)

LotDaze uses Supabase's passwordless email sign-in (`supabase.auth.signInWithOtp({ email })`).
The email carries **both** a sign-in code (length set in Supabase → Auth → Email → Email OTP Length; the app accepts 6–10 digits) and a link: the code works everywhere (including the
installed app on a phone, where links tend to open in the wrong browser); the link is a backup.

1. **Resend as the sender.** LotDaze borrows Rec'd It's domain (`recd-it.app`, DNS on Cloudflare)
   until it has its own name — subdomains are free:
   - **App address (later):** `lotdaze.recd-it.app`, a Cloudflare DNS record pointing at wherever the
     front end is hosted. `.app` domains are HTTPS-only in every browser, so the host must serve HTTPS
     (Cloudflare and the usual hosts do this automatically).
   - **Email:** in Resend → **Domains → Add domain** → `lotdaze.recd-it.app` (its own entry, so
     LotDaze's email reputation stays separate from Rec'd It's). Let Resend add the DNS records via its
     Cloudflare connection (or copy them into Cloudflare by hand), wait for **Verified**.
   - Resend → **API Keys** → create one, *Sending access*, limited to `lotdaze.recd-it.app`.
   - Supabase → **Authentication → Emails → SMTP Settings**: host `smtp.resend.com`, port `465`,
     username `resend`, password = that API key, sender `no-reply@lotdaze.recd-it.app`, sender name `LotDaze`.
   - Also set Supabase → **Authentication → URL Configuration → Site URL** to `https://lotdaze.recd-it.app`
     once the front end exists (the link in the email points there).
   - When LotDaze gets its real name and domain: verify the new domain in Resend, change the sender
     and Site URL in Supabase. Nothing in the database changes.
2. **Raise the email limit**: Authentication → Rate Limits → emails per hour (30 is the default with
   custom SMTP; raise it before a big event).
3. **Templates — paste into BOTH**: Authentication → Emails → Templates → **Magic Link** *and*
   **Confirm signup** → paste `supabase/templates/magic_link.html`; subject `Your LotDaze code: {{ .Token }}`.
   (Brand-new emails get *Confirm signup*, returning riders get *Magic Link*. Skip one and half your
   riders get Supabase's default email with no code.)
4. **URL Configuration** (Authentication → URL Configuration): Site URL `https://lotdaze.recd-it.app`;
   Redirect URLs `https://lotdaze.recd-it.app/**` (+ `http://localhost:5173/**` for local dev). If the
   app's address isn't on this list, Supabase silently sends the link to the Site URL — which starts
   out as `http://localhost:3000`.
5. In the app, after the rider types the code:
   `supabase.auth.verifyOtp({ email, token: code, type: 'email' })`. Then call
   `fn_create_profile` the first time (18+ and terms checkboxes).

## Granting staff (platform admin, moderators, Proper BoltStack admin/stampers)

Staff roles are granted **by hand in the Supabase SQL Editor, keyed by the account's email** — never in
a migration. (Once there's an app admin, platform roles can also be added and removed in the app: Me → Staff →
Staff, by handle, logged in `staff_action`. Proper BoltStack roles stay here and on the BoltStack staff page.) This repo is public: emails, and which handle is an admin, don't belong in it. Every grant
is still recorded (`audit_log` for `platform_staff`, the hash-chained `pbs.ledger` for `pbs.staff`).

The account must have finished sign-up (picked a handle) first. Check, then grant (SQL in the
house style — docs/sql-style.md):

```sql
-- 1. Find the accounts (both should come back)
SELECT
    users.email AS "Email"
    , rider.handle AS "Handle"
FROM
    auth.users
    INNER JOIN public.rider ON users.id = rider.auth_subject
WHERE
    LOWER(users.email) IN ('admin@example.com', 'staff@example.com');

-- 2. Grant. Roles: platform_staff = app_admin | moderator;  pbs.staff = pbs_admin | stamper
BEGIN;

INSERT INTO public.platform_staff
(
    rider_id
    , role
)
SELECT
    rider.rider_id
    , CAST ( 'app_admin' AS public.staff_role )
FROM
    auth.users
    INNER JOIN public.rider ON users.id = rider.auth_subject
WHERE
    LOWER(users.email) = 'admin@example.com'
ON CONFLICT DO NOTHING;

INSERT INTO pbs.staff
(
    rider_id
    , role
)
SELECT
    rider.rider_id
    , CAST ( 'pbs_admin' AS pbs.staff_role )
FROM
    auth.users
    INNER JOIN public.rider ON users.id = rider.auth_subject
WHERE
    LOWER(users.email) = 'admin@example.com'
ON CONFLICT (rider_id, role) DO UPDATE
SET
    revoked_at = NULL;

COMMIT;

-- 3. Check who holds what
SELECT
    rider.handle AS "Handle"
    , CAST ( platform_staff.role AS TEXT ) AS "Role"
    , 'platform' AS "Area"
FROM
    public.platform_staff
    INNER JOIN public.rider ON platform_staff.rider_id = rider.rider_id
UNION ALL
SELECT
    rider.handle
    , CAST ( staff.role AS TEXT )
    , 'pbs'
FROM
    pbs.staff
    INNER JOIN public.rider ON staff.rider_id = rider.rider_id
WHERE
    staff.revoked_at IS NULL;
```

Once a PBS admin exists, more stampers and PBS admins can be added **in the app**: Me → Staff → Proper
BoltStack → Staff tab (by handle; you can't remove your own admin role there). Platform roles (app_admin,
moderator) are SQL-Editor only.
To take a role away: `DELETE FROM public.platform_staff WHERE …` / `UPDATE pbs.staff SET revoked_at = NOW() WHERE …`.

## Push notifications

Riders get a notification on their phone or computer when someone messages them (Me → Notifications).
By default the lock screen only says who messaged ("New message from @bree"); riders can choose to show the chat
and the message. How it works, where it works (iPhone: installed app only), and the **one-time setup**
(keys in Cloudflare as Secrets, the hook secret in Supabase Vault) are in [docs/notifications.md](docs/notifications.md).
Until that setup is done, nothing is sent and nothing breaks.

## Moderation

Platform staff work in the app: **Me → Staff** (`/admin`). Nothing here needs the SQL Editor any more.

| Page | Who | What |
|---|---|---|
| Reports | moderators, app admins | What was reported, by whom, why, and who's behind it. Act on it right there — warn or suspend that rider, remove the message, take the event down, hide the crew — with a reason. Acting closes the report with what was done (the reporter sees it). Or dismiss it, or close it as handled another way. Reading a reported chat is a button; every read is logged with the report id. |
| Riders | moderators, app admins | Look anyone up by handle or name: status, staff roles, reports about them or their posts, and everything staff did about them. Warn, suspend, lift a suspension. |
| Action log | moderators, app admins | Every action and data edit: what, on what, who, why — and for edits, each field before and after. |
| Tester feedback | app admins | Set a status, reply; the tester sees it and gets an alert. |
| Data editor | app admins | Kinds of event and their extra fields, riding styles, app settings, and fixing the wording on a rider profile, crew or event. |
| Staff | app admins | Add or remove moderators and app admins by handle. You can't remove your own app admin role. |

How the actions work (all in `fn_moderate`, migration 034; every one needs a reason and lands in `staff_action`):
- **Suspend**: `rider.status = 'suspended'` — `fn_me()` only returns active riders, so they're locked out of
  everything. Signing in shows "Account suspended" with the moderator's note (`fn_my_status`). Staff can't be
  suspended (take the role away first), and nobody can suspend themselves.
- **Warn**: a `moderator_note` alert on their Me page with the note.
- **Remove message**: sets `message.deleted_at`; the row stays.
- **Take an event down**: cancels it if needed (guests get a "Canceled by LotDaze moderators." update), then
  the 033 delete — hidden for everyone, chat closed, its alerts cleared. **Restore** brings it back, still canceled.
- **Hide / restore a crew**: `org.status` suspended / active.

The data editor only reaches what `fn_admin_spec()` lists (tables and columns), and the table's own CHECK rules
still apply. **Changes made there live only in that database** — they aren't migrations. That's fine for UAT
today; when production exists, either make the same change there through its own editor or write it as a
migration so both match.

The first app admin is still granted in the SQL Editor (see "Granting staff"); after that, use the Staff page.

## Next up

- Notification triggers for events (invite received, location revealed, event changed) — table exists
- Storage buckets + rules for permission proof photos and evidence video
