# LotDaze — working notes for Claude

Meet-up coordination app for stunt riders and bike life (lot days, ride outs, shows, hang outs).
**Read `docs/concept.md` first** — the why (a proving ground that stunt riding done right gets
accepted, like skateboarding did), the four pillars, and the Proper BoltStack partnership.
"LotDaze" is a placeholder name. Owner: Lucas (narlaq). Sister project: narlaq/Rec-d-It — same
architecture and conventions; borrow from it freely (e.g. its messaging design for event chat).

## Ground rules
- **SQL-first.** Postgres on Supabase. Business rules live in the database (RLS + `fn_*` functions);
  the front end is a thin client. Lucas works mainly in SQL — explain front-end pieces plainly.
- **Schema changes = new migration file** in `supabase/migrations/` (timestamp-prefixed, never edit
  one that has been deployed). Never change the schema directly in the Supabase dashboard.
- **Deploys go through GitHub Actions** (`.github/workflows/database.yml`): tests on every push/PR,
  `supabase db push --remote` from main after tests pass.
- **Every new rule gets an assertion** in `supabase/tests/scenario_test.sql` (`pg_temp.expect`).
- Keep all project context in this repo (this file + README) so any Claude session can pick it up.

## Conventions (match Rec'd It)
- UUID PKs; `fn_touch_updated_at` + `fn_audit_row('<pk>')` triggers on consequential tables.
- Enums for system states; lookup tables (`event_type`, `riding_style`) for vocabulary users extend.
- Workflow functions: `SECURITY DEFINER SET search_path = public`, caller resolved with
  `fn_require_me()` from `auth.uid()` — never accept "act as rider X" from the client.
- RLS on every table, policies `TO authenticated` only. Policy helpers are SECURITY DEFINER to avoid
  policy recursion (org ↔ org_member recursed once — use `fn_member_status` / `fn_org_is_listed`).
- Views use `security_invoker = true` so the caller's RLS applies.
- **Explicit grants, every time.** This Supabase project (created after 2026-05-30) does NOT
  auto-grant anon/authenticated on new tables/views/functions in `public`. Every new object the app
  uses needs its GRANT in the same migration (pattern: `012_api_grants.sql`). CI mirrors these strict
  defaults (`ci_bootstrap.sql`), so a missing grant fails the scenario test. Never grant tables to anon.
- Known follow-up: RLS helper functions (fn_are_friends, fn_org_role, …) need EXECUTE for
  `authenticated` because policies call them, which also makes them callable as RPCs. Moving them to
  a non-exposed schema would close that.

## Privacy is a core feature, not a nice-to-have
Street stunting is illegal in most places; broadcasting meet locations draws attention.
Defaults: events `friends` visibility; exact spot in `event_location` with its own rule
(reveal time, optional RSVP-required); blocks hide everything both ways; profiles store handles and
city-level area only — no legal names, emails, phones, addresses. Keep it that way.

## Proper BoltStack (schema `pbs`) — handle with care
- It is the **source of truth** for accomplishments. `pbs` is not exposed through the API; everything
  goes through `public.fn_pbs_*`. Never grant API roles access to `pbs` tables.
- Append-only: awards, witnesses, propers, voids, ledger refuse UPDATE/DELETE. Corrections happen by
  challenge -> void, never by editing.
- Every pbs insert/update is hash-chained in `pbs.ledger`. `fn_pbs_verify_ledger()` must stay `ok`.
- Witness and stamper are different functions and must differ from the holder.
- First PBS admin is granted by hand once: `INSERT INTO pbs.staff (rider_id, role) ... 'pbs_admin'`.

## Tunable rules
All live in `app_setting` (app) and `pbs.setting` (Proper BoltStack) — table in docs/concept.md.
Change them with an UPDATE in a new migration.

## Running tests locally
```bash
psql -v ON_ERROR_STOP=1 -f supabase/tests/ci_bootstrap.sql     # fresh, empty database
for f in supabase/migrations/*.sql; do psql -v ON_ERROR_STOP=1 -f "$f"; done
psql -v ON_ERROR_STOP=1 -f supabase/tests/scenario_test.sql    # ends with ALL SCENARIO CHECKS PASSED
```

## Status (2026-11-28)
- Done: 001–005 core (riders, connections, orgs, events, hidden locations, RSVP/waitlist, RLS);
  006 decorum (18+, lot permission, officials coordination, house-rules ack, after-event report);
  007 messaging (event/crew/DM, message requests, staged deletion, reports, moderator review);
  008 Proper BoltStack (catalog, holders, links, awards, witnesses, propers, challenges, migrations,
  hash-chained ledger, public verification); 009 proving-ground stats with opt-out;
  010/011 near-me search (town-center area points, never the spot; device location rounded, never
  stored) + US places seed (GeoNames CC BY 4.0 — attribution required in the app).
  Scenario test: 120 checks. 012 adds explicit API grants. CI + deploy pipeline (token needs Database: Read — see README).
- Design: docs/frontend-design.md + mockup canvas. Marker labels chosen; tagged empty states and
  sticker-bombed garage adopted.
- Web app (alpha): `apps/web` — React 19 + TS + Vite + TanStack Query + supabase-js, PWA. Screens:
  sign in (code + link), welcome (handle, 18+, terms, home city), home (near/range feed, inline
  RSVP + house-rules ack), find-events-near, event (hidden/revealed spot, Navigate/Waze, decorum,
  who's going), host (create event), messages + thread (realtime, @/# chips, no forward/copy,
  report/delete), crews (list/create), me (home city, garage bikes, PBS count, theme, stats opt-out),
  about (credits). Plain CSS with tokens in `src/styles/app.css` (no Tailwind — easier to read).
  All DB calls in `src/lib/api.ts`; types generated by `apps/web/scripts/gen-types.sh`.
- Not built yet in the app: garage photos/video (needs Storage buckets + policies), saved spots +
  lot permission records UI, officials coordination UI, after-event report UI, invites, friends
  search/requests UI, crew pages/join flow, PBS logging/witness/stamp screens, notifications/push.
- Next: import the real PBS catalog (100 accomplishments, vibes) from the Proper BoltStack site's
  data file; decide which PBS partials show publicly; Supabase Storage buckets for garage media, permission docs
  and evidence video.
- Name candidates: PullUp (favorite), Kickstand, RollCall, Twelve O'Clock, Clutch, Rev'd Up,
  Wheelie Down?, LotDaze. Availability (App Store, domains, trademark) not yet checked.
