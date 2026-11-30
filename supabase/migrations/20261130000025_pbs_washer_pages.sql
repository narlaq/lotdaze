-- =============================================================================
-- 025_pbs_washer_pages.sql — washer (serial) pages, list numbers, vibe colors, washer photos.
--
--   * pbs.accomplishment.number: the permanent number from the Proper BoltStack list (#1–#100…).
--     Set once, never changed or reused. pbs.vibe.color: the vibe's color (#rrggbb).
--     fn_pbs_upsert_vibe / fn_pbs_upsert_accomplishment take them as new last arguments.
--   * pbs.washer_photo: optional photos of a washer — 'engraved' (clean, before it's bought) and
--     'stamped' (after). Append-only and in the ledger like the rest of pbs; the newest row of each
--     kind is the one shown, and a row with no path removes the photo. Photos live in a future public
--     Storage bucket `washers` at <SERIAL>/<kind>-<id>.<ext>; until that bucket exists, nothing
--     uploads and the pages show empty photo slots.
--   * fn_pbs_holder_stack returns more for the stack page (number, vibe color, details, photo).
--   * fn_pbs_washer(serial): everything the public washer page shows. Open to everyone.
-- =============================================================================
SET search_path = public, private, extensions;

ALTER TABLE pbs.accomplishment ADD COLUMN number SMALLINT UNIQUE CHECK (number > 0);
ALTER TABLE pbs.vibe ADD COLUMN color TEXT CHECK (color ~ '^#[0-9a-f]{6}$');

DROP FUNCTION public.fn_pbs_upsert_vibe(TEXT, TEXT, TEXT, SMALLINT);
CREATE OR REPLACE FUNCTION public.fn_pbs_upsert_vibe
(
    p_code TEXT
    , p_name TEXT
    , p_description TEXT DEFAULT NULL
    , p_sort SMALLINT DEFAULT 100
    , p_color TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
BEGIN
    IF NOT pbs.fn_has_role(fn_require_me(), 'pbs_admin') THEN
        RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501';
    END IF;
    INSERT INTO pbs.vibe
    (
        code
        , name
        , description
        , sort_order
        , color
    )
    VALUES
    (
        UPPER(p_code)
        , p_name
        , p_description
        , p_sort
        , LOWER(p_color)
    )
    ON CONFLICT (code) DO UPDATE
    SET
        name = EXCLUDED.name
        , description = EXCLUDED.description
        , sort_order = EXCLUDED.sort_order
        , color = COALESCE ( EXCLUDED.color, vibe.color );
END $$;

DROP FUNCTION public.fn_pbs_upsert_accomplishment(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, DATE, DATE, SMALLINT, TEXT, SMALLINT, TEXT);
CREATE OR REPLACE FUNCTION public.fn_pbs_upsert_accomplishment
(
    p_code TEXT
    , p_vibe_code TEXT
    , p_name TEXT
    , p_description TEXT DEFAULT NULL
    , p_kind TEXT DEFAULT 'core'
    , p_season_label TEXT DEFAULT NULL
    , p_available_from DATE DEFAULT NULL
    , p_available_until DATE DEFAULT NULL
    , p_min_witnesses SMALLINT DEFAULT NULL
    , p_evidence_guidance TEXT DEFAULT 'Eye witness or video'
    , p_sort SMALLINT DEFAULT 100
    , p_status TEXT DEFAULT 'active'
    , p_number SMALLINT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    v_vibe SMALLINT;
BEGIN
    IF NOT pbs.fn_has_role(fn_require_me(), 'pbs_admin') THEN
        RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501';
    END IF;
    SELECT vibe_id
    INTO v_vibe
    FROM pbs.vibe
    WHERE code = UPPER(p_vibe_code);
    IF v_vibe IS NULL THEN
        RAISE EXCEPTION 'Unknown vibe %', p_vibe_code;
    END IF;
    -- List numbers are permanent: set once, never changed or reused.
    IF p_number IS NOT NULL
        AND EXISTS
        (
            SELECT 1
            FROM pbs.accomplishment
            WHERE
                code = UPPER(p_code)
                AND number IS NOT NULL
                AND number <> p_number
        )
    THEN
        RAISE EXCEPTION 'List numbers are permanent (% already has one)', UPPER(p_code);
    END IF;
    INSERT INTO pbs.accomplishment
    (
        code
        , vibe_id
        , name
        , description
        , kind
        , season_label
        , available_from
        , available_until
        , min_witnesses
        , evidence_guidance
        , sort_order
        , status
        , number
    )
    VALUES
    (
        UPPER(p_code)
        , v_vibe
        , p_name
        , p_description
        , p_kind
        , p_season_label
        , p_available_from
        , p_available_until
        , p_min_witnesses
        , p_evidence_guidance
        , p_sort
        , p_status
        , p_number
    )
    ON CONFLICT (code) DO UPDATE
    SET
        vibe_id = EXCLUDED.vibe_id
        , name = EXCLUDED.name
        , description = EXCLUDED.description
        , kind = EXCLUDED.kind
        , season_label = EXCLUDED.season_label
        , available_from = EXCLUDED.available_from
        , available_until = EXCLUDED.available_until
        , min_witnesses = EXCLUDED.min_witnesses
        , evidence_guidance = EXCLUDED.evidence_guidance
        , sort_order = EXCLUDED.sort_order
        , status = EXCLUDED.status
        , number = COALESCE ( accomplishment.number, EXCLUDED.number )
        , updated_at = NOW();
END $$;

REVOKE EXECUTE ON FUNCTION
    public.fn_pbs_upsert_vibe(TEXT, TEXT, TEXT, SMALLINT, TEXT)
    , public.fn_pbs_upsert_accomplishment(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, DATE, DATE, SMALLINT, TEXT, SMALLINT, TEXT, SMALLINT)
FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION
    public.fn_pbs_upsert_vibe(TEXT, TEXT, TEXT, SMALLINT, TEXT)
    , public.fn_pbs_upsert_accomplishment(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, DATE, DATE, SMALLINT, TEXT, SMALLINT, TEXT, SMALLINT)
TO authenticated;

-- -----------------------------------------------------------------------------
-- The status view gains the list number, vibe color and the accomplishment's details (new columns
-- go on the end, so everything that reads it keeps working).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW pbs.vw_award_status AS
SELECT
    award.award_id
    , award.holder_id
    , holder.public_code AS holder_code
    , holder.display_name AS holder_name
    , accomplishment.code AS accomplishment_code
    , accomplishment.name AS accomplishment
    , vibe.code AS vibe_code
    , vibe.name AS vibe
    , accomplishment.kind
    , accomplishment.season_label
    , award.performed_at
    , award.event_id
    , award.area
    , award.evidence_kind
    ,
    (
        SELECT COUNT(*)
        FROM pbs.award_witness
        WHERE award_witness.award_id = award.award_id
    ) AS witness_count
    , COALESCE ( accomplishment.min_witnesses, CAST ( pbs.fn_setting('default_min_witnesses') #>> '{}' AS SMALLINT ) ) AS witnesses_required
    , proper.serial
    , proper.stamped_at
    , proper.stamper_id
    , void.voided_at
    , CASE
        WHEN void.award_id IS NOT NULL THEN 'voided'
        WHEN proper.award_id IS NOT NULL THEN 'proper'
        WHEN
        (
            SELECT COUNT(*)
            FROM pbs.award_witness
            WHERE award_witness.award_id = award.award_id
        ) >= COALESCE ( accomplishment.min_witnesses, CAST ( pbs.fn_setting('default_min_witnesses') #>> '{}' AS SMALLINT ) )
            THEN 'witnessed'
        ELSE 'logged'
      END AS stage
    , accomplishment.number AS accomplishment_number
    , vibe.color AS vibe_color
    , accomplishment.description AS accomplishment_description
    , accomplishment.evidence_guidance
    , proper.material
FROM
    pbs.award
    INNER JOIN pbs.holder ON holder.holder_id = award.holder_id
    INNER JOIN pbs.accomplishment ON accomplishment.accomplishment_id = award.accomplishment_id
    INNER JOIN pbs.vibe ON vibe.vibe_id = accomplishment.vibe_id
    LEFT JOIN pbs.proper ON proper.award_id = award.award_id
    LEFT JOIN pbs.void ON void.award_id = award.award_id;
REVOKE ALL ON pbs.vw_award_status FROM PUBLIC, anon, authenticated;

-- -----------------------------------------------------------------------------
-- Washer photos
-- -----------------------------------------------------------------------------
CREATE TABLE pbs.washer_photo
(
    washer_photo_id     UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , serial            TEXT NOT NULL REFERENCES pbs.proper (serial)
    , kind              TEXT NOT NULL CHECK (kind IN ('engraved', 'stamped'))
    , storage_path      TEXT CHECK (LENGTH(storage_path) <= 200)        -- NULL = photo removed
    , added_by          UUID NOT NULL REFERENCES public.rider
    , added_at          TIMESTAMPTZ NOT NULL DEFAULT CLOCK_TIMESTAMP()
);
CREATE INDEX ix_washer_photo_serial ON pbs.washer_photo (serial, kind, added_at DESC);
CREATE TRIGGER tr_append_only BEFORE UPDATE OR DELETE ON pbs.washer_photo
    FOR EACH ROW EXECUTE FUNCTION pbs.fn_append_only();
CREATE TRIGGER tr_ledger AFTER INSERT ON pbs.washer_photo
    FOR EACH ROW EXECUTE FUNCTION pbs.fn_ledger_append('washer_photo_id');
ALTER TABLE pbs.washer_photo ENABLE ROW LEVEL SECURITY;          -- no policies: reached only through functions
REVOKE ALL ON pbs.washer_photo FROM PUBLIC, anon, authenticated;

-- The photo shown for a washer: the newest row of that kind (NULL if none, or removed).
CREATE OR REPLACE FUNCTION pbs.fn_washer_photo
(
    p_serial TEXT
    , p_kind TEXT
)
RETURNS TABLE
(
    storage_path TEXT
    , added_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
    SELECT
        washer_photo.storage_path
        , washer_photo.added_at
    FROM pbs.washer_photo
    WHERE
        washer_photo.serial = p_serial
        AND washer_photo.kind = p_kind
    ORDER BY
        washer_photo.added_at DESC
    LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION pbs.fn_washer_photo(TEXT, TEXT) FROM PUBLIC, anon, authenticated;

-- Set (or, with no path, remove) a washer's photo.
--   engraved: stampers and PBS admins (the washer as engraved, before it's bought)
--   stamped : stampers and PBS admins, or the holder (through their linked LotDaze account)
-- Voided washers take no new photos. Every change stays on file (append-only, in the ledger).
CREATE OR REPLACE FUNCTION public.fn_pbs_set_washer_photo
(
    p_serial TEXT
    , p_kind TEXT
    , p_path TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    me       UUID := fn_require_me();
    v_serial TEXT := UPPER(BTRIM(p_serial));
    w        pbs.vw_award_status;
BEGIN
    SELECT *
    INTO w
    FROM pbs.vw_award_status
    WHERE serial = v_serial;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Washer not found';
    END IF;
    IF w.stage = 'voided' THEN
        RAISE EXCEPTION 'This washer was voided';
    END IF;
    IF p_kind NOT IN ('engraved', 'stamped') THEN
        RAISE EXCEPTION 'Photo kind is engraved or stamped';
    END IF;
    IF NOT pbs.fn_has_role(me, 'stamper')
        AND
        (
            p_kind = 'engraved'
            OR pbs.fn_rider_of(w.holder_id) IS DISTINCT FROM me
        )
    THEN
        RAISE EXCEPTION 'Only stampers (or the holder, for the stamped photo) can change this photo' USING ERRCODE = '42501';
    END IF;
    IF p_path IS NOT NULL
        AND p_path !~ ('^' || v_serial || '/' || p_kind || '-[a-z0-9-]{6,40}\.(jpg|jpeg|png|webp)$')
    THEN
        RAISE EXCEPTION 'Photo path must be %/%-<id>.<jpg|png|webp>', v_serial, p_kind;
    END IF;
    INSERT INTO pbs.washer_photo
    (
        serial
        , kind
        , storage_path
        , added_by
    )
    VALUES
    (
        v_serial
        , p_kind
        , p_path
        , me
    );
END $$;
REVOKE EXECUTE ON FUNCTION public.fn_pbs_set_washer_photo(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_pbs_set_washer_photo(TEXT, TEXT, TEXT) TO authenticated;

-- -----------------------------------------------------------------------------
-- Public reads
-- -----------------------------------------------------------------------------

-- A holder's stamped washers, for the stack page. Signed out works.
DROP FUNCTION public.fn_pbs_holder_stack(TEXT);
CREATE OR REPLACE FUNCTION public.fn_pbs_holder_stack
(
    p_holder_code TEXT
)
RETURNS TABLE
(
    holder_name TEXT
    , accomplishment_code TEXT
    , accomplishment TEXT
    , vibe TEXT
    , serial TEXT
    , stamped_at TIMESTAMPTZ
    , accomplishment_number SMALLINT
    , accomplishment_description TEXT
    , evidence_guidance TEXT
    , vibe_code TEXT
    , vibe_color TEXT
    , performed_at TIMESTAMPTZ
    , area TEXT
    , witness_count BIGINT
    , photo_path TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
    SELECT
        award_status.holder_name
        , award_status.accomplishment_code
        , award_status.accomplishment
        , award_status.vibe
        , award_status.serial
        , award_status.stamped_at
        , award_status.accomplishment_number
        , award_status.accomplishment_description
        , award_status.evidence_guidance
        , award_status.vibe_code
        , award_status.vibe_color
        , award_status.performed_at
        , award_status.area
        , award_status.witness_count
        , COALESCE
          (
              (SELECT storage_path FROM pbs.fn_washer_photo(award_status.serial, 'stamped'))
              , (SELECT storage_path FROM pbs.fn_washer_photo(award_status.serial, 'engraved'))
          ) AS photo_path
    FROM pbs.vw_award_status award_status
    WHERE
        award_status.holder_code = UPPER(BTRIM(p_holder_code))
        AND award_status.stage = 'proper'
    ORDER BY
        award_status.stamped_at;
$$;

-- Everything the washer page shows, valid or voided. Signed out works. No stamper name (that would
-- show who is staff).
CREATE OR REPLACE FUNCTION public.fn_pbs_washer
(
    p_serial TEXT
)
RETURNS TABLE
(
    serial TEXT
    , status TEXT
    , accomplishment_number SMALLINT
    , accomplishment_code TEXT
    , accomplishment TEXT
    , accomplishment_description TEXT
    , evidence_guidance TEXT
    , vibe_code TEXT
    , vibe TEXT
    , vibe_color TEXT
    , holder_code TEXT
    , holder_name TEXT
    , performed_at TIMESTAMPTZ
    , area TEXT
    , witness_count BIGINT
    , material TEXT
    , stamped_at TIMESTAMPTZ
    , voided_at TIMESTAMPTZ
    , engraved_photo_path TEXT
    , engraved_photo_at TIMESTAMPTZ
    , stamped_photo_path TEXT
    , stamped_photo_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
    SELECT
        award_status.serial
        , CASE
            WHEN award_status.stage = 'voided' THEN 'voided'
            ELSE 'valid'
          END AS status
        , award_status.accomplishment_number
        , award_status.accomplishment_code
        , award_status.accomplishment
        , award_status.accomplishment_description
        , award_status.evidence_guidance
        , award_status.vibe_code
        , award_status.vibe
        , award_status.vibe_color
        , award_status.holder_code
        , award_status.holder_name
        , award_status.performed_at
        , award_status.area
        , award_status.witness_count
        , award_status.material
        , award_status.stamped_at
        , award_status.voided_at
        , engraved.storage_path AS engraved_photo_path
        , engraved.added_at AS engraved_photo_at
        , stamped.storage_path AS stamped_photo_path
        , stamped.added_at AS stamped_photo_at
    FROM
        pbs.vw_award_status award_status
        LEFT JOIN LATERAL pbs.fn_washer_photo(award_status.serial, 'engraved') engraved ON TRUE
        LEFT JOIN LATERAL pbs.fn_washer_photo(award_status.serial, 'stamped') stamped ON TRUE
    WHERE award_status.serial = UPPER(BTRIM(p_serial));
$$;

REVOKE EXECUTE ON FUNCTION
    public.fn_pbs_holder_stack(TEXT)
    , public.fn_pbs_washer(TEXT)
FROM PUBLIC;
GRANT EXECUTE ON FUNCTION
    public.fn_pbs_holder_stack(TEXT)
    , public.fn_pbs_washer(TEXT)
TO anon, authenticated;
