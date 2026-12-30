# LotDaze — working notes for Claude

Meet-up coordination app for stunt riders and bike life (lot days, ride outs, shows, hang outs).
**New Claude account? Read `docs/history/2026-12-29-handoff.md` first** (setup, open items, workflow,
secrets inventory). Then `docs/concept.md` — the why (a proving ground that stunt riding done right gets
accepted, like skateboarding did), the four pillars, and the Proper BoltStack partnership.
"LotDaze" is the adopted name (2026-11-29). Owner: Lucas (narlaq). Sister project: narlaq/Rec-d-It — same
architecture and conventions; borrow from it freely (e.g. its messaging design for event chat).

## Ground rules
- **SQL-first.** Postgres on Supabase. Business rules live in the database (RLS + `fn_*` functions);
  the front end is a thin client. Lucas works mainly in SQL — explain front-end pieces plainly.
- **Schema changes = new migration file** in `supabase/migrations/` (timestamp-prefixed, never edit
  one that has been deployed). Never change the schema directly in the Supabase dashboard.
- **Branches: `feature/*` → `develop` → `uat` → `main`** (docs/branching.md). `develop` is the default;
  every change is a PR into it. Promote `develop → uat` to deploy; `main` is production (not set up yet).
- **Deploys go through GitHub Actions** (`.github/workflows/database.yml`): tests on every push/PR,
  `supabase db push` to the UAT project from `uat` (and to prod from `main`, once it exists) after tests pass.
  The web app deploys from `uat` via Cloudflare Workers Builds.
- **Every new rule gets an assertion** in `supabase/tests/scenario_test.sql` (`pg_temp.expect`).
- **Schema map: `docs/schema/`** — every table, view, column, foreign key, policy, trigger and function, how they
  connect, and where the app uses each one. Generated: after adding a migration, rebuild it with
  `python3 scripts/schema-docs/build.py` (psql pointed at a database with every migration applied) and commit
  the pages in the same PR. CI warns when they're stale. New tables go in an area in `AREAS` in that script.
- Keep all project context in this repo (this file + README) so any Claude session can pick it up.

## SQL style
**All SQL follows Lucas's Postgres style guide — see docs/sql-style.md** (revised 2026-11-29).
lowercase snake_case names **unquoted** everywhere (schemas, tables, columns, functions, CTEs, aliases),
UPPERCASE keywords/types/built-ins, clause keywords at column 0 + 4-space indent, leading commas,
`AS` on every column alias (no `AS` on table aliases; full names or roles, never single letters),
`CAST ( x AS T )` never `::`, semicolons, no BEGIN/COMMIT in migrations. Quoted headers
(`AS "Average Minutes"`) only in report queries a person reads, never in views/functions the app reads.
New code: `TEXT` + CHECK over VARCHAR/CHAR, `TIMESTAMPTZ`, identity/UUID not SERIAL, `NOT EXISTS` not
`NOT IN (subquery)`, half-open ranges not `BETWEEN` on timestamps. Applies to migrations, tests, docs
and anything handed to Lucas to run. Migrations 001–020 are restyled to it (formatting only, proven
identical with `supabase/tests/sql_equivalence.py`); 021 refreshes the live function text to match.

## Conventions (match Rec'd It)
- UUID PKs; `fn_touch_updated_at` + `fn_audit_row('<pk>')` triggers on consequential tables.
- Enums for system states; lookup tables (`event_type`, `riding_style`) for vocabulary users extend.
- Workflow functions: `SECURITY DEFINER SET search_path = public, private`, caller resolved with
  `fn_require_me()` from `auth.uid()` — never accept "act as rider X" from the client.
- **Two schemas for functions.** `public` = the API (anything the app calls with `supabase.rpc`).
  `private` = internal helpers (fn_me, fn_are_friends, fn_can_see_event, triggers, jobs…). The Data API
  only exposes `public`, so helpers in `private` can be used by RLS policies but can't be called as
  RPCs. New helper → create it in `private`; new app-facing function → `public` + explicit GRANT.
- RLS on every table, policies `TO authenticated` only. Policy helpers are SECURITY DEFINER to avoid
  policy recursion (org ↔ org_member recursed once — use `fn_member_status` / `fn_org_is_listed`).
- Views use `security_invoker = true` so the caller's RLS applies. **Exception (015):** views that
  show personal columns (`vw_me`, `vw_rider_profile`, `vw_my_connections`) run with owner rights;
  each one MUST filter explicitly and mask by circle. Never add a definer view without both.
- `rider` table: only `rider_id, handle, display_name, avatar_url, status` are readable by the app.
  My own full row = `vw_me`. Rows are visible only via `private.fn_can_see_rider` (friends/requests,
  rode-with, shared conversation, hosts of events I can see, guest lists I may see, invitees, rosters).
- **Explicit grants, every time.** This Supabase project (created after 2026-05-30) does NOT
  auto-grant anon/authenticated on new tables/views/functions in `public`. Every new object the app
  uses needs its GRANT in the same migration (pattern: `012_api_grants.sql`). CI mirrors these strict
  defaults (`ci_bootstrap.sql`), so a missing grant fails the scenario test. Never grant tables to anon.
- Reserved names: rider handles and crew slugs that read like staff or the platform (admin, mod,
  staff, support, official, lotdaze, boltstack… incl. look-alikes like `l0t.daze`) are refused by
  `private.fn_tr_reserved_name`. Staff accounts get their names from the SQL editor, which skips it.

## Privacy is a core feature, not a nice-to-have
Street stunting is illegal in most places; broadcasting meet locations draws attention.
Defaults: events are **invite-only** with the spot behind an RSVP (013). The host opens them up on
purpose: Limited (friends / crew) or Public. Only the host side can invite to private/limited events;
going guests can bring people only to public ones. A crew-hosted invite-only event is hidden from crew
members until the crew is invited. Exact spot in `event_location` with its own rule
(reveal time, RSVP-required); blocks hide everything both ways; profiles store handles and
city-level area only — no legal names, emails, phones, addresses. Keep it that way.

## Proper BoltStack (schema `pbs`) — handle with care
- It is the **source of truth** for accomplishments. `pbs` is not exposed through the API; everything
  goes through `public.fn_pbs_*`. Never grant API roles access to `pbs` tables.
- Append-only: awards, witnesses, propers, voids, award edits, ledger refuse UPDATE/DELETE. Until anyone
  vouches, the holder corrects details by adding a `pbs.award_edit` row (032; the award reads as its latest
  edit everywhere via `vw_award_status`); after that, corrections happen by challenge -> void, never by editing.
- Every pbs insert/update is hash-chained in `pbs.ledger`. `fn_pbs_verify_ledger()` must stay `ok`.
- Witness and stamper are different functions and must differ from the holder.
- Staff (platform admin/moderator, PBS admin/stamper) are granted by hand in the SQL Editor by email —
  see README "Granting staff". **The repo is public: never commit emails or which handle is staff.**

## Tunable rules
All live in `app_setting` (app) and `pbs.setting` (Proper BoltStack) — table in docs/concept.md.
What each kind of event asks for lives in `event_type` and `event_type_detail` (031); the app reads them, so a
label, a job list or a new detail field is a data change, not a code change.
Change them with an UPDATE in a new migration, or (app admins) in the app's data editor (/admin/data, 034) —
editor changes live only in that database, so mirror any that production needs in a migration.

## Running tests locally
`scripts/test-db.sh` does all of this against any Postgres you point it at (PGHOST/PGPORT/PGUSER):
```bash
psql -v ON_ERROR_STOP=1 -f supabase/tests/ci_bootstrap.sql     # fresh, empty database
for f in supabase/migrations/*.sql; do psql -v ON_ERROR_STOP=1 -f "$f"; done
psql -v ON_ERROR_STOP=1 -f supabase/tests/scenario_test.sql    # ends with ALL SCENARIO CHECKS PASSED
```

## Status (2026-12-13)
- Done: 001–005 core (riders, connections, orgs, events, hidden locations, RSVP/waitlist, RLS);
  006 decorum (18+, lot permission, officials coordination, house-rules ack, after-event report);
  007 messaging (event/crew/DM, message requests, staged deletion, reports, moderator review);
  008 Proper BoltStack (catalog, holders, links, awards, witnesses, propers, challenges, migrations,
  hash-chained ledger, public verification); 009 proving-ground stats with opt-out;
  010/011 near-me search (town-center area points, never the spot; device location rounded, never
  stored) + US places seed (GeoNames CC BY 4.0 — attribution required in the app).
  012 adds explicit API grants. 013 moves helpers to `private`, private-by-default events, invite
  revoke, reserved names. 014: one access rule (`private.fn_event_access`) behind RLS *and* the host's
  "view as" preview; `fn_update_event` (only way to edit; posts time/spot-change notes, keeps current
  guests when visibility tightens, promotes waitlist); `vw_my_hosted_events`. 015 people: privacy
  circles (`rider_privacy`, `fn_circle_ok`, `fn_rode_with`), rider/bike/RSVP reads tightened,
  find-by-handle + opt-in search, QR codes (instant friends), DM circle, members-only crew rosters,
  "you rode with" suggestions; headcounts via `fn_event_counts`. 016: photos in Supabase Storage
  (`avatars` public, `garage` private by profile circle; columns hold paths, own-upload only; one photo
  per bike) and ride routes (`event_route`, spot rule, GPX/KML/GeoJSON import). 017: rider profile =
  handle + garage + crews the rider opted to show (`org_member.show_on_profile`, listed crews only,
  inside the profile circle). 018: crew pages/management (`vw_org_card`, `vw_org_roster`, `fn_close_org`,
  admins may change `org_type`). 019: PBS linking from the app (`fn_pbs_me`, rename, cancel move). 020: rewrites every
  function's stored text to the restyled form (formatting only) so the live database matches the repo.
  021: same again for the revised style (unquoted names, AS on column aliases); 001–020 restyled to match.
  022 lot permission (docs/permissions.md): spots and records written only through `fn_*` functions
  (owner edits/revokes, platform admin deletes), crew owner manages crew spots and picks members who
  may host there, sharing a spot with a rider or crew (contact details stay private), `confirmed_verbal`
  ("Verbal OK" badge; counts as confirmed in stats), reminders 14/3 days before expiry (pg_cron),
  `place.time_zone` so an event's date is its own area's, `fn_update_event` takes `spot_id` and unlinks
  the spot when the place is retyped. 023: quoting a message — only from the same chat, not deleted,
  not a system note (the quote is drawn from the original, never copied). 024 after-event report: text
  capped at 2,000, ride outs skip "lot left clean", one `event_report_due` nudge to the host
  `event_report_reminder_hours` (3) after the end, cleared when filed (pg_cron hourly). 025 washer pages:
  `pbs.accomplishment.number` (permanent list number), `pbs.vibe.color`, `pbs.washer_photo` (engraved/stamped,
  append-only, newest wins), `fn_pbs_washer`, richer `fn_pbs_holder_stack`. 026: the real list imported
  (7 vibes, 100 numbered, capstones; the DB is the source of truth — docs/pbs-catalog.md), numbers can't change
  and nothing in the list deletes (triggers), `fn_pbs_washer_photo_rights`. Washer photos in **Cloudflare R2**
  bucket `lotdaze-washers` via the Worker (`apps/web/worker/`, `wrangler.jsonc`): upload checks rights as the
  rider, stores, records (deletes on refusal); `/washers/*` serves them. 027: `pbs.proper.stamped_on` (stamping
  date; the accomplishment date is `award.performed_at`) and `stamper_initials` (2–3 letters, shown publicly;
  default = the stamper's last). 028: reads for the earning/staff screens (`fn_pbs_award` share link, richer
  `fn_pbs_my_awards`, stamp queue + defaults, challenges, moves, staff list, `fn_pbs_set_role` by handle,
  challenge by washer serial), PBS alerts to the holder, one open challenge per rider per award, no PUBLIC
  execute on `fn_pbs_*`. 029: `fn_my_staff`, `fn_report` checks/de-dupes, `fn_reports` queue +
  `fn_moderator_read_chat` (audited), closing a report needs a note, tester `feedback` table (own + app_admin
  read; `fn_send_feedback` 20/day, `fn_feedback_list`, `fn_review_feedback` → `feedback_update` alert).
  030: event jobs only for riders going (trigger) + `fn_set_event_role` by handle (`event_role` alert).
  031: each kind of event asks for what fits it — settings on `event_type` (start/end/place labels, spot_rules
  hidden/open/none, uses_lot_permission, uses_route, uses_capacity, officials off/optional/shown, jobs incl. corker,
  default house rules, blurb); Charity Ride = "Charity / Memorial Ride"; type-specific fields in `event_type_detail`,
  answers in `event_detail` (write `fn_set_event_details`, read `fn_event_details`, which hides `follows_spot` fields
  until the rider can see the spot); lot-permission badge and public numbers skip kinds without lot permission.
  032: holders fix a logged accomplishment's details (which one, date, town, proof, note) until the first
  vouch — `fn_pbs_edit_award` appends to `pbs.award_edit` (ledgered), `vw_award_status` reads the latest edit,
  `fn_pbs_award` returns `can_edit`. 033: deleting a canceled event (`fn_delete_event`: its hosts, or an app_admin with a
  reason) — soft: `event.deleted_at/deleted_by/delete_reason`, hidden from everyone incl. hosts via
  `private.fn_event_access`, chat closed, its alerts cleared.
  034 admin panel: `staff_action` log (every moderator action and data edit, before/after); `fn_moderate`
  (warn → `moderator_note` alert, suspend/unsuspend — not staff, not yourself — remove_message, take_down_event
  /restore_event, hide_crew/restore_crew; needs a reason; given a report, closes it as actioned); `fn_reports` adds
  author + target_state; `fn_my_status` (why a signed-in rider has no profile — the app's "Account suspended" screen);
  `fn_admin_rider_search` / `fn_admin_rider`, `fn_staff_actions`; `fn_platform_staff_list` / `fn_set_platform_role`
  (by handle; can't drop your own app_admin); spec-driven data editor like Rec'd It's (`fn_admin_spec` is the
  whitelist; `fn_admin_list/_record/_edit/_create/_delete`, keys passed as JSONB of the key columns, dynamic SQL
  only with %I/%L and the spec's own expressions, alias `entity_row`).
  035 finding riders: `rider_privacy.findable` on by default (riders who never chose were switched on with a
  `privacy_update` alert; anyone who'd turned it off — per the audit log — stayed off); `fn_search_riders` matches
  anywhere in a handle or display name (LIKE wildcards escaped), exact handle first. App: one search box on People,
  results open the profile; a profile you can't see yet falls back to `fn_find_rider` (handle, name, picture, Add);
  Welcome has the search box ticked by default.
  036 push notifications (docs/notifications.md): `push_subscription` (devices; only real push-service hosts, 10 per
  rider, a device moves to whoever signs in), `notification_setting` (show_preview **off** by default — lock screen says
  "New message from @x", no chat name or text; dm / event_chat / crew_chat on), trigger `tr_message_push` → one
  `net.http_post` (pg_net) per message to the Worker `/api/push/send` with the Vault secret `push_hook_secret`; never
  blocks a send; skips system notes, muted chats, blocked riders, closed/declined chats; locations never show
  coordinates; `fn_push_test`; `private.fn_push_collect` (pg_cron 5 min) drops gone devices; `push_send` logs counts,
  never text. Worker `worker/push.ts`: RFC 8291 encryption + VAPID with WebCrypto (matches the RFC example). App:
  Me → Notifications, Messages prompt card, `public/push-sw.js` (via workbox importScripts), icon badge, live refresh.
  CI stubs pg_net and Vault in `ci_bootstrap.sql`. Setup needs keys from `scripts/push/new-push-keys.html` in
  Cloudflare (as Secrets) and the hook secret in Vault — not in the repo.
  037: lock-screen previews show linked events as "#event", never the `{{event:…}}` token. Composer: picking an
  event puts "#Title" in the box (a "Links:" chip strip above shows what will become a card; ✕ removes it) and
  `toSendable` swaps names for tokens on send (`lib/tokens.ts`); same-named events get the day added.
  Brave desktop needs "Use Google services for push messaging" — the app says so (docs/notifications.md).
  038 finding crews: `fn_search_orgs(query, type)` — listed active crews (plus your own), never ones that banned you;
  matches name / @slug / home area / bio (wildcards escaped); nothing typed = your home area first, then biggest;
  `friends_in` counts only friends who show that crew on their profile. Trigger `tr_org_member_alerts`:
  `org_join_request` to owners/admins (cleared once handled), `org_join_approved` to the rider, `org_invite` (cleared
  on join/decline). App: People → Crews has search + kind chips, "Crews to check out", Join / Ask to join / Requested
  (cancel) / Invite only; the three alerts on Me.
  Scenario test: 521 checks.
  Branching (2026-11-29): develop / uat / main like Rec'd It; the existing Supabase project and
  lotdaze.recd-it.app are UAT; production comes later (docs/branching.md).
  CI stubs Supabase Storage tables (and pg_net + Vault, 036) in `ci_bootstrap.sql`. CI + deploy pipeline (token needs Database: Read — see README).
- Design: docs/frontend-design.md + mockup canvas. Marker labels chosen; tagged empty states and
  sticker-bombed garage adopted.
- Web app (alpha): `apps/web` — React 19 + TS + Vite + TanStack Query + supabase-js, PWA. Screens:
  sign in (code + link), welcome (handle, 18+, terms, home city), home (near/range feed, inline
  RSVP + house-rules ack), find-events-near, event (hidden/revealed spot, Navigate/Waze, decorum,
  who's going, host updates, view-as preview), host (create event: Private/Limited/Public + spot rules),
  hosting list + manage page (countdown, checklist, invites, updates, cancel, after-event report once
  started — `components/EventReport.tsx`; Hosting flags past events with no report and fades past / canceled cards) + edit, messages + thread (realtime, @/# chips, no forward/copy,
  report/delete, quote within the chat; fills the visible screen above the phone keyboard via visualViewport,
  only the list scrolls; Enter sends / Shift+Enter new line on a computer, Enter = new line on a phone — `lib/composer.ts`), People tab (one search box: friends + riders by handle/name, requests, "you rode with", crews: search + join),
  my QR code + /add/:code, Privacy (circles, guest list, findable, blocked), tap a profile picture to see it bigger
  (`components/PhotoViewer.tsx`), me (profile picture, home city,
  garage bikes + one photo each, PBS count, theme, stats opt-out), route import (manage) + route map/GPX (event),
  rider profile /r/:handle (handle, garage, shown crews; add/message/unfriend/block), crew page /c/:slug
  (join/request/accept invite/leave, roster, admin: approve, invite by handle, roles, remove/ban) + edit
  (type with descriptions in `src/lib/orgTypes.ts`, join rules, listed, open roster, close), Proper BoltStack
  /me/boltstack (start / claim card / move from another account; code, counts, answer moves; staff make
  stacks with claim codes) + public stack page /pbs/:code (vibe-colored washer cards, list number, dates with
  year, tap for details) + washer page /pbs/w/:serial (valid/voided, front/back photos; stampers add the front,
  the holder or a stamper the back) — both work signed out,
  about (credits). Plain CSS with tokens in `src/styles/app.css` (no Tailwind — easier to read).
  All DB calls in `src/lib/api.ts`; types generated by `apps/web/scripts/gen-types.sh`.
  The installed app updates itself (`registerSW` in `main.tsx`): an old cached copy hitting a newer
  database was the cause of a "permission denied for table rider" report after 015.
- Lot permission (022): Me → My spots, spot page (records, sharing, crew hosts, archive), crew spots on
  the crew page, saved-spot picker + "Save this spot" in Host/Edit, Verbal OK badge, alerts on Me.
- Beta build (2026-12-09): PBS earning (log `/me/boltstack/log`, award/share/vouch `/pbs/a/:id`, list
  `/pbs/list`, staff `/pbs/staff`: queue, stamp, challenges, moves, roles; challenge on washer pages);
  report rider/event/crew/message (`components/Report.tsx`), staff panel `/admin` (034: hub → reports with
  in-app actions, riders, action log; app admins: tester feedback, data editor, staff — pages/Admin*.tsx),
  beta feedback form on Me + `/me/feedback`; "I'm here" check-in on the event page, check-ins / jobs /
  officials on Manage (`components/EventHostTools.tsx`), public numbers `/stats`, host track record on
  profiles and crews, crew stats opt-out on CrewEdit, mute in chat, riding styles on Me + profile, admin
  delete on spot pages. A link opened signed out (witness link, event) is remembered through sign-in
  (`App.tsx`, localStorage, 1 hour).
- Address search as you type (docs/address-search.md): `components/AddressSearch.tsx` in Host/Edit, Add a spot
  and spot Edit → Worker `/api/places` (`worker/places.ts`; signed-in only, 1-day cache) → Geoapify (secret
  `GEOAPIFY_KEY`; free 3,000/day, "Powered by Geoapify" link) with Photon as backup. Picking fills the address
  and the pin. Scaling options and costs are in the doc.
- Not built yet in the app: video (links only for now), crew logos.
- Designs: docs/connections.md (built in 015), docs/routes.md (step 1 built in 016; no planner — use
  Kurviger etc.), docs/media.md (phase 1 built in 016; video storage + `media` table later).
- Next: Proper BoltStack — questions 1–7 in docs/boltstack-public.md (permanent address before printing QR
  codes); point the properboltstack.github.io site at `fn_pbs_catalog()` so the list has one home; Storage for permission proof photos + staff "verified" flag (docs/permissions.md "Later"); video later.
- Name: **LotDaze**, adopted 2026-11-29. A web search found no other app, brand, or social account
  using it, and lotdaze.com looked unregistered. Not yet checked in the USPTO trademark database.
