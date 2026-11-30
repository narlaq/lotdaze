-- =============================================================================
-- 027_pbs_stamp_dates.sql — the stamping date and the stamper's initials on each proper.
--
-- A washer is laser engraved on the front and stamped on the back with a 6-digit date and the
-- stamper's 2-3 letter initials. The record now keeps both dates the washer stands for:
--   * the accomplishment date — award.performed_at (since 008), shown as performed_on;
--   * the stamping date — pbs.proper.stamped_on (new). Often the same day, not always.
--     fn_pbs_stamp takes it (default: today); it can't be in the future or before the accomplishment.
--   * pbs.proper.stamper_initials (new): fn_pbs_stamp takes them, defaulting to the ones the stamper
--     used last time. Shown on the public washer page (Lucas, 2026-11-30: who stamped it can be public).
-- Propers stamped before this keep their row as it was (append-only); their stamping date reads as the
-- day they were recorded, and they have no initials.
-- Dates are worked out in Michigan time (America/Detroit) for now.
-- =============================================================================
SET search_path = public, private, extensions;

ALTER TABLE pbs.proper
    ADD COLUMN stamped_on DATE
    , ADD COLUMN stamper_initials TEXT CHECK (stamper_initials ~ '^[A-Z]{2,3}$');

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
    , accomplishment.is_capstone
    , CAST ( award.performed_at AT TIME ZONE 'America/Detroit' AS DATE ) AS performed_on
    , COALESCE ( proper.stamped_on, CAST ( proper.stamped_at AT TIME ZONE 'America/Detroit' AS DATE ) ) AS stamped_on
    , proper.stamper_initials
FROM
    pbs.award
    INNER JOIN pbs.holder ON holder.holder_id = award.holder_id
    INNER JOIN pbs.accomplishment ON accomplishment.accomplishment_id = award.accomplishment_id
    INNER JOIN pbs.vibe ON vibe.vibe_id = accomplishment.vibe_id
    LEFT JOIN pbs.proper ON proper.award_id = award.award_id
    LEFT JOIN pbs.void ON void.award_id = award.award_id;
REVOKE ALL ON pbs.vw_award_status FROM PUBLIC, anon, authenticated;

DROP FUNCTION public.fn_pbs_stamp(UUID, TEXT, TEXT);
CREATE OR REPLACE FUNCTION public.fn_pbs_stamp
(
    p_award UUID
    , p_serial TEXT
    , p_material TEXT DEFAULT 'steel'
    , p_stamped_on DATE DEFAULT NULL
    , p_initials TEXT DEFAULT NULL
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    me           UUID := fn_require_me();
    s            RECORD;
    v_today      DATE := CAST ( NOW() AT TIME ZONE 'America/Detroit' AS DATE );
    v_stamped_on DATE := COALESCE ( p_stamped_on, CAST ( NOW() AT TIME ZONE 'America/Detroit' AS DATE ) );
    v_initials   TEXT := UPPER(NULLIF ( BTRIM(p_initials), '' ));
BEGIN
    IF NOT pbs.fn_has_role(me, 'stamper') THEN
        RAISE EXCEPTION 'Stampers only' USING ERRCODE = '42501';
    END IF;
    SELECT *
    INTO s
    FROM pbs.vw_award_status
    WHERE award_id = p_award;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Award not found';
    END IF;
    IF s.holder_id = pbs.fn_holder_of(me) THEN
        RAISE EXCEPTION 'You cannot stamp your own proper';
    END IF;
    IF s.stage = 'proper' THEN
        RAISE EXCEPTION 'Already stamped (serial %)', s.serial;
    END IF;
    IF s.stage = 'voided' THEN
        RAISE EXCEPTION 'This award was voided';
    END IF;
    IF s.stage = 'logged' THEN
        RAISE EXCEPTION 'Needs % witness(es) before stamping; has %', s.witnesses_required, s.witness_count;
    END IF;
    -- The back of the washer: the stamping date (6 digits) and the stamper's initials (2-3 letters).
    -- Initials default to the ones this stamper used last time.
    IF v_stamped_on > v_today THEN
        RAISE EXCEPTION 'The stamping date can''t be in the future';
    END IF;
    IF v_stamped_on < s.performed_on THEN
        RAISE EXCEPTION 'The stamping date can''t be before the accomplishment (%)', s.performed_on;
    END IF;
    IF v_initials IS NULL THEN
        SELECT proper.stamper_initials
        INTO v_initials
        FROM pbs.proper
        WHERE
            proper.stamper_id = me
            AND proper.stamper_initials IS NOT NULL
        ORDER BY
            proper.stamped_at DESC
        LIMIT 1;
    END IF;
    IF v_initials IS NULL THEN
        RAISE EXCEPTION 'Give the initials you stamp (2-3 letters)';
    END IF;
    IF v_initials !~ '^[A-Z]{2,3}$' THEN
        RAISE EXCEPTION 'Initials are 2-3 letters';
    END IF;
    INSERT INTO pbs.proper
    (
        award_id
        , serial
        , stamper_id
        , material
        , stamped_on
        , stamper_initials
    )
    VALUES
    (
        p_award
        , UPPER(BTRIM(p_serial))
        , me
        , p_material
        , v_stamped_on
        , v_initials
    );
    RETURN UPPER(BTRIM(p_serial));
END $$;
REVOKE EXECUTE ON FUNCTION public.fn_pbs_stamp(UUID, TEXT, TEXT, DATE, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_pbs_stamp(UUID, TEXT, TEXT, DATE, TEXT) TO authenticated;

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
    , is_capstone BOOLEAN
    , performed_on DATE
    , stamped_on DATE
    , stamper_initials TEXT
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
        , award_status.is_capstone
        , award_status.performed_on
        , award_status.stamped_on
        , award_status.stamper_initials
    FROM pbs.vw_award_status award_status
    WHERE
        award_status.holder_code = UPPER(BTRIM(p_holder_code))
        AND award_status.stage = 'proper'
    ORDER BY
        award_status.stamped_on
        , award_status.stamped_at;
$$;

DROP FUNCTION public.fn_pbs_washer(TEXT);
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
    , is_capstone BOOLEAN
    , performed_on DATE
    , stamped_on DATE
    , stamper_initials TEXT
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
        , award_status.is_capstone
        , award_status.performed_on
        , award_status.stamped_on
        , award_status.stamper_initials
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
