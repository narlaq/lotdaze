-- =============================================================================
-- 028_pbs_earning_screens.sql — what the app's earning and staff screens read.
--
-- Everything that changes the record already exists (008/019/025-027): log, witness, staff-recorded
-- witness, stamp, challenge, rule, decide a move, grant a role. This adds the reads those screens
-- need, plus a few guard rails:
--   * fn_pbs_award(id)          — one award: what it is, its stage, its witnesses, whether *I* can
--                                 witness it. The award id is the share link a holder sends a witness
--                                 (/pbs/a/<id>); any signed-in rider with the link can open it.
--                                 Witness statements and the note show only to the holder and staff.
--   * fn_pbs_my_awards()        — now also returns the list number, vibe color, dates, area and
--                                 whether it's challenged/voided (the "My accomplishments" list).
--   * fn_pbs_stamp_queue()      — stampers: every award that isn't stamped or voided yet.
--   * fn_pbs_stamp_defaults()   — stampers: the next free PBS-#### serial, your last initials, today.
--   * fn_pbs_challenges()       — PBS admins: challenges to rule on (and past rulings).
--   * fn_pbs_moves_to_decide()  — PBS admins: account moves waiting on an admin (old account lost).
--   * fn_pbs_staff_list() / fn_pbs_set_role(handle, role, grant) — PBS admins: who's staff; grant or
--                                 revoke by handle. You can't remove your own admin role.
--   * fn_pbs_challenge_washer(serial, …) — challenge from the public washer page by serial.
-- Alerts (Me page): the holder hears when someone witnesses, when it's stamped, when it's challenged,
-- and how a challenge was ruled; whoever raised a challenge hears the ruling too.
-- Guard rails: one open challenge per rider per award; a voided award can't be challenged again;
-- execute on the PBS functions is no longer granted to PUBLIC (only to the API roles that need it).
-- =============================================================================
SET search_path = public, private, extensions;

-- -----------------------------------------------------------------------------
-- Challenges: one open challenge per rider per award; nothing to challenge once voided.
-- -----------------------------------------------------------------------------
CREATE UNIQUE INDEX ux_challenge_open_per_rider
    ON pbs.challenge (award_id, raised_by)
    WHERE status = 'open';

CREATE OR REPLACE FUNCTION public.fn_pbs_challenge
(
    p_award UUID
    , p_reason TEXT
    , p_evidence_url TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    v_me     UUID := fn_require_me();
    v_stage  TEXT;
    v_reason TEXT := NULLIF ( BTRIM(p_reason), '' );
    v_id     UUID;
BEGIN
    SELECT award_status.stage
    INTO v_stage
    FROM pbs.vw_award_status award_status
    WHERE award_status.award_id = p_award;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Award not found';
    END IF;
    IF v_stage = 'voided' THEN
        RAISE EXCEPTION 'This one is already voided';
    END IF;
    IF v_reason IS NULL
        OR LENGTH(v_reason) < 10
    THEN
        RAISE EXCEPTION 'Say what''s wrong (10 characters or more)';
    END IF;
    IF EXISTS
    (
        SELECT 1
        FROM pbs.challenge
        WHERE
            challenge.award_id = p_award
            AND challenge.raised_by = v_me
            AND challenge.status = 'open'
    )
    THEN
        RAISE EXCEPTION 'You already have an open challenge on this one';
    END IF;
    INSERT INTO pbs.challenge
    (
        award_id
        , raised_by
        , reason
        , evidence_url
    )
    VALUES
    (
        p_award
        , v_me
        , v_reason
        , NULLIF ( BTRIM(p_evidence_url), '' )
    )
    RETURNING challenge_id
    INTO v_id;
    RETURN v_id;
END $$;

CREATE OR REPLACE FUNCTION public.fn_pbs_challenge_washer
(
    p_serial TEXT
    , p_reason TEXT
    , p_evidence_url TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    v_award UUID;
BEGIN
    PERFORM fn_require_me();
    SELECT proper.award_id
    INTO v_award
    FROM pbs.proper
    WHERE proper.serial = UPPER(BTRIM(p_serial));
    IF v_award IS NULL THEN
        RAISE EXCEPTION 'No washer with that serial';
    END IF;
    RETURN fn_pbs_challenge(v_award, p_reason, p_evidence_url);
END $$;

-- -----------------------------------------------------------------------------
-- One award, for the share link. Statements and the note: holder and staff only.
-- -----------------------------------------------------------------------------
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
        , award.evidence_url
        , CASE
            WHEN me.holder_id = award_status.holder_id
                OR me.is_staff
                THEN award.note
          END AS note
        , award.logged_at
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
    FROM
        pbs.vw_award_status award_status
        INNER JOIN pbs.award ON award.award_id = award_status.award_id
        CROSS JOIN me
    WHERE award_status.award_id = p_award;
$$;

-- -----------------------------------------------------------------------------
-- My accomplishments, with what the list needs to look like the stack.
-- -----------------------------------------------------------------------------
DROP FUNCTION public.fn_pbs_my_awards();
CREATE OR REPLACE FUNCTION public.fn_pbs_my_awards()
RETURNS TABLE
(
    award_id UUID
    , accomplishment_code TEXT
    , accomplishment TEXT
    , vibe TEXT
    , stage TEXT
    , witness_count BIGINT
    , witnesses_required SMALLINT
    , serial TEXT
    , performed_at TIMESTAMPTZ
    , accomplishment_number SMALLINT
    , vibe_color TEXT
    , is_capstone BOOLEAN
    , performed_on DATE
    , area TEXT
    , stamped_on DATE
    , open_challenges BIGINT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
    SELECT
        award_status.award_id
        , award_status.accomplishment_code
        , award_status.accomplishment
        , award_status.vibe
        , award_status.stage
        , award_status.witness_count
        , award_status.witnesses_required
        , award_status.serial
        , award_status.performed_at
        , award_status.accomplishment_number
        , award_status.vibe_color
        , award_status.is_capstone
        , award_status.performed_on
        , award_status.area
        , award_status.stamped_on
        ,
        (
            SELECT COUNT(*)
            FROM pbs.challenge
            WHERE
                challenge.award_id = award_status.award_id
                AND challenge.status = 'open'
        ) AS open_challenges
    FROM pbs.vw_award_status award_status
    WHERE award_status.holder_id = pbs.fn_holder_of(fn_require_me())
    ORDER BY
        award_status.performed_at DESC;
$$;

-- -----------------------------------------------------------------------------
-- Stamper queue and stamping defaults.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_pbs_stamp_queue()
RETURNS TABLE
(
    award_id UUID
    , holder_code TEXT
    , holder_name TEXT
    , accomplishment_number SMALLINT
    , accomplishment TEXT
    , vibe TEXT
    , vibe_color TEXT
    , performed_on DATE
    , area TEXT
    , evidence_kind TEXT
    , witness_count BIGINT
    , witnesses_required SMALLINT
    , stage TEXT
    , logged_at TIMESTAMPTZ
    , is_mine BOOLEAN
    , open_challenges BIGINT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    v_me UUID := fn_require_me();
BEGIN
    IF NOT pbs.fn_has_role(v_me, 'stamper') THEN
        RAISE EXCEPTION 'Stampers only' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT
        award_status.award_id
        , award_status.holder_code
        , award_status.holder_name
        , award_status.accomplishment_number
        , award_status.accomplishment
        , award_status.vibe
        , award_status.vibe_color
        , award_status.performed_on
        , award_status.area
        , award_status.evidence_kind
        , award_status.witness_count
        , award_status.witnesses_required
        , award_status.stage
        , award.logged_at
        , COALESCE ( award_status.holder_id = pbs.fn_holder_of(v_me), FALSE ) AS is_mine
        ,
        (
            SELECT COUNT(*)
            FROM pbs.challenge
            WHERE
                challenge.award_id = award_status.award_id
                AND challenge.status = 'open'
        ) AS open_challenges
    FROM
        pbs.vw_award_status award_status
        INNER JOIN pbs.award ON award.award_id = award_status.award_id
    WHERE award_status.stage IN ('logged', 'witnessed')
    ORDER BY
        CASE
            WHEN award_status.stage = 'witnessed' THEN 0
            ELSE 1
        END
        , award.logged_at;
END $$;

CREATE OR REPLACE FUNCTION public.fn_pbs_stamp_defaults()
RETURNS TABLE
(
    next_serial TEXT
    , initials TEXT
    , today DATE
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    v_me UUID := fn_require_me();
BEGIN
    IF NOT pbs.fn_has_role(v_me, 'stamper') THEN
        RAISE EXCEPTION 'Stampers only' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT
        'PBS-' || LPAD
        (
            CAST
            (
                COALESCE
                (
                    (
                        SELECT MAX(CAST ( SUBSTRING(proper.serial FROM 5) AS INTEGER ))
                        FROM pbs.proper
                        WHERE proper.serial ~ '^PBS-[0-9]{1,9}$'
                    )
                    , 0
                ) + 1 AS TEXT
            )
            , 4
            , '0'
        ) AS next_serial
        ,
        (
            SELECT proper.stamper_initials
            FROM pbs.proper
            WHERE
                proper.stamper_id = v_me
                AND proper.stamper_initials IS NOT NULL
            ORDER BY
                proper.stamped_at DESC
            LIMIT 1
        ) AS initials
        , CAST ( NOW() AT TIME ZONE 'America/Detroit' AS DATE ) AS today;
END $$;

-- -----------------------------------------------------------------------------
-- PBS admin: challenges, account moves, staff.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_pbs_challenges
(
    p_open_only BOOLEAN DEFAULT TRUE
)
RETURNS TABLE
(
    challenge_id UUID
    , award_id UUID
    , serial TEXT
    , accomplishment_number SMALLINT
    , accomplishment TEXT
    , holder_code TEXT
    , holder_name TEXT
    , stage TEXT
    , reason TEXT
    , evidence_url TEXT
    , raised_by_handle TEXT
    , status TEXT
    , ruling TEXT
    , ruled_by_handle TEXT
    , ruled_at TIMESTAMPTZ
    , created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
BEGIN
    IF NOT pbs.fn_has_role(fn_require_me(), 'pbs_admin') THEN
        RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT
        challenge.challenge_id
        , challenge.award_id
        , award_status.serial
        , award_status.accomplishment_number
        , award_status.accomplishment
        , award_status.holder_code
        , award_status.holder_name
        , award_status.stage
        , challenge.reason
        , challenge.evidence_url
        , CAST ( raised_by.handle AS TEXT ) AS raised_by_handle
        , challenge.status
        , challenge.ruling
        , CAST ( ruled_by.handle AS TEXT ) AS ruled_by_handle
        , challenge.ruled_at
        , challenge.created_at
    FROM
        pbs.challenge
        INNER JOIN pbs.vw_award_status award_status ON award_status.award_id = challenge.award_id
        INNER JOIN rider raised_by ON raised_by.rider_id = challenge.raised_by
        LEFT JOIN rider ruled_by ON ruled_by.rider_id = challenge.ruled_by
    WHERE
        NOT p_open_only
        OR challenge.status = 'open'
    ORDER BY
        CASE
            WHEN challenge.status = 'open' THEN 0
            ELSE 1
        END
        , challenge.created_at DESC;
END $$;

CREATE OR REPLACE FUNCTION public.fn_pbs_moves_to_decide()
RETURNS TABLE
(
    migration_id UUID
    , holder_code TEXT
    , holder_name TEXT
    , from_handle TEXT
    , to_handle TEXT
    , witness_code TEXT
    , witness_name TEXT
    , witness_statement TEXT
    , requested_at TIMESTAMPTZ
    , eligible_at TIMESTAMPTZ
    , i_am_party BOOLEAN
    , can_approve BOOLEAN
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    v_me UUID := fn_require_me();
BEGIN
    IF NOT pbs.fn_has_role(v_me, CAST ( pbs.fn_setting('migration_admin_role') #>> '{}' AS pbs.staff_role )) THEN
        RAISE EXCEPTION 'Not allowed to decide migrations' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT
        migration.migration_id
        , holder.public_code AS holder_code
        , holder.display_name AS holder_name
        , CAST ( from_rider.handle AS TEXT ) AS from_handle
        , CAST ( to_rider.handle AS TEXT ) AS to_handle
        , witness.public_code AS witness_code
        , witness.display_name AS witness_name
        , migration.witness_statement
        , migration.requested_at
        , migration.eligible_at
        , v_me IN (migration.from_rider, migration.to_rider) AS i_am_party
        ,
        (
            v_me NOT IN (migration.from_rider, migration.to_rider)
            AND NOW() >= migration.eligible_at
        ) AS can_approve
    FROM
        pbs.migration
        INNER JOIN pbs.holder ON holder.holder_id = migration.holder_id
        LEFT JOIN rider from_rider ON from_rider.rider_id = migration.from_rider
        INNER JOIN rider to_rider ON to_rider.rider_id = migration.to_rider
        LEFT JOIN pbs.holder witness ON witness.holder_id = migration.witness_holder_id
    WHERE
        migration.status = 'pending'
        AND migration.method = 'admin_review'
    ORDER BY
        migration.eligible_at;
END $$;

CREATE OR REPLACE FUNCTION public.fn_pbs_staff_list()
RETURNS TABLE
(
    handle TEXT
    , display_name TEXT
    , role TEXT
    , granted_at TIMESTAMPTZ
    , granted_by_handle TEXT
    , is_me BOOLEAN
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    v_me UUID := fn_require_me();
BEGIN
    IF NOT pbs.fn_has_role(v_me, 'pbs_admin') THEN
        RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT
        CAST ( staff_rider.handle AS TEXT ) AS handle
        , staff_rider.display_name
        , CAST ( staff.role AS TEXT ) AS role
        , staff.granted_at
        , CAST ( granted_by.handle AS TEXT ) AS granted_by_handle
        , staff.rider_id = v_me AS is_me
    FROM
        pbs.staff
        INNER JOIN rider staff_rider ON staff_rider.rider_id = staff.rider_id
        LEFT JOIN rider granted_by ON granted_by.rider_id = staff.granted_by
    WHERE staff.revoked_at IS NULL
    ORDER BY
        staff.role
        , staff_rider.handle;
END $$;

CREATE OR REPLACE FUNCTION public.fn_pbs_set_role
(
    p_handle TEXT
    , p_role TEXT
    , p_grant BOOLEAN DEFAULT TRUE
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    v_me    UUID := fn_require_me();
    v_rider UUID;
BEGIN
    IF NOT pbs.fn_has_role(v_me, 'pbs_admin') THEN
        RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501';
    END IF;
    IF p_role NOT IN ('stamper', 'pbs_admin') THEN
        RAISE EXCEPTION 'Role is stamper or pbs_admin';
    END IF;
    SELECT rider.rider_id
    INTO v_rider
    FROM rider
    WHERE
        LOWER(CAST ( rider.handle AS TEXT )) = LOWER(BTRIM(LTRIM(BTRIM(p_handle), '@')))
        AND rider.status = 'active';
    IF v_rider IS NULL THEN
        RAISE EXCEPTION 'No rider with that handle';
    END IF;
    IF v_rider = v_me
        AND p_role = 'pbs_admin'
        AND NOT p_grant
    THEN
        RAISE EXCEPTION 'You can''t remove your own admin role; ask another PBS admin';
    END IF;
    PERFORM fn_pbs_grant_role(v_rider, p_role, p_grant);
END $$;

-- -----------------------------------------------------------------------------
-- Alerts. The holder's linked account (if any) hears about its own awards.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION pbs.fn_holder_rider_of_award
(
    p_award UUID
)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pbs, public, private
AS $$
    SELECT holder_link.rider_id
    FROM
        pbs.award
        INNER JOIN pbs.holder_link ON holder_link.holder_id = award.holder_id
            AND holder_link.unlinked_at IS NULL
    WHERE award.award_id = p_award;
$$;

CREATE OR REPLACE FUNCTION pbs.fn_award_alert_payload
(
    p_award UUID
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pbs, public, private
AS $$
    SELECT JSONB_BUILD_OBJECT
    (
        'award_id', award_status.award_id
        , 'accomplishment', award_status.accomplishment
        , 'number', award_status.accomplishment_number
        , 'stage', award_status.stage
        , 'witness_count', award_status.witness_count
        , 'witnesses_required', award_status.witnesses_required
        , 'serial', award_status.serial
    )
    FROM pbs.vw_award_status award_status
    WHERE award_status.award_id = p_award;
$$;

CREATE OR REPLACE FUNCTION pbs.fn_tr_award_alerts()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pbs, public, private
AS $$
DECLARE
    v_holder UUID := pbs.fn_holder_rider_of_award(NEW.award_id);
    v_actor  UUID;
    v_kind   TEXT;
BEGIN
    -- Who did it: the holder isn't told about their own doing (e.g. a challenge on their own award).
    IF TG_TABLE_NAME = 'award_witness' THEN
        v_kind := 'pbs_witnessed';
        v_actor := NEW.recorded_by;
    ELSIF TG_TABLE_NAME = 'proper' THEN
        v_kind := 'pbs_stamped';
        v_actor := NEW.stamper_id;
    ELSE
        v_kind := 'pbs_challenged';
        v_actor := NEW.raised_by;
    END IF;
    IF v_holder IS NOT NULL
        AND v_holder <> v_actor
    THEN
        PERFORM pbs.fn_notify(v_holder, v_kind, pbs.fn_award_alert_payload(NEW.award_id));
    END IF;
    RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION pbs.fn_tr_challenge_ruled()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pbs, public, private
AS $$
DECLARE
    v_holder  UUID := pbs.fn_holder_rider_of_award(NEW.award_id);
    v_payload JSONB := pbs.fn_award_alert_payload(NEW.award_id)
        || JSONB_BUILD_OBJECT('ruling', NEW.ruling, 'outcome', NEW.status);
BEGIN
    IF OLD.status = 'open'
        AND NEW.status <> 'open'
    THEN
        PERFORM pbs.fn_notify(NEW.raised_by, 'pbs_challenge_ruled', v_payload || JSONB_BUILD_OBJECT('side', 'raised'));
        IF v_holder IS NOT NULL
            AND v_holder <> NEW.raised_by
        THEN
            PERFORM pbs.fn_notify(v_holder, 'pbs_challenge_ruled', v_payload || JSONB_BUILD_OBJECT('side', 'holder'));
        END IF;
    END IF;
    RETURN NULL;
END $$;

CREATE TRIGGER tr_award_witness_alert AFTER INSERT ON pbs.award_witness
    FOR EACH ROW EXECUTE FUNCTION pbs.fn_tr_award_alerts();
CREATE TRIGGER tr_proper_alert AFTER INSERT ON pbs.proper
    FOR EACH ROW EXECUTE FUNCTION pbs.fn_tr_award_alerts();
CREATE TRIGGER tr_challenge_alert AFTER INSERT ON pbs.challenge
    FOR EACH ROW EXECUTE FUNCTION pbs.fn_tr_award_alerts();
CREATE TRIGGER tr_challenge_ruled_alert AFTER UPDATE OF status ON pbs.challenge
    FOR EACH ROW EXECUTE FUNCTION pbs.fn_tr_challenge_ruled();
REVOKE EXECUTE ON FUNCTION pbs.fn_holder_rider_of_award(UUID) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION pbs.fn_award_alert_payload(UUID) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION pbs.fn_tr_award_alerts() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION pbs.fn_tr_challenge_ruled() FROM PUBLIC;

-- -----------------------------------------------------------------------------
-- Grants. New functions: signed-in riders only (each checks its own role).
-- Older PBS functions: drop the PUBLIC grant they were created with; anon and authenticated keep the
-- explicit grants they already have.
-- -----------------------------------------------------------------------------
REVOKE EXECUTE ON FUNCTION public.fn_pbs_challenge(UUID, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_pbs_challenge_washer(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_pbs_award(UUID) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_pbs_my_awards() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_pbs_stamp_queue() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_pbs_stamp_defaults() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_pbs_challenges(BOOLEAN) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_pbs_moves_to_decide() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_pbs_staff_list() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_pbs_set_role(TEXT, TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_pbs_challenge(UUID, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_pbs_challenge_washer(TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_pbs_award(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_pbs_my_awards() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_pbs_stamp_queue() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_pbs_stamp_defaults() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_pbs_challenges(BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_pbs_moves_to_decide() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_pbs_staff_list() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_pbs_set_role(TEXT, TEXT, BOOLEAN) TO authenticated;

DO $$
DECLARE
    v_fn REGPROCEDURE;
BEGIN
    FOR v_fn IN
        SELECT CAST ( pg_proc.oid AS REGPROCEDURE )
        FROM
            pg_proc
            INNER JOIN pg_namespace ON pg_namespace.oid = pg_proc.pronamespace
        WHERE
            pg_namespace.nspname = 'public'
            AND pg_proc.proname LIKE 'fn\_pbs\_%'
    LOOP
        EXECUTE FORMAT('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC', v_fn);
    END LOOP;
END $$;
