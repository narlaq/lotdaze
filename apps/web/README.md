# LotDaze web app (alpha)

React + TypeScript + Vite, installable as a phone app (PWA). It's a thin layer over the database:
every read is a view or RLS-guarded table, every write is an `fn_*` function from
`supabase/migrations`. All of those calls live in one file: **`src/lib/api.ts`**.

## Where things are
| Path | What |
|---|---|
| `src/lib/api.ts` | Every database call (read this first) |
| `src/lib/database.types.ts` | Generated from the migrations — don't edit by hand (`scripts/gen-types.sh`) |
| `src/lib/location.ts` | Device-location rounding + Navigate/Waze links (unit-tested) |
| `src/lib/tokens.ts` | Chat chips: `{{event:<id>}}` and `@handle` (unit-tested) |
| `src/lib/theme.tsx`, `src/lib/near.tsx` | Light/Dark/System; "near" origin + range |
| `src/pages/*` | One file per screen |
| `src/components/*` | Shared bits: RSVP control, city picker, tab bar, street details |
| `src/styles/app.css` | All styles + design tokens (see `docs/frontend-design.md`) |
| `public/fonts` | Self-hosted fonts (no Google) |

## Run it on your computer
```bash
cd apps/web
cp .env.example .env.local      # paste the anon key from Supabase → Project Settings → API
npm install
npm run dev                     # http://localhost:5173
```
Checks: `npx tsc -b` (types), `npm test` (unit tests), `npm run build` (production build).

## After a schema change
Regenerate types so mistakes show up as type errors:
```bash
./scripts/gen-types.sh postgresql://postgres@127.0.0.1:5432/<an-empty-db>
```
