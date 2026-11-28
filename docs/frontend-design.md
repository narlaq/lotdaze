# LotDaze — Front-End Design

Working identity: **"asphalt and paint" — with a spray can.** Same bones as Rec'd It (hairlines,
12px cards, one-tap RSVP, bottom tabs) retuned to a parking lot: asphalt neutrals, line-paint
yellow, street-sign semantics, then roughed up with graffiti — tagged titles, slapped stickers,
spray underlines with drips, tape, concrete grain. **Rule: the street lives in the chrome
(titles, labels, badges, accents); everything you have to *read* — times, places, messages,
buttons' meaning — stays in plain system type.** Relaxed, not illegible.

Mockups (light row + dark row, clickable): **LotDaze — UI Mockups** design canvas
(https://claude.ai/artifact/5VY7UsQSmjtRmmFekbVuJj). Source of truth for tokens is this file.

## Tokens

| Token | Light ("daylight lot") | Dark ("night lot") | Use |
|---|---|---|---|
| `--ground` | `#F3F2EE` concrete | `#121314` asphalt | page background |
| `--surface` | `#FFFFFF` | `#1B1D1F` | cards, bars, sheets |
| `--raised` | `#ECEBE6` | `#25282B` | chips, neutral badges, placeholders |
| `--ink` | `#1B1C1E` | `#ECECE8` | primary text; also the "dark plate" fill |
| `--soft` | `#5D6066` | `#9B9EA3` | secondary text, labels |
| `--line` | `#DEDDD7` | `#2C2F33` | hairlines |
| `--paint` | `#F2C230` | `#F5C842` | brand: primary buttons, dashes, active-tab bar. **Always a fill with `--paint-ink` text, never yellow text on light.** |
| `--paint-ink` | `#1B1C1E` | `#121314` | text on paint |
| `--paint-soft` / `--paint-text` | `#FBF1CC` / `#6F5400` | `#3A321A` / `#F5C842` | "maybe", cautions |
| `--go` / `--go-soft` | `#1E6B45` / `#E1EFE7` | `#4CC38A` / `#173326` | going, confirmed, permission on file (highway-sign green) |
| `--stop` / `--stop-soft` | `#B3261E` / `#F7E2E0` | `#F07167` / `#3A1F1E` | out, destructive, report, unread badge (stop-sign red) |
| `--onfill` | `#FFFFFF` | `#121314` | text on go/stop fills |

RSVP = traffic semantics: **Going** go-green ✓ · **Maybe** paint-yellow – · **Out** stop-red ✕
(color *and* glyph, never color alone).

**Type (three voices):**
- **Tag** — *Sedgwick Ave Display* (SIL OFL 1.1): screen titles, the wordmark, rider handles on
  profiles. 34–64px, weight 400, rotated −1.5° to −4°. Never for body copy, times or places.
- **Marker** — *Permanent Marker* (Apache-2.0): section labels ("Who's going", "Garage"), the date
  headers, the primary button label. 15–26px.
- **Body** — system-ui stack: everything else.
- *Decided:* **marker** labels, not stencil. The stencil font (Saira Stencil One, OFL) is kept only
  for stickers (garage sticker-bomb). 17/14/13; times `tabular-nums`.
- Fonts are self-hosted from `public/fonts/*.woff2` (pulled from the open-source Fontsource npm
  packages) — no Google Fonts requests.

**Signature details (only these):**
- **Spray underline** — a paint-yellow stroke with a soft overspray halo and one or two drips,
  under screen titles and the wordmark (inline SVG).
- **Stickers** — event-type plates and small tags (HOST, 18+) are "slapped on": surface-colored
  outline, small drop shadow, rotated 2–6°, alternating direction. Inner border kept so they still
  read as street-sign plates (Lot day = paint · Ride out = go-green · Wrench/other = ink).
- **Tape + dashed border = locked/pending** (hidden spot, spot drop not revealed yet).
- **Concrete grain** — two offset speckle layers at 5–8% on the page background (`--grain`).
- Paint ring on the profile avatar.
Tokens added: `--grain` (`rgba(27,28,30,.075)` / `rgba(255,255,255,.055)`) and `--tape`
(`rgba(242,194,48,.62)` / `rgba(245,200,66,.42)`).

## Adopted extras
- **Tagged empty states:** a faint, rotated tag ("no lot days yet") + spray arrow pointing at two
  plain, clear actions. The explanation line stays in body type.
- **Sticker-bombed garage:** tiles knocked 1–2° crooked, 1–2 stickers each (crew, PBS, club).

## Location
- **Home filter row:** a "near" chip (opens the picker) + 10 / 25 / 50 / 100 mi segmented control.
  Cards show distance in whole miles ("· 4 mi"), measured to the town.
- **Picker screen:** Use my location · Home city · Somewhere else (city search) + range up to 250 mi.
- **Device location in the app:** `navigator.geolocation.getCurrentPosition` *only on tap*,
  `enableHighAccuracy: false`; round to 2 decimals before calling `fn_events_near(lat, lng, miles)`;
  never write it anywhere. Denied permission → fall back to home city, no nagging.
- **Navigate (revealed spots only):**
  - iOS: `https://maps.apple.com/?daddr=<lat>,<lng>` (opens Apple Maps)
  - Android: `geo:<lat>,<lng>?q=<lat>,<lng>(<place name>)` (opens the rider's default nav app)
  - Waze button: `https://waze.com/ul?ll=<lat>,<lng>&navigate=yes`
- **Hosts setting a spot:** pin-drop on an OpenStreetMap-based map (no Google).
- **Attribution:** show "Place data © GeoNames (geonames.org), CC BY 4.0" on the About screen.

## Theme switching
- Light / Dark / **System** (default: follow the phone) in Me → Appearance.
- Quick sun/moon toggle in the Home header. Choice stored per device.
- Implementation: CSS custom properties on `:root[data-theme]`, same pattern as Rec'd It.

## Messaging rules the UI enforces
- Entity tokens in the composer: `@` riders, `#` events and crews → render as chips that deep-link
  (`/riders/:handle`, `/events/:id`, `/crews/:slug`); event chips carry inline RSVP.
- **No forward, share or copy** in the message menu — only Reply, React, Report (and Delete on your
  own). Screenshots can't be blocked by any app; the privacy strip sets the expectation instead.
- Privacy strip on every event chat: who can read it, "no forwarding", and when it disappears.
- Host spot drops show as a locked dashed card until the location's reveal time.

## Screens in the mockups
Sign in (6-digit code + link fallback, 18+ note) · Home (week, near/range filter, inline RSVP,
decorum badges) · Event (hidden spot; revealed spot with Navigate/Waze) · Event chat ·
Me (garage photos/videos — optional, Proper BoltStack stack, appearance, stats opt-out) ·
Find events near (picker) · extras: tagged empty state, sticker-bombed garage.
