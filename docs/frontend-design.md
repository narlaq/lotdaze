# LotDaze — Front-End Design

Working identity: **"asphalt and paint."** Same bones as Rec'd It (hairlines over shadows, system
type, uppercase micro-labels, 12px cards, one-tap RSVP, bottom tabs) retuned to a parking lot:
asphalt neutrals, line-paint yellow, and street-sign semantics. A nod, not a costume — no fake
road textures, no cones, no skid marks.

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

**Type:** system-ui stack, zero font payload (no Google Fonts). Weights do the hierarchy:
26/22/17/14/13. Micro-labels 11px/800, +0.12em, uppercase — reads like stencilled lot paint.
Times use `tabular-nums`.

**Signature details (only these):**
- **Dashed lane line** — short yellow dashes under the screen title / wordmark.
- **Sign plates** for event types — small rounded rect with an inner border:
  Lot day = paint plate · Ride out = go-green plate · Wrench/other = ink plate.
- **Dashed border = locked/pending** (hidden spot, spot drop not revealed yet).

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
Sign in (6-digit code + link fallback, 18+ note) · Home (week, inline RSVP, decorum badges) ·
Event (hidden spot, permission + house rules, roster with bikes, chat button) · Event chat ·
Me (garage photos/videos — optional, Proper BoltStack stack, appearance, stats opt-out).
