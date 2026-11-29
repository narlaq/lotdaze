# Media — profile pics, garage, proofs: upload or link

Status: **Phase 1 built** (migration 016, 2026-11-29). Lucas's decisions: option A (Supabase Storage)
for images; videos are links only; profile + garage are images only, **one photo per bike**; Proper
BoltStack proofs use links (`evidence_url`) for now; video storage later.

How Phase 1 actually landed (simpler than the `media` table below — that table arrives with video):
- `rider.avatar_url` and `bike.photo_url` hold a **storage path** (`<rider_id>/<uuid>.webp`), not a URL;
  a trigger refuses any path that isn't the owner's own upload.
- Bucket `avatars` (public, 2 MB, webp/jpeg) — handle + picture are visible to all signed-in riders anyway.
- Bucket `garage` (private, 5 MB) — readable only by riders the owner's profile circle allows
  (`private.fn_can_see_garage_photo`), via 1-hour signed links.
- Uploads only into your own folder (storage policies `lotdaze_photos_*`).
- Phone resizes (avatar 512 px square, bike 1600 px) and re-encodes to WebP/JPEG → GPS/EXIF gone (`apps/web/src/lib/images.ts`).

Prices checked 2026-11-29 and listed under Sources; re-check before buying anything.

## What we need
- **Kinds of media:** profile picture · crew logo · garage photos and short clips per bike · event
  cover · Proper BoltStack proof clips (evidence) · later maybe chat photos.
- **Two sources for any of them:** an **upload** we host, or a **link** to something hosted
  elsewhere (Instagram, TikTok, YouTube, Vimeo, Streamable, a plain image URL).
- **Same privacy rules as everything else.** A garage photo follows the owner's privacy setting.
  An event cover follows the event. A proof follows PBS rules.

## Privacy and safety rules (apply to every option)
1. **Strip location data before anything is stored.** Phone photos and videos usually carry GPS
   coordinates in their metadata (EXIF). For this scene, a photo taken at the lot is a pin on the
   spot. Photos get resized and re-encoded on the phone before upload, which drops the metadata.
   Videos get re-encoded by the video service (or stripped by us if we keep raw files).
2. **Private by default, served through short-lived links.** Files sit in private storage. The app
   asks the database for a link, the database checks the same access rules it already uses, and
   hands back a URL that expires in minutes. Copying the link into a group chat stops working
   quickly.
3. **Links to other sites load only when tapped.** An Instagram/TikTok/YouTube embed lets that
   company see who's looking. Show a card (provider + title) and load their player only on tap.
4. **Proofs must not be able to change after a witness stamps them.** Uploaded proof clips get
   a fingerprint (SHA-256) recorded in the PBS ledger. A linked proof is allowed as *supporting*
   material, but a link can be edited or deleted by whoever owns it. So the stamp is tied to the
   uploaded clip (or the stamper's own review), never to a link alone.
5. **Moderation hooks from day one:** media can be reported (extends the existing `report`
   table). Removed media is hidden immediately and deleted after review. Cloudflare's free CSAM
   Scanning Tool covers anything served through our Cloudflare domain.
6. **Chat photos (if added later) follow chat deletion:** purged with the chat at 30 days.

## One `media` table, whatever the storage (SQL-first)
Store *what* the media is and *where it lives* separately, so the hosting choice can change later
without touching the rest of the app:

| column | meaning |
|---|---|
| `media_id` | uuid |
| `owner_rider_id` / `owner_org_id` | who controls it |
| `attached_to`, `attached_id` | `rider_avatar`, `org_logo`, `bike`, `event_cover`, `pbs_award` + the row it belongs to |
| `source` | `upload` or `link` |
| `kind` | `image` or `video` |
| `provider` | uploads: `supabase` / `r2` / `stream` / `bunny`. Links: `instagram` / `tiktok` / `youtube` / `vimeo` / `streamable` / `web` |
| `storage_key` | uploads: the path inside the bucket. **Never a full URL**, so we can move hosts |
| `url`, `embed_meta` | links: the URL and cached oEmbed info (title, author) |
| `sha256`, `bytes`, `width`, `height`, `duration_s` | facts about the file |
| `status` | `pending` → `ready` · `reported` · `removed` |
| `created_at` | |

Access is one function again: `private.fn_can_see_media(media, rider)` decides by `attached_to`
(owner's privacy circle, event rule, PBS rule), and RLS plus link-signing both use it.

## Hosting options

### Images
| Option | How it works | Good | Watch out |
|---|---|---|---|
| **A. Supabase Storage** | Buckets in the same Supabase project; access rules are SQL policies on `storage.objects` | Everything in one place; rules written in SQL like the rest of the app | Free plan: 1 GB total, 50 MB max file. Pro ($25/mo): 100 GB storage + 250 GB egress included, then pay per GB. Egress is shared with database/API traffic |
| **B. Cloudflare R2** | Bucket on the Cloudflare account we already use; a small Worker hands out signed links after the database says yes | Very cheap, **no egress fees**, sits behind the same Cloudflare domain (CSAM scanning applies) | One more piece (the Worker) outside the database |
| C. Cloudflare Images | Hosted image service with resizing built in | Variants handled for you | Per-image pricing. Overkill once we resize on the phone |

### Video
| Option | How it works | Good | Watch out |
|---|---|---|---|
| **Links only** | Riders post to IG/TikTok/etc. and paste the link | $0, nothing to build for hosting | Not good enough for proof evidence. Embeds track viewers (click-to-load fixes that) |
| **D. Cloudflare Stream** | Upload → Cloudflare re-encodes → plays anywhere, signed links supported | Same vendor as hosting; encoding included; simple per-minute pricing | Storage is **prepaid per 1,000 minutes and adds up** as clips accumulate |
| **E. Bunny Stream** | Same idea, priced per GB | Cheapest per GB to store and deliver; free encoding and player | Another vendor/account; $1/mo minimum |
| F. Raw files in R2 | Store the phone's file as-is | Cheapest | iPhone HEVC `.mov` won't play on many Android/Windows browsers; GPS stays in the file unless we strip it ourselves; full-size downloads |

## What it costs (estimates)
Assumptions, per rider: avatar + ~6 garage photos after on-phone resizing ≈ **2.6 MB stored**. About
300 image loads a month at ~150 KB ≈ **45 MB viewed/month**. About 0.4 short clips a month (~30 s)
≈ **0.2 min of video added/month**, each clip watched ~10× ≈ **2 min delivered/month**. Real usage
will differ. Use these numbers to compare options, not to budget exactly.

| | 500 riders | 5,000 riders | 50,000 riders |
|---|---|---|---|
| Photos stored / viewed per month | 1.3 GB / 22 GB | 13 GB / 225 GB | 130 GB / 2.25 TB |
| **Images on Supabase** (on top of Pro $25) | $0 (Free plan's 1 GB is too small → needs Pro) | ~$0, but uses most of the 250 GB egress shared with the app | ~$1 storage + ~$60–180 egress |
| **Images on R2** | $0 (free tier) | ~$0–1 | ~$2–4 |
| Video added / delivered per month | 100 min / 1,000 min | 1,000 / 10,000 min | 10,000 / 100,000 min |
| **Cloudflare Stream** | ~$5–10 storage + ~$1 delivery | $5/mo rising ~$5 every month (≈$60 after a year) + ~$10 | $50/mo rising ~$50 every month (≈$600 after a year) + ~$100 |
| **Bunny Stream** | $1 minimum | ~$1–8 storage (rising) + ~$4 | ~$6/mo rising ~$6 every month (≈$75 after a year) + ~$40 |
| **Links only** | $0 | $0 | $0 |

Takeaways:
- **Images are cheap anywhere.** R2 stays near zero at any size because it charges nothing to view.
- **Video is where the money goes**, and the main cost driver is how much video is kept, not how
  many riders there are. Limits fix most of it:
  - Garage clips: ≤30 s, 3 per bike.
  - Proof clips: ≤60 s.
  - Clips are deleted when the bike or account goes.
  - Proof clips move to cheaper "infrequent access" storage after 90 days (R2: $0.01/GB-month).
- Supabase Pro ($25/mo) is likely needed at launch anyway: free projects pause after a week with no activity.

## Recommended path
**Phase 1 — profile + garage photos, links for video (cost ≈ $0 extra)**
- `media` table + `fn_can_see_media` + upload/link UI on Me and garage.
- Images: resized to 1600 px WebP on the phone (strips GPS), stored in **Supabase Storage** with
  SQL policies. This keeps the rules in SQL while the amount is small.
- Video: links only, click-to-load cards (Instagram, TikTok, Vimeo, Streamable, YouTube).

**Phase 2 — when PBS proof clips launch (~$5–20/mo early on)**
- Proof clips upload to **Cloudflare Stream** (signed links, re-encoded, fingerprint recorded in the
  ledger). Garage clips can use it too, with the limits above.
- Move image files to **R2** when Supabase storage or egress gets near the Pro quota. Because
  `media` stores keys, not URLs, this is just copying files plus a Worker.

**Phase 3 — at scale**
- Proof clips to infrequent-access storage after 90 days. Compare Stream with Bunny Stream on the
  real bill; switching only changes `provider` + `storage_key` rows.

## Decisions for Lucas
1. Start Phase 1 on Supabase Storage (SQL policies) or go straight to R2 (cheapest long-term, one
   small Worker)?
2. Do proof clips **have to** be uploaded to count for a stamp, with links as supporting material only?
   Recommended yes.
3. Video limits: 30 s garage clips (3 per bike), 60 s proofs. OK?
4. Allow YouTube links? It's Google, but many riders post there. It would be click-to-load only.

## Sources
- Supabase pricing (storage, egress, image transformations, free plan limits): https://supabase.com/pricing,
  https://supabase.com/docs/guides/platform/manage-your-usage/egress
- Cloudflare R2 pricing: https://developers.cloudflare.com/r2/pricing/
- Cloudflare Stream pricing: https://developers.cloudflare.com/stream/pricing/
- Bunny Stream / Storage pricing: https://bunny.net/pricing/stream/, https://bunny.net/pricing/storage/
- Meta tokenless oEmbed (June 2026): https://developers.facebook.com/blog/post/2026/06/15/tokenless-access-to-meta-oembed-apis/
- TikTok oEmbed: https://developers.tiktok.com/doc/embed-videos
- Cloudflare CSAM Scanning Tool: https://developers.cloudflare.com/cache/reference/csam-scanning/
