# Proper BoltStack — the list and washer photos

## The list lives in the database

Since migration 026 (2026-11-30) the database holds the list. It was imported from the Proper BoltStack
site's `data/accomplishments.json`: 7 vibes with their colors and 100 numbered accomplishments.

| Site file (JSON) | Database |
|---|---|
| vibe `key` (e.g. `seat-time`) | `pbs.vibe.code` (`SEAT_TIME`) |
| vibe `name`, `note`, `color`, order in the file | `name`, `description`, `color`, `sort_order` (10, 20, …) |
| `number` | `pbs.accomplishment.number` (permanent) and `code` (`N001`–`N100`) |
| `title` | `name`. A title written "Name: what to do" is split: `name` + `description` |
| `proof` | `evidence_guidance` ("Proof for this one" on the washer page) |
| `capstone` | `is_capstone` |
| `status` | `status` (`active` / `retired`) |
| `series` = `core` | `kind` = `core` |

The site still reads its own JSON file, so until it reads from the database, a change in one place must be
copied to the other. Next step: point the site at `fn_pbs_catalog()`. It's open to everyone, and returns
the number, vibe color and capstone flag. After that the JSON file can go.

## Changing the list

Plain SQL in the Supabase SQL Editor works. For a change you want in the repo's history, put the same
statement in a new migration instead. Either way, every change lands in the ledger.

The database enforces the rules, whichever way the change is made:
- **Numbers are permanent.** Once an accomplishment has a number, it can't change, so it's never reused.
- **Nothing is deleted.** Someone may have that washer. Retire it instead; `DELETE` is refused.
- **Fixing wording is fine.** If the meaning changes after people have earned it, retire it and add a
  new number instead.

Fix the wording:

```sql
UPDATE pbs.accomplishment
SET
    name = 'Highchair'
    , evidence_guidance = 'Witnessed'
    , updated_at = NOW()
WHERE code = 'N023';
```

Add an approved proposal as number 101:

```sql
INSERT INTO pbs.accomplishment
(
    number
    , code
    , vibe_id
    , name
    , evidence_guidance
    , kind
    , sort_order
)
SELECT
    101
    , 'N101'
    , vibe.vibe_id
    , 'Teach someone to change their own oil'
    , 'Witnessed'
    , 'core'
    , 101
FROM pbs.vibe
WHERE vibe.code = 'COMMUNITY';
```

Retire one (it leaves the public list; washers already earned keep working):

```sql
UPDATE pbs.accomplishment
SET
    status = 'retired'
    , updated_at = NOW()
WHERE code = 'N023';
```

Change a vibe's color:

```sql
UPDATE pbs.vibe
SET color = '#1c1c1c'
WHERE code = 'GRIT';
```

See the list as the public sees it:

```sql
SELECT
    number
    , vibe
    , name
    , description
    , evidence_guidance
    , is_capstone
FROM public.fn_pbs_catalog()
ORDER BY
    number;
```

From the app side, PBS admins also have `fn_pbs_upsert_vibe` and `fn_pbs_upsert_accomplishment` (with
`p_number`, `p_color` and `p_capstone`), for an admin screen later.

## Dates and initials on a washer (027)

Each proper keeps both dates the washer stands for. They're often the same day, but not always:

| | Where | Set by |
|---|---|---|
| Accomplishment date | `pbs.award.performed_at` (shown as "Done …") | whoever logs it |
| Stamping date | `pbs.proper.stamped_on` (shown as "Stamped …") | the stamper; `fn_pbs_stamp(..., p_stamped_on)`, default today. It can't be in the future or before the accomplishment |
| Stamper's initials | `pbs.proper.stamper_initials`, 2–3 letters | `fn_pbs_stamp(..., p_initials)`; after the first stamp, it defaults to the initials that stamper used last |

The washer page shows both dates and "by <initials>". Propers stamped before 027 have no initials, and
their stamping date reads as the day they were recorded (rows can't be edited; that's the append-only rule).

```sql
-- Stamp a witnessed award: serial PBS-0043, stamped yesterday, initials LR
SELECT public.fn_pbs_stamp
(
    p_award => '<award id>'
    , p_serial => 'PBS-0043'
    , p_stamped_on => CAST ( '2026-11-29' AS DATE )
    , p_initials => 'LR'
);
```

## Washer photos (Cloudflare R2)

The washer has two sides: the **front** is laser engraved, and the **back** is stamped with a 6-digit
date and 2–3 letter initials. Each washer page has a photo for each side, and both are optional:

| Photo | Who adds it | When |
|---|---|---|
| Front · engraved | stampers and PBS admins | as the washer is made, before it's bought. This is the "original" |
| Back · stamped | stampers and PBS admins, or the holder (signed in to their linked LotDaze account) | after stamping; can be replaced |

**How an upload works:**
1. The phone resizes the photo (1600 px max) and strips location data.
2. It sends the photo to the LotDaze Worker at `/api/washer-photo` (`apps/web/worker/washers.ts`).
3. The Worker asks the database whether this rider may add this photo (`fn_pbs_washer_photo_rights`).
4. It checks that the file really is a JPG, PNG or WebP under 5 MB, and stores it in R2 as
   `<SERIAL>/<kind>-<random id>.<ext>`.
5. It records the photo (`fn_pbs_set_washer_photo`). If the database refuses, the file is deleted again.

Both database calls run with the rider's own sign-in; the Worker holds no database keys. Photos are
public at `/washers/<path>`, the same as the washer page.

**Nothing is thrown away.** Replacing a photo adds a new file and a new row in `pbs.washer_photo`. "Remove"
only hides it; the file and the history stay.

**Space:** R2's free tier is 10 GB. A 1600 px photo is about 200–400 KB, so that's roughly
25,000–50,000 photos.

### One-time setup (Lucas)

The Worker deploy fails until the bucket exists, so do this **before** promoting the PR to `uat`:

1. Cloudflare dashboard → **R2** (in the left sidebar under Storage & databases, or search "R2").
   The first time, Cloudflare may ask you to turn R2 on, and it may want a payment method on file even
   for the free tier.
2. **Create bucket** → name `lotdaze-washers` → location Automatic → create. Leave **public access off**;
   the Worker serves the photos.
3. That's it. `apps/web/wrangler.jsonc` binds the bucket to the Worker as `WASHERS`, for both the live
   site and branch previews.

I couldn't open Cloudflare's dashboard docs to confirm the exact click path, so the menu names may differ
a little.
