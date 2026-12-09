-- =============================================================================
-- 032_pbs_edit_award.sql — fix a logged accomplishment before anyone vouches for it.
--
-- Awards are append-only (008): nothing in pbs is ever updated in place. So an edit is a new row in
-- pbs.award_edit — a full copy of the details as they should now read — hash-chained into the ledger like
-- everything else. The award "as it stands" is its latest edit, or the logged row if there is none;
-- pbs.vw_award_status (and so every screen and check that reads it) shows that. The original and every
-- edit stay in the record.
--
-- Who and when (fn_pbs_edit_award):
--   * only the stack's owner;
--   * only while nobody has vouched yet — a witness vouches for what's on the page, so once someone has,
--     the details are locked (a mistake after that is a challenge → void, as before);
--   * not while it's stamped, voided or under an open challenge.
-- The same checks as logging apply: an active accomplishment, in its season, not in the future, not one
-- already on the stack, video needs a link, note up to 500 characters.
-- =============================================================================
SET search_path = public, private, extensions;

CREATE TABLE pbs.award_edit
(
    edit_id UUID PRIMARY KEY DEFAULT gen_random_uuid()
    , edit_seq BIGINT GENERATED ALWAYS AS IDENTITY
    , award_id UUID NOT NULL REFERENCES pbs.award (award_id)
    , accomplishment_id SMALLINT NOT NULL REFERENCES pbs.accomplishment (accomplishment_id)
    , performed_at TIMESTAMPTZ NOT NULL
    , event_id UUID REFERENCES public.event (event_id)
    , area TEXT CHECK (LENGTH(area) <= 120)
    , evidence_kind TEXT NOT NULL CHECK (evidence_kind IN ('eyewitness', 'video', 'both'))
    , evidence_url TEXT CHECK (LENGTH(evidence_url) <= 500)
    , note TEXT CHECK (LENGTH(note) <= 500)
    , edited_by UUID NOT NULL REFERENCES public.rider (rider_id)
    , edited_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , CHECK
      (
          evidence_kind = 'eyewitness'
          OR evidence_url IS NOT NULL
      )
);
CREATE INDEX ix_award_edit_award ON pbs.award_edit (award_id, edited_at DESC);
CREATE TRIGGER tr_append_only BEFORE UPDATE OR DELETE ON pbs.award_edit
    FOR EACH ROW EXECUTE FUNCTION pbs.fn_append_only();
CREATE TRIGGER tr_ledger AFTER INSERT ON pbs.award_edit
    FOR EACH ROW EXECUTE FUNCTION pbs.fn_ledger_append('award_id');
ALTER TABLE pbs.award_edit ENABLE ROW LEVEL SECURITY;          -- no policies: reached only through functions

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
    -- 032: the award as it stands now (the latest edit, if any).
    , award.evidence_url
    , award.note
    , award.logged_at
    , award.last_edited_at
FROM
    (
        SELECT
            logged.award_id
            , logged.holder_id
            , COALESCE ( last_edit.accomplishment_id, logged.accomplishment_id ) AS accomplishment_id
            , COALESCE ( last_edit.performed_at, logged.performed_at ) AS performed_at
            , CASE
                WHEN last_edit.edit_id IS NULL THEN logged.event_id
                ELSE last_edit.event_id
              END AS event_id
            , CASE
                WHEN last_edit.edit_id IS NULL THEN logged.area
                ELSE last_edit.area
              END AS area
            , COALESCE ( last_edit.evidence_kind, logged.evidence_kind ) AS evidence_kind
            , CASE
                WHEN last_edit.edit_id IS NULL THEN logged.evidence_url
                ELSE last_edit.evidence_url
              END AS evidence_url
            , CASE
                WHEN last_edit.edit_id IS NULL THEN logged.note
                ELSE last_edit.note
              END AS note
            , logged.logged_at
            , last_edit.edited_at AS last_edited_at
        FROM
            pbs.award logged
            LEFT JOIN LATERAL
            (
                SELECT
                    award_edit.edit_id
                    , award_edit.accomplishment_id
                    , award_edit.performed_at
                    , award_edit.event_id
                    , award_edit.area
                    , award_edit.evidence_kind
                    , award_edit.evidence_url
                    , award_edit.note
                    , award_edit.edited_at
                FROM pbs.award_edit
                WHERE award_edit.award_id = logged.award_id
                ORDER BY
                    award_edit.edited_at DESC
                    , award_edit.edit_seq DESC
                LIMIT 1
            ) last_edit ON TRUE
    ) award
    INNER JOIN pbs.holder ON holder.holder_id = award.holder_id
    INNER JOIN pbs.accomplishment ON accomplishment.accomplishment_id = award.accomplishment_id
    INNER JOIN pbs.vibe ON vibe.vibe_id = accomplishment.vibe_id
    LEFT JOIN pbs.proper ON proper.award_id = award.award_id
    LEFT JOIN pbs.void ON void.award_id = award.award_id;
REVOKE ALL ON pbs.vw_award_status FROM PUBLIC, anon, authenticated;

-- Why an award can't be edited right now (NULL = it can). Ownership is checked by the caller.
CREATE OR REPLACE FUNCTION pbs.fn_award_edit_block
(
    p_award UUID
)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pbs, public, private
AS $$
    SELECT
        CASE
            WHEN award_status.award_id IS NULL THEN 'Award not found'
            WHEN award_status.stage = 'voided' THEN 'This one is voided'
            WHEN award_status.stage = 'proper' THEN 'It''s already stamped'
            WHEN award_status.witness_count > 0 THEN 'Someone already vouched for it, so the details are locked'
            WHEN EXISTS
            (
                SELECT 1
                FROM pbs.challenge
                WHERE
                    challenge.award_id = award_status.award_id
                    AND challenge.status = 'open'
            )
                THEN 'It''s being challenged'
          END
    FROM
        (
            SELECT p_award AS award_id
        ) asked
        LEFT JOIN pbs.vw_award_status award_status ON award_status.award_id = asked.award_id;
$$;
REVOKE EXECUTE ON FUNCTION pbs.fn_award_edit_block(UUID) FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.fn_pbs_edit_award
(
    p_award UUID
    , p_accomplishment_code TEXT
    , p_performed_at TIMESTAMPTZ
    , p_evidence_kind TEXT DEFAULT 'eyewitness'
    , p_evidence_url TEXT DEFAULT NULL
    , p_area TEXT DEFAULT NULL
    , p_note TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    v_me     UUID := fn_require_me();
    v_now    RECORD;
    v_ac     pbs.accomplishment;
    v_block  TEXT;
    v_url    TEXT := NULLIF ( BTRIM(p_evidence_url), '' );
    v_area   TEXT := NULLIF ( BTRIM(p_area), '' );
    v_note   TEXT := NULLIF ( BTRIM(p_note), '' );
    v_link   TEXT;                    -- the link as saved: none for eyewitness-only proof
BEGIN
    SELECT *
    INTO v_now
    FROM pbs.vw_award_status
    WHERE vw_award_status.award_id = p_award;
    IF NOT FOUND
        OR v_now.holder_id IS DISTINCT FROM pbs.fn_holder_of(v_me)
    THEN
        RAISE EXCEPTION 'Only the stack''s owner can edit this' USING ERRCODE = '42501';
    END IF;
    v_block := pbs.fn_award_edit_block(p_award);
    IF v_block IS NOT NULL THEN
        RAISE EXCEPTION '%', v_block;
    END IF;

    SELECT *
    INTO v_ac
    FROM pbs.accomplishment
    WHERE accomplishment.code = UPPER(BTRIM(p_accomplishment_code));
    IF NOT FOUND
        OR v_ac.status <> 'active'
    THEN
        RAISE EXCEPTION 'Unknown accomplishment';
    END IF;
    IF p_performed_at > NOW() + INTERVAL '1 hour' THEN
        RAISE EXCEPTION 'That is in the future';
    END IF;
    IF
    (
        v_ac.available_from IS NOT NULL
        AND CAST ( p_performed_at AS DATE ) < v_ac.available_from
    )
    OR
    (
        v_ac.available_until IS NOT NULL
        AND CAST ( p_performed_at AS DATE ) > v_ac.available_until
    )
    THEN
        RAISE EXCEPTION '% was only available % to %', v_ac.name, v_ac.available_from, v_ac.available_until;
    END IF;
    IF EXISTS
    (
        SELECT 1
        FROM pbs.vw_award_status other_award
        WHERE
            other_award.holder_id = v_now.holder_id
            AND other_award.accomplishment_code = v_ac.code
            AND other_award.stage <> 'voided'
            AND other_award.award_id <> p_award
    )
    THEN
        RAISE EXCEPTION '% is already on this stack', v_ac.name;
    END IF;
    IF p_evidence_kind NOT IN ('eyewitness', 'video', 'both') THEN
        RAISE EXCEPTION 'Proof is eyewitness, video or both';
    END IF;
    IF p_evidence_kind <> 'eyewitness'
        AND v_url IS NULL
    THEN
        RAISE EXCEPTION 'Video proof needs a link';
    END IF;
    IF LENGTH(v_note) > 500 THEN
        RAISE EXCEPTION 'The note is too long (500 characters max)';
    END IF;
    v_link := CASE
        WHEN p_evidence_kind = 'eyewitness' THEN NULL
        ELSE v_url
    END;

    -- Nothing changed: nothing to record.
    IF v_now.accomplishment_code = v_ac.code
        AND v_now.performed_at = p_performed_at
        AND v_now.evidence_kind = p_evidence_kind
        AND v_now.evidence_url IS NOT DISTINCT FROM v_link
        AND v_now.area IS NOT DISTINCT FROM v_area
        AND v_now.note IS NOT DISTINCT FROM v_note
    THEN
        RETURN;
    END IF;

    INSERT INTO pbs.award_edit
    (
        award_id
        , accomplishment_id
        , performed_at
        , event_id
        , area
        , evidence_kind
        , evidence_url
        , note
        , edited_by
    )
    VALUES
    (
        p_award
        , v_ac.accomplishment_id
        , p_performed_at
        , v_now.event_id
        , v_area
        , p_evidence_kind
        , v_link
        , v_note
        , v_me
    );
END $$;

-- The award page gets can_edit (and when it was last edited); it now reads the evidence link and note
-- as they stand, from the view.
DROP FUNCTION public.fn_pbs_award(UUID);
CREATE OR REPLACE FUNCTION public.fn_pbs_award
(
    p_award UUID
)
RETURNS TABLE
(
    award_id UUID
    , holder_code TEXT
    , holder_name TEXT
    , accomplishment_number SMALLINT
    , accomplishment_code TEXT
    , accomplishment TEXT
    , accomplishment_description TEXT
    , evidence_guidance TEXT
    , vibe TEXT
    , vibe_color TEXT
    , is_capstone BOOLEAN
    , performed_on DATE
    , area TEXT
    , evidence_kind TEXT
    , evidence_url TEXT
    , note TEXT
    , logged_at TIMESTAMPTZ
    , stage TEXT
    , witness_count BIGINT
    , witnesses_required SMALLINT
    , serial TEXT
    , stamped_on DATE
    , is_mine BOOLEAN
    , i_am_staff BOOLEAN
    , i_witnessed BOOLEAN
    , witness_block TEXT
    , open_challenges BIGINT
    , witnesses JSONB
    , can_edit BOOLEAN
    , last_edited_at TIMESTAMPTZ
    , performed_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
    WITH me AS
    (
        SELECT
            fn_require_me() AS rider_id
            , pbs.fn_holder_of(fn_require_me()) AS holder_id
            , pbs.fn_has_role(fn_require_me(), 'stamper') AS is_staff
    )
    SELECT
        award_status.award_id
        , award_status.holder_code
        , award_status.holder_name
        , award_status.accomplishment_number
        , award_status.accomplishment_code
        , award_status.accomplishment
        , award_status.accomplishment_description
        , award_status.evidence_guidance
        , award_status.vibe
        , award_status.vibe_color
        , award_status.is_capstone
        , award_status.performed_on
        , award_status.area
        , award_status.evidence_kind
        , award_status.evidence_url
        , CASE
            WHEN me.holder_id = award_status.holder_id
                OR me.is_staff
                THEN award_status.note
          END AS note
        , award_status.logged_at
        , award_status.stage
        , award_status.witness_count
        , award_status.witnesses_required
        , award_status.serial
        , award_status.stamped_on
        , COALESCE ( me.holder_id = award_status.holder_id, FALSE ) AS is_mine
        , me.is_staff AS i_am_staff
        , EXISTS
          (
              SELECT 1
              FROM pbs.award_witness
              WHERE
                  award_witness.award_id = award_status.award_id
                  AND award_witness.witness_holder_id = me.holder_id
          ) AS i_witnessed
        -- Why I can't witness it (NULL = I can).
        , CASE
            WHEN award_status.stage = 'voided' THEN 'voided'
            WHEN me.holder_id IS NULL THEN 'no_stack'
            WHEN me.holder_id = award_status.holder_id THEN 'own'
            WHEN EXISTS
            (
                SELECT 1
                FROM pbs.award_witness
                WHERE
                    award_witness.award_id = award_status.award_id
                    AND award_witness.witness_holder_id = me.holder_id
            )
                THEN 'already'
          END AS witness_block
        ,
        (
            SELECT COUNT(*)
            FROM pbs.challenge
            WHERE
                challenge.award_id = award_status.award_id
                AND challenge.status = 'open'
        ) AS open_challenges
        , COALESCE
          (
              (
                  SELECT JSONB_AGG
                  (
                      JSONB_BUILD_OBJECT
                      (
                          'name', witness.display_name
                          , 'code', witness.public_code
                          , 'via', award_witness.entered_via
                          , 'at', award_witness.attested_at
                          , 'statement'
                          , CASE
                              WHEN me.holder_id = award_status.holder_id
                                  OR me.is_staff
                                  OR me.holder_id = award_witness.witness_holder_id
                                  THEN award_witness.statement
                            END
                      )
                      ORDER BY award_witness.attested_at
                  )
                  FROM
                      pbs.award_witness
                      INNER JOIN pbs.holder witness ON witness.holder_id = award_witness.witness_holder_id
                  WHERE award_witness.award_id = award_status.award_id
              )
              , CAST ( '[]' AS JSONB )
          ) AS witnesses
        , COALESCE ( me.holder_id = award_status.holder_id, FALSE )
            AND pbs.fn_award_edit_block(award_status.award_id) IS NULL AS can_edit
        , award_status.last_edited_at
        , award_status.performed_at
    FROM
        pbs.vw_award_status award_status
        CROSS JOIN me
    WHERE award_status.award_id = p_award;
$$;

REVOKE EXECUTE ON FUNCTION public.fn_pbs_edit_award(UUID, TEXT, TIMESTAMPTZ, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_pbs_award(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_pbs_edit_award(UUID, TEXT, TIMESTAMPTZ, TEXT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_pbs_award(UUID) TO authenticated;
