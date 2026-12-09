# Address search as you type

**Status:** built 2026-12-09 (PR "Address search as you type"). Prices checked 2026-12-09 — they change,
so check the providers' pricing pages before switching plans.

When a host types in an address box (Host / Edit event, My spots → Add a spot, a spot's Edit), LotDaze
suggests real addresses and places nearby: type "meijer westn", pick "Meijer — 5121 S Westnedge Ave,
Portage, MI". Picking one fills the address and drops the pin, so Navigate goes to the exact spot. Typing
is still free-form, and "I'm at the spot — pin my location" still works for lots with no address.

## How it works

```
phone ──/api/places?q=…&lat=…&lng=──▶ LotDaze Worker (apps/web/worker/places.ts) ──▶ Geoapify
                                        │  signed-in riders only                     (Photon if Geoapify
                                        │  1-day cache per query + town               fails or no key)
                                        ▼
                               suggestions: name, address, point
```

- **The key stays on the server.** The Geoapify key is a Cloudflare secret; the app never sees it.
- **The service never sees who's typing.** It gets the words and the town (rounded to about 1 km), not
  the rider's IP address or sign-in.
- **Signed-in riders only.** The Worker checks the sign-in with Supabase once, then remembers it until it
  expires, so strangers can't use up the daily allowance.
- **Cheap by design.** No search until 3 characters and a 0.35 s pause in typing; US results only; the
  same query near the same town is answered from Cloudflare's cache for a day.
- **Credit lines.** OpenStreetMap is always credited under the suggestions; "Powered by Geoapify" shows
  while Geoapify answers (the free plan requires it).
- **Nothing extra is stored.** Only what the host picks is saved, in the same address / pin fields as before.

## Set it up (once)

1. Make a free account at [geoapify.com](https://www.geoapify.com/) → create a project → copy its **API key**.
2. Cloudflare dashboard → **Workers & Pages** → **lotdaze** → **Settings** → **Variables and Secrets** →
   **Add** → type **Secret**, name `GEOAPIFY_KEY`, paste the key → **Deploy**
   ([Cloudflare's steps](https://developers.cloudflare.com/workers/configuration/secrets/), checked 2026-12-09).
3. Optional: in Geoapify's project settings, restrict the key to requests from Cloudflare (it's never in the app,
   so this is belt-and-braces).

Without the secret, search still works through Photon (Komoot's free public server). Branch previews
don't get secrets, so previews always use Photon.

**One thing to confirm with Geoapify before launch:** their terms say nothing either way about saving a
picked address in our own database ([terms](https://www.geoapify.com/term-and-conditions)), and free-plan
commercial use in production is allowed "with some limitations". A short email asking "we save the one
address a user picks; is that fine on the free plan?" settles it.

## How far the free plan goes

A host searching for one address makes roughly **3–6 requests** (one per pause in typing; repeats come
from the cache). Call it **5 per address** and **1.5 addresses per event** (the event, sometimes a saved
spot):

| Daily requests | ≈ addresses looked up / day | ≈ events posted / day |
|---|---|---|
| 3,000 (Geoapify free) | 600 | 400 |
| 10,000 | 2,000 | 1,300 |
| 25,000 | 5,000 | 3,300 |
| 50,000 | 10,000 | 6,600 |

For a sense of scale: 400 events posted *every day* is a very busy app. Riders browsing events cost
nothing here — only hosts typing addresses do.

Geoapify's limits are soft: going over now and then is fine; if usage is constantly over, they email
and ask you to upgrade ([pricing](https://geoapify.com/pricing)). There are no surprise overage bills.

## When it outgrows the free plan

| Option | Cost / month | Requests | Saving picked addresses | Notes |
|---|---|---|---|---|
| **Geoapify Free** (now) | $0 | 3,000/day | not addressed — ask | "Powered by Geoapify" link required |
| Geoapify API 10 | $59 | 10,000/day | not addressed — ask | |
| Geoapify API 25 | $109 | 25,000/day | | |
| Geoapify API 50 | $179 | 50,000/day | | |
| Geoapify API 100 | $299 | 100,000/day | | |
| Geoapify API 250 | $609 | 250,000/day | | |
| Geoapify Custom | from $860 | unmetered | | |
| **Stadia Maps Standard** | $80 | 7.5M credits/month (≈ 250,000/day) | allowed | autocomplete v2 = 1 credit per request; overage 2¢ per 1,000 |
| Stadia Maps Starter | $20 | 1M credits/month (≈ 33,000/day) | **not allowed** (temporary use only) | we save the picked address, so this plan doesn't fit |
| Stadia Maps Free | $0 | 200,000 credits/month | not allowed | **no commercial use** |
| LocationIQ Developer | $100 | 25,000/day | | |
| LocationIQ Startup | $200 | 60,000/day | | |
| Self-hosted Photon | server cost | as much as the server handles | yours | see below |

Sources: [Geoapify pricing](https://geoapify.com/pricing), [Stadia Maps pricing](https://stadiamaps.com/pricing/),
[LocationIQ pricing](https://locationiq.com/pricing) (all checked 2026-12-09).

**What I'd do, in order:**

1. **Up to ~400 events a day:** stay on Geoapify Free. $0.
2. **Past that:** switch to **Stadia Maps Standard ($80/month)**. It's cheaper than Geoapify's paid plans
   at any volume above API 25, allows saving picked addresses, and has headroom to about 250,000 requests a
   day. Switching is one function in `worker/places.ts` plus a new secret; nothing in the app changes.
   (Stadia's free plan is fine for testing a switch, but not for production — no commercial use.)
3. **Very large, or if you want no third party at all:** run your own Photon server. Photon's maintainers
   run the whole-planet public server on 64 GB RAM / 6 CPUs and say 32 GB (maybe 16 GB) does for less busy
   installs ([photon issue #523](https://github.com/komoot/photon/issues/523)); a US-only database needs
   less. That's a rented server (roughly tens of dollars a month for that much memory — check current prices,
   this isn't a quote) plus someone keeping it updated. Only worth it at volumes where Stadia's bill would be
   higher than the server and the upkeep.

**Not an option:** OpenStreetMap's own search server (Nominatim) — its usage policy bans search-as-you-type
outright ([policy](https://operations.osmfoundation.org/policies/nominatim/)). Google is left out on purpose.

## Watching usage

Geoapify's dashboard shows requests per day. If it's creeping toward 3,000, check whether it's real use
(lots of events being posted) before paying: the cache and the pause-before-search are already doing most
of what can be done cheaply.
