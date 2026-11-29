# Ride routes — OpenStreetMap, GeoJSON, and a route planner

Status: **Step 1 built** (migration 016, 2026-11-29). Lucas: "not sure we'll ever go beyond import and
open in maps — why reinvent the wheel." So Steps 2–3 below are parked.

What's built:
- `event_route` (one per event): GeoJSON line, distance, point count, name, source. Readable only under
  the **spot rule** (`fn_can_see_location`). Written by `fn_set_event_route` (checks shape, ≤5000 points,
  computes distance) / `fn_remove_event_route`; adding/changing posts an event update.
- Host: Manage page → Ride route → import `.gpx` / `.kml` / `.geojson` (parsed on the phone with
  `@tmcw/togeojson`, timestamps/elevation dropped, thinned to ≤3000 points), preview, save/replace/remove.
- Riders: map on the event page + **Download GPX** + **To the start**. `route_url` (a link) still works.
- Map: MapLibre GL + **OpenFreeMap** tiles (no key, no cookies) instead of self-hosted Protomaps for now.
  The tile server sees the viewed area; switching to Protomaps on R2 later = change the style URL in
  `RouteMap.tsx`. If tiles fail, the line still draws on a plain background.

## The basics

- **OpenStreetMap (OSM)** is the map *data* — roads, names, turn restrictions — free under the ODbL
  license. Anything we show built on it must credit "© OpenStreetMap contributors".
- **openstreetmap.org's Directions** is a demo of three routing engines (OSRM, GraphHopper,
  Valhalla) running on OSM data. Since 2025 it has a "Download route as GeoJSON" link under the
  directions.
- **GeoJSON** is a plain JSON format for shapes. A route is a `LineString`: a list of points.
  Watch out: points are `[longitude, latitude]` — the reverse of how people usually say them.
  ```json
  { "type": "Feature",
    "properties": { "name": "Sunday loop" },
    "geometry": { "type": "LineString",
                  "coordinates": [[-85.587, 42.291], [-85.601, 42.302], [-85.587, 42.291]] } }
  ```
  A loop is just a line whose first and last points are the same.
- **GPX** is the older XML format GPS units and nav apps speak (Garmin, TomTom, most phone apps).
  Riders will mostly have GPX. Converting GPX ↔ GeoJSON is easy (`@tmcw/togeojson` in the browser).

## Where riders already plan loops (all OSM-based)

| Tool | Loops (round trips) | Motorcycle-aware | Export |
|---|---|---|---|
| **Kurviger** (web + app) | Yes — "Generate round trip" with distance, direction, curviness | Yes — built for it: prefers curvy roads, avoids highways/cities | GPX (many device flavors) |
| GraphHopper Maps | Yes (round-trip algorithm) | Has a motorcycle profile | GPX |
| openrouteservice maps | Yes (experimental) | No (car profile) | GeoJSON, GPX |
| openstreetmap.org | No (A→B only) | No | GeoJSON |

Kurviger is the one to point riders at for planning loops. It's purpose-built, and it's very hard
for us to beat.

## Can we build a planner into the app?

Yes, in steps. Each step is useful on its own.

### Step 1 — Import a route to show it (recommended next; small)
- Host taps **Add route** on a ride out and picks a `.gpx`, `.geojson` or `.kml` file exported
  from Kurviger, GraphHopper, openrouteservice, openstreetmap.org, etc.
- The phone converts it to GeoJSON, removes timestamps (recorded tracks carry when and how fast you
  rode), thins out the points, and works out the distance.
- Stored in a new `event_route` table (GeoJSON, distance, source app) that follows **the same
  spot rules as the spot**. A route starts at the meet spot, so whoever can see the route can see
  the spot. One rule decides both (`fn_event_access`).
- Riders see the line on a map and get **Download GPX** to load into their own nav app (Kurviger,
  Garmin, etc.). Turn-by-turn stays in the apps that already do it well.
- Map display: **MapLibre GL** (open source) with **Protomaps** tiles. The tiles are one big
  file hosted on Cloudflare R2, which we already use. No Google, no per-view billing. We should
  not use tile.openstreetmap.org in the app: the OSM Foundation's tile policy forbids heavy use by
  apps.

### Step 2 — Generate loops in the app (medium)
- "Make me a loop: ~60 mi from the spot" → call **openrouteservice** (free API key, has a
  round-trip option) from a Supabase Edge Function so the key stays secret. Host can hit
  **Another one** (new random seed), then save it as in Step 1.
- Limits: the free plan caps requests per day and round trips at **100 km (~62 mi)**. It only has
  a car profile, so it doesn't seek out curvy roads the way Kurviger does.
- Alternative: GraphHopper's hosted API (has motorcycle + round trip) — paid beyond a trial.

### Step 3 — Run our own routing engine (large; only if the app takes off)
- Self-host GraphHopper or Valhalla (both open source; both have motorcycle profiles) on OSM data
  for the US. That means a server with a lot of memory and keeping the map data current. It's
  real ops work and a monthly bill. Not worth it until Step 2's limits actually hurt.

## Recommendation
Do **Step 1** soon, since it covers most of the value. Ride-out hosts already plan in Kurviger. Point them
there with a short how-to on the Add route screen ("Plan your loop in Kurviger → Export → GPX →
upload here"), and let LotDaze handle what Kurviger doesn't: who gets to see the route, and when.
Revisit Step 2 after riders have used Step 1.

## Sources
- OSM Directions GeoJSON export: openstreetmap-website PR #5694 (2025), MIME fix PR #6519 (Nov 2025)
- OSM tile usage policy: https://operations.osmfoundation.org/policies/tiles/
- GraphHopper round trip: https://docs.graphhopper.com/openapi/routing
- openrouteservice limits: https://openrouteservice.org/restrictions/ and https://openrouteservice.org/plans/
- Kurviger: https://docs.kurviger.com/web/getting_started
- Protomaps on Cloudflare: https://docs.protomaps.com/deploy/cloudflare
- togeojson: https://github.com/placemark/togeojson
