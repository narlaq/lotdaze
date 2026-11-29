-- =============================================================================
-- 020_restyle_function_text.sql
-- Formatting only. Migrations 001–019 were restyled to the NPB SQL style (docs/sql-style.md), but
-- a deployed migration never runs again, so the live database still holds each function's body as
-- it was first written. This rewrites every LotDaze function with its restyled body so the code in
-- the database (Supabase dashboard, pg_get_functiondef) matches the repo.
--
-- Nothing else changes: same names, parameters, defaults, return types, security, search_path,
-- grants and owners. CREATE OR REPLACE keeps each function's identity, so the policies, views and
-- triggers that use them are untouched. Proven before merge: the database after this migration
-- matches the one before it object for object, every body parses to the same logic, and the
-- scenario test passes (supabase/tests/sql_equivalence.py; see docs/sql-style.md).
--
-- Generated from the catalog, 132 functions, ordered by schema and name.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- pbs
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION "pbs"."fn_append_only"()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'pbs.% is append-only (% refused)', TG_TABLE_NAME, TG_OP;
END $$;

CREATE OR REPLACE FUNCTION "pbs"."fn_complete_migration"
(
    p_migration UUID
    , p_method TEXT
    , p_decider UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pbs, public, private
AS $$
DECLARE
    m "pbs"."migration";
BEGIN
    SELECT *
    INTO m
    FROM "pbs"."migration"
    WHERE "migration_id" = p_migration
    FOR UPDATE;
    UPDATE "pbs"."holder_link"
    SET
        "unlinked_at" = NOW()
        , "unlink_reason" = 'migrated'
    WHERE
        "holder_id" = m."holder_id"
        AND "unlinked_at" IS NULL;
    INSERT INTO "pbs"."holder_link"
    (
        "holder_id"
        , "rider_id"
        , "link_method"
    )
    VALUES
    (
        m."holder_id"
        , m."to_rider"
        , p_method
    );
    UPDATE "pbs"."migration"
    SET
        "status" = 'completed'
        , "decided_by" = p_decider
        , "closed_at" = NOW()
    WHERE "migration_id" = p_migration;
    PERFORM "pbs"."fn_notify"(m."from_rider", 'pbs_migration_completed',
        JSONB_BUILD_OBJECT('migration_id', m."migration_id", 'direction', 'moved_away'));
    PERFORM "pbs"."fn_notify"(m."to_rider", 'pbs_migration_completed',
        JSONB_BUILD_OBJECT('migration_id', m."migration_id", 'direction', 'moved_here'));
END $$;

CREATE OR REPLACE FUNCTION "pbs"."fn_entry_hash"
(
    p_prev TEXT
    , p_seq BIGINT
    , p_at TIMESTAMPTZ
    , p_table TEXT
    , p_op TEXT
    , p_key TEXT
    , p_payload JSONB
)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT ENCODE(SHA256(CONVERT_TO(
        p_prev || '|' || p_seq || '|' || TO_CHAR(p_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') || '|'
        || p_table || '|' || p_op || '|' || p_key || '|' || CAST ( p_payload AS TEXT ), 'UTF8')), 'hex');
$$;

CREATE OR REPLACE FUNCTION "pbs"."fn_has_role"
(
    p_rider UUID
    , p_role "pbs"."staff_role"
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pbs, public, private
AS $$
    SELECT EXISTS
    (
        SELECT 1
        FROM "pbs"."staff"
        WHERE
            "rider_id" = p_rider
            AND "revoked_at" IS NULL
            AND
            (
                "role" = p_role
                OR "role" = 'pbs_admin'     -- admin can do anything a stamper can
            )
    );
$$;

CREATE OR REPLACE FUNCTION "pbs"."fn_hash_claim"
(
    p_code TEXT
)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT ENCODE(SHA256(CONVERT_TO('pbs-claim|' || UPPER(BTRIM(p_code)), 'UTF8')), 'hex');
$$;

CREATE OR REPLACE FUNCTION "pbs"."fn_holder_of"
(
    p_rider UUID
)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pbs, public, private
AS $$
    SELECT "holder_id"
    FROM "pbs"."holder_link"
    WHERE
        "rider_id" = p_rider
        AND "unlinked_at" IS NULL;
$$;

CREATE OR REPLACE FUNCTION "pbs"."fn_ledger_append"()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pbs, public, private
AS $$
DECLARE
    v_prev    TEXT;
    v_seq     BIGINT;
    v_at      TIMESTAMPTZ := CLOCK_TIMESTAMP();
    v_payload JSONB := TO_JSONB(NEW) - 'claim_code_hash';     -- never ledger secrets
    v_key     TEXT  := TO_JSONB(NEW) ->> TG_ARGV[0];
BEGIN
    PERFORM PG_ADVISORY_XACT_LOCK(HASHTEXT('pbs.ledger'));    -- one writer at a time keeps the chain linear
    SELECT "entry_hash"
    INTO v_prev
    FROM "pbs"."ledger"
    ORDER BY
        "seq" DESC
    LIMIT 1;
    v_prev := COALESCE ( v_prev, 'GENESIS:properboltstack' );
    v_seq  := NEXTVAL(PG_GET_SERIAL_SEQUENCE('pbs.ledger', 'seq'));
    INSERT INTO "pbs"."ledger"
    (
        "seq"
        , "recorded_at"
        , "table_name"
        , "operation"
        , "row_key"
        , "actor"
        , "payload"
        , "prev_hash"
        , "entry_hash"
    )
    OVERRIDING SYSTEM VALUE
    VALUES
    (
        v_seq
        , v_at
        , TG_TABLE_NAME
        , TG_OP
        , v_key
        , "auth"."uid"()
        , v_payload
        , v_prev
        , "pbs"."fn_entry_hash"(v_prev, v_seq, v_at, TG_TABLE_NAME, TG_OP, v_key, v_payload)
    );
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION "pbs"."fn_new_code"
(
    p_prefix TEXT
    , p_len INTEGER
)
RETURNS TEXT
LANGUAGE sql
AS $$
    SELECT p_prefix || UPPER(SUBSTR(REPLACE(CAST ( GEN_RANDOM_UUID() AS TEXT ), '-', ''), 1, p_len));
$$;

CREATE OR REPLACE FUNCTION "pbs"."fn_notify"
(
    p_rider UUID
    , p_kind TEXT
    , p_payload JSONB
)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = pbs, public, private
AS $$
    INSERT INTO "public"."notification"
    (
        "rider_id"
        , "kind"
        , "payload"
    )
    VALUES
    (
        p_rider
        , p_kind
        , p_payload
    );
$$;

CREATE OR REPLACE FUNCTION "pbs"."fn_rider_of"
(
    p_holder UUID
)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pbs, public, private
AS $$
    SELECT "rider_id"
    FROM "pbs"."holder_link"
    WHERE
        "holder_id" = p_holder
        AND "unlinked_at" IS NULL;
$$;

CREATE OR REPLACE FUNCTION "pbs"."fn_setting"
(
    p_key TEXT
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pbs, public, private
AS $$
    SELECT "value"
    FROM "pbs"."setting"
    WHERE "key" = p_key;
$$;

-- -----------------------------------------------------------------------------
-- private
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION "private"."fn_are_friends"
(
    p_a UUID
    , p_b UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT EXISTS
    (
        SELECT 1
        FROM "connection"
        WHERE
            "rider_low_id" = LEAST(p_a, p_b)
            AND "rider_high_id" = GREATEST(p_a, p_b)
            AND "status" = 'accepted'
    );
$$;

CREATE OR REPLACE FUNCTION "private"."fn_audit_row"()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
BEGIN
    INSERT INTO "audit_log"
    (
        "table_name"
        , "row_pk"
        , "operation"
        , "changed_by"
        , "old_row"
        , "new_row"
    )
    VALUES
    (
        TG_TABLE_NAME
        , COALESCE ( CAST ( TO_JSONB(NEW) ->> (TG_ARGV[0]) AS UUID ), CAST ( TO_JSONB(OLD) ->> (TG_ARGV[0]) AS UUID ) )
        , TG_OP
        , CAST ( NULLIF ( CURRENT_SETTING('request.jwt.claim.sub', TRUE), '' ) AS UUID )
        , CASE
            WHEN TG_OP <> 'INSERT' THEN TO_JSONB(OLD)
          END
        , CASE
            WHEN TG_OP <> 'DELETE' THEN TO_JSONB(NEW)
          END
    );
    RETURN COALESCE ( NEW, OLD );
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_can_manage_event"
(
    p_event UUID
    , p_rider UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT EXISTS
    (
        SELECT 1
        FROM "event"
        WHERE
            "event"."event_id" = p_event
            AND
            (
                "event"."host_rider_id" = p_rider
                OR "event"."created_by" = p_rider
                OR
                (
                    "event"."host_org_id" IS NOT NULL
                    AND "fn_is_org_admin"("event"."host_org_id", p_rider)
                )
            )
    );
$$;

CREATE OR REPLACE FUNCTION "private"."fn_can_see_conversation"
(
    p_conv UUID
    , p_rider UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    c "conversation";
BEGIN
    IF p_rider IS NULL THEN
        RETURN FALSE;
    END IF;
    SELECT *
    INTO c
    FROM "conversation"
    WHERE "conversation_id" = p_conv;
    IF NOT FOUND
        OR c."purged_at" IS NOT NULL
    THEN
        RETURN FALSE;
    END IF;
    IF c."hidden_at" IS NOT NULL
        AND NOW() >= c."hidden_at"
    THEN
        RETURN FALSE;
    END IF;
    IF NOT "fn_is_conv_member"(p_conv, p_rider) THEN
        RETURN FALSE;
    END IF;
    IF c."kind" = 'dm' THEN
        IF "fn_is_blocked"(c."dm_low_id", c."dm_high_id") THEN
            RETURN FALSE;
        END IF;
        IF c."dm_status" = 'declined'
            AND c."requested_by" = p_rider
        THEN
            RETURN TRUE;  -- sender still sees their own
        END IF;
    END IF;
    RETURN TRUE;
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_can_see_event"
(
    p_event UUID
    , p_rider UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT "sees_event"
    FROM "fn_event_access_for"(p_event, p_rider);
$$;

CREATE OR REPLACE FUNCTION "private"."fn_can_see_garage_photo"
(
    p_path TEXT
    , p_viewer UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT EXISTS
    (
        SELECT 1
        FROM "bike"
        WHERE
            "bike"."photo_url" = p_path
            AND
            (
                "bike"."rider_id" = p_viewer
                OR "fn_circle_ok"(p_viewer, "bike"."rider_id", ("fn_privacy"("bike"."rider_id"))."profile_circle")
            )
    );
$$;

CREATE OR REPLACE FUNCTION "private"."fn_can_see_location"
(
    p_event UUID
    , p_rider UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT "sees_spot"
    FROM "fn_event_access_for"(p_event, p_rider);
$$;

CREATE OR REPLACE FUNCTION "private"."fn_can_see_rider"
(
    p_target UUID
    , p_viewer UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        CASE
            WHEN p_viewer IS NULL OR p_target IS NULL THEN FALSE
            WHEN p_target = p_viewer THEN TRUE
            WHEN "fn_is_blocked"(p_target, p_viewer) THEN FALSE
            ELSE
                -- friends, requests either way
                EXISTS
                (
                    SELECT 1
                    FROM "connection"
                    WHERE
                        "connection"."rider_low_id" = LEAST(p_target, p_viewer)
                        AND "connection"."rider_high_id" = GREATEST(p_target, p_viewer)
                )
                -- crew-mates / rode together
                OR "fn_rode_with"(p_target, p_viewer)
                -- in a conversation together
                OR EXISTS
                (
                    SELECT 1
                    FROM
                        "conversation_member" "Viewer"
                        INNER JOIN "conversation_member" "Target" USING ("conversation_id")
                    WHERE
                        "Viewer"."rider_id" = p_viewer
                        AND "Target"."rider_id" = p_target
                )
                -- hosts an event I can see
                OR EXISTS
                (
                    SELECT 1
                    FROM "event"
                    WHERE
                        (
                            "event"."host_rider_id" = p_target
                            OR "event"."created_by" = p_target
                        )
                        AND "fn_can_see_event"("event"."event_id", p_viewer)
                )
                -- on a guest list I'm allowed to see
                OR EXISTS
                (
                    SELECT 1
                    FROM "event_rsvp"
                    WHERE
                        "event_rsvp"."rider_id" = p_target
                        AND "fn_rsvp_visible"("event_rsvp"."event_id", p_target, p_viewer)
                )
                -- invited to an event I run
                OR EXISTS
                (
                    SELECT 1
                    FROM "event_invite"
                    WHERE
                        "event_invite"."invited_rider_id" = p_target
                        AND "fn_can_manage_event"("event_invite"."event_id", p_viewer)
                )
                -- on a crew roster I can see, or asking to join a crew I run
                OR EXISTS
                (
                    SELECT 1
                    FROM "org_member"
                    WHERE
                        "org_member"."rider_id" = p_target
                        AND
                        (
                            (
                                "org_member"."status" = 'active'
                                AND "fn_org_roster_public"("org_member"."org_id")
                            )
                            OR "fn_is_org_admin"("org_member"."org_id", p_viewer)
                        )
                )
        END;
$$;

CREATE OR REPLACE FUNCTION "private"."fn_circle_ok"
(
    p_viewer UUID
    , p_owner UUID
    , p_circle "public"."privacy_circle"
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        CASE
            WHEN p_viewer IS NULL THEN FALSE
            WHEN p_viewer = p_owner THEN TRUE
            WHEN "fn_is_blocked"(p_viewer, p_owner) THEN FALSE
            WHEN p_circle = 'everyone' THEN TRUE
            WHEN p_circle = 'rode_with' THEN "fn_are_friends"(p_viewer, p_owner) OR "fn_rode_with"(p_viewer, p_owner)
            ELSE "fn_are_friends"(p_viewer, p_owner)
        END;
$$;

CREATE OR REPLACE FUNCTION "private"."fn_event_access"
(
    e "public"."event"
    , p_is_manager BOOLEAN
    , p_blocked BOOLEAN
    , p_banned BOOLEAN
    , p_invited BOOLEAN
    , p_member BOOLEAN
    , p_friend BOOLEAN
    , p_rsvp "public"."rsvp_response"
    , p_at TIMESTAMPTZ DEFAULT NOW()
    , OUT sees_event BOOLEAN
    , OUT sees_spot BOOLEAN
    , OUT reason TEXT
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    sees_event := FALSE;
    sees_spot := FALSE;

    -- Can they see the event at all? (Order matters: blocks and bans beat everything but hosting.)
    IF p_is_manager THEN
        sees_event := TRUE;
    ELSIF e."status" = 'draft' THEN
        reason := 'Draft — only hosts see drafts';
        RETURN;
    ELSIF p_blocked THEN
        reason := 'Blocked — hidden both ways';
        RETURN;
    ELSIF p_banned THEN
        reason := 'Banned from the hosting crew';
        RETURN;
    ELSIF p_invited THEN
        sees_event := TRUE;
    ELSIF p_member
        AND e."visibility" <> 'invite_only'
    THEN
        sees_event := TRUE;
    ELSIF e."visibility" = 'public' THEN
        sees_event := TRUE;
    ELSIF e."visibility" = 'friends'
        AND p_friend
    THEN
        sees_event := TRUE;
    ELSE
        reason :=
            CASE e."visibility"
                WHEN 'invite_only' THEN 'Invite only — they aren''t invited'
                WHEN 'friends'     THEN 'Friends only — they aren''t your friend'
                WHEN 'org'         THEN 'Crew only — they aren''t in the crew'
            END;
        RETURN;
    END IF;

    -- They see the event. Do they see the spot?
    IF p_is_manager THEN
        sees_spot := TRUE;
        reason := 'Host';
        RETURN;
    END IF;
    IF e."status" IN ('canceled', 'postponed') THEN
        reason := 'Spot hidden — event is ' || e."status";
        RETURN;
    END IF;
    IF e."location_reveal_at" IS NOT NULL
        AND p_at < e."location_reveal_at"
    THEN
        reason := 'Spot hidden until the reveal time';
        RETURN;
    END IF;
    IF e."location_requires_rsvp"
        AND p_rsvp IS DISTINCT FROM 'going'
        AND p_rsvp IS DISTINCT FROM 'maybe'
    THEN
        reason := 'Spot hidden until they RSVP going or maybe';
        RETURN;
    END IF;
    sees_spot := TRUE;
    reason := 'Sees the event and the spot';
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_event_access_for"
(
    p_event UUID
    , p_rider UUID
    , p_at TIMESTAMPTZ DEFAULT NOW()
    , OUT sees_event BOOLEAN
    , OUT sees_spot BOOLEAN
    , OUT reason TEXT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    e "event";
BEGIN
    sees_event := FALSE;
    sees_spot := FALSE;
    IF p_rider IS NULL THEN
        reason := 'Not signed in';
        RETURN;
    END IF;
    SELECT *
    INTO e
    FROM "event"
    WHERE "event_id" = p_event;
    IF NOT FOUND THEN
        reason := 'No such event';
        RETURN;
    END IF;

    SELECT
        "Access"."sees_event"
        , "Access"."sees_spot"
        , "Access"."reason"
    INTO sees_event, sees_spot, reason
    FROM "fn_event_access"(
        e
        , "fn_can_manage_event"(p_event, p_rider)
        , "fn_is_blocked"(p_rider, e."created_by") OR (e."host_rider_id" IS NOT NULL AND "fn_is_blocked"(p_rider, e."host_rider_id"))
        , e."host_org_id" IS NOT NULL
            AND EXISTS
            (
                SELECT 1
                FROM "org_member"
                WHERE
                    "org_id" = e."host_org_id"
                    AND "rider_id" = p_rider
                    AND "status" = 'banned'
            )
        , EXISTS
            (
                SELECT 1
                FROM "event_invite"
                WHERE
                    "event_invite"."event_id" = p_event
                    AND "event_invite"."status" <> 'revoked'
                    AND
                    (
                        "event_invite"."invited_rider_id" = p_rider
                        OR
                        (
                            "event_invite"."invited_org_id" IS NOT NULL
                            AND "fn_org_role"("event_invite"."invited_org_id", p_rider) IS NOT NULL
                        )
                    )
            )
        , e."host_org_id" IS NOT NULL AND "fn_org_role"(e."host_org_id", p_rider) IS NOT NULL
        , "fn_are_friends"(p_rider, COALESCE ( e."host_rider_id", e."created_by" ))
        , (SELECT "response" FROM "event_rsvp" WHERE "event_id" = p_event AND "rider_id" = p_rider)
        , p_at
    ) "Access";
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_event_chat_times"
(
    e "public"."event"
    , OUT o_locked TIMESTAMPTZ
    , OUT o_hidden TIMESTAMPTZ
    , OUT o_purge TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_end TIMESTAMPTZ := COALESCE ( e."ends_at", e."starts_at" + INTERVAL '12 hours' );
BEGIN
    IF e."status" = 'canceled' THEN
        v_end := LEAST(v_end, NOW());
    END IF;
    o_locked := v_end;
    o_hidden := v_end + MAKE_INTERVAL(days => e."chat_hide_after_days");
    o_purge  := v_end + MAKE_INTERVAL(days => CAST ( "fn_setting"('event_chat_purge_days') #>> '{}' AS INT ));
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_event_counts"
(
    p_event UUID
    , OUT going BIGINT
    , OUT maybe BIGINT
    , OUT waitlist BIGINT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        SUM(1 + "plus_ones") FILTER (WHERE "response" = 'going')
        , COUNT(*) FILTER (WHERE "response" = 'maybe')
        , COUNT(*) FILTER (WHERE "response" = 'waitlist')
    FROM "event_rsvp"
    WHERE "event_id" = p_event;
$$;

CREATE OR REPLACE FUNCTION "private"."fn_event_flags"
(
    p_event UUID
    , OUT o_coordinated BOOLEAN
    , OUT o_report_filed BOOLEAN
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
BEGIN
    IF NOT "fn_can_see_event"(p_event, "fn_me"()) THEN
        RETURN;
    END IF;
    o_coordinated := EXISTS
    (
        SELECT 1
        FROM "event_coordination"
        WHERE "event_id" = p_event
    );
    o_report_filed := EXISTS
    (
        SELECT 1
        FROM "event_report"
        WHERE "event_id" = p_event
    );
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_event_permission_status"
(
    p_event UUID
)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    e        "event";
    v_spot   UUID;
    v_day    DATE;
    v_moving BOOLEAN;
BEGIN
    IF NOT "fn_can_see_event"(p_event, "fn_me"()) THEN
        RETURN NULL;
    END IF;
    SELECT *
    INTO e
    FROM "event"
    WHERE "event_id" = p_event;
    SELECT "is_moving"
    INTO v_moving
    FROM "event_type"
    WHERE "event_type_id" = e."event_type_id";
    IF v_moving THEN
        RETURN 'not_applicable';
    END IF;

    SELECT "spot_id"
    INTO v_spot
    FROM "event_location"
    WHERE "event_id" = p_event;
    IF v_spot IS NULL THEN
        RETURN 'unconfirmed';
    END IF;
    v_day := CAST ( e."starts_at" AT TIME ZONE 'America/Detroit' AS DATE );

    IF EXISTS
    (
        SELECT 1
        FROM "spot_permission"
        WHERE
            "spot_id" = v_spot
            AND "revoked_at" IS NULL
            AND "granted_on" <= v_day
            AND
            (
                "expires_on" IS NULL
                OR "expires_on" >= v_day
            )
    )
    THEN
        RETURN 'confirmed';
    ELSIF EXISTS
    (
        SELECT 1
        FROM "spot_permission"
        WHERE "spot_id" = v_spot
    )
    THEN
        RETURN 'expired';
    END IF;
    RETURN 'unconfirmed';
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_is_blocked"
(
    p_a UUID
    , p_b UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT EXISTS
    (
        SELECT 1
        FROM "connection"
        WHERE
            "rider_low_id" = LEAST(p_a, p_b)
            AND "rider_high_id" = GREATEST(p_a, p_b)
            AND "status" = 'blocked'
    );
$$;

CREATE OR REPLACE FUNCTION "private"."fn_is_conv_member"
(
    p_conv UUID
    , p_rider UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT EXISTS
    (
        SELECT 1
        FROM "conversation_member"
        WHERE
            "conversation_id" = p_conv
            AND "rider_id" = p_rider
            AND "left_at" IS NULL
    );
$$;

CREATE OR REPLACE FUNCTION "private"."fn_is_org_admin"
(
    p_org UUID
    , p_rider UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT COALESCE ( "fn_org_role"(p_org, p_rider) IN ('owner', 'admin'), FALSE );
$$;

CREATE OR REPLACE FUNCTION "private"."fn_is_own_photo_path"
(
    p_path TEXT
    , p_rider UUID
)
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT p_path ~ ('^' || CAST ( p_rider AS TEXT ) || '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(webp|jpg)$');
$$;

CREATE OR REPLACE FUNCTION "private"."fn_is_reserved_name"
(
    p_name TEXT
)
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
AS $$
    -- squash punctuation, undo common swaps (0→o, 1→i or l, 3→e, 4→a, 5→s, 7→t), then match
    SELECT BOOL_OR("v" ~ '(admin|moderator|^mods?$|staff|support|official|helpdesk|lotdaze|boltstack|properbolt|^system|^root$|^owner$|^security|^trustandsafety|^safety)')
    FROM
    (
        VALUES
            (TRANSLATE(LOWER(REGEXP_REPLACE(p_name, '[^A-Za-z0-9]', '', 'g')), '013457', 'oieast'))
            , (TRANSLATE(LOWER(REGEXP_REPLACE(p_name, '[^A-Za-z0-9]', '', 'g')), '013457', 'oleast'))
    ) "Squashed" ("v");
$$;

CREATE OR REPLACE FUNCTION "private"."fn_is_staff"
(
    p_rider UUID
    , p_role "public"."staff_role" DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT EXISTS
    (
        SELECT 1
        FROM "platform_staff"
        WHERE
            "rider_id" = p_rider
            AND
            (
                p_role IS NULL
                OR "role" = p_role
                OR "role" = 'app_admin'     -- admin implies moderator
            )
    );
$$;

CREATE OR REPLACE FUNCTION "private"."fn_me"()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT "rider_id"
    FROM "rider"
    WHERE
        "auth_subject" = "auth"."uid"()
        AND "status" = 'active';
$$;

CREATE OR REPLACE FUNCTION "private"."fn_member_status"
(
    p_org UUID
    , p_rider UUID
)
RETURNS "public"."member_status"
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT "status"
    FROM "org_member"
    WHERE
        "org_id" = p_org
        AND "rider_id" = p_rider;
$$;

CREATE OR REPLACE FUNCTION "private"."fn_miles"
(
    lat1 NUMERIC
    , lng1 NUMERIC
    , lat2 NUMERIC
    , lng2 NUMERIC
)
RETURNS DOUBLE PRECISION
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
AS $$
    SELECT 3958.8 * 2 * ASIN(SQRT(
        POWER(SIN(RADIANS(CAST ( lat2 - lat1 AS FLOAT8 )) / 2), 2)
        + COS(RADIANS(CAST ( lat1 AS FLOAT8 ))) * COS(RADIANS(CAST ( lat2 AS FLOAT8 )))
        * POWER(SIN(RADIANS(CAST ( lng2 - lng1 AS FLOAT8 )) / 2), 2)));
$$;

CREATE OR REPLACE FUNCTION "private"."fn_org_is_listed"
(
    p_org UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT COALESCE ( (SELECT "is_listed" FROM "org" WHERE "org_id" = p_org), FALSE );
$$;

CREATE OR REPLACE FUNCTION "private"."fn_org_member_count"
(
    p_org UUID
)
RETURNS BIGINT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT COUNT(*)
    FROM "org_member"
    WHERE
        "org_id" = p_org
        AND "status" = 'active';
$$;

CREATE OR REPLACE FUNCTION "private"."fn_org_no_cycle"()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW."parent_org_id" IS NOT NULL
        AND EXISTS
        (
            WITH RECURSIVE "Ancestors" AS
            (
                SELECT
                    "org_id"
                    , "parent_org_id"
                FROM "org"
                WHERE "org_id" = NEW."parent_org_id"
                UNION ALL
                SELECT
                    "Parent"."org_id"
                    , "Parent"."parent_org_id"
                FROM
                    "org" "Parent"
                    INNER JOIN "Ancestors" ON "Parent"."org_id" = "Ancestors"."parent_org_id"
            )
            SELECT 1
            FROM "Ancestors"
            WHERE "org_id" = NEW."org_id"
        )
    THEN
        RAISE EXCEPTION 'Org hierarchy cycle: % cannot sit under %', NEW."org_id", NEW."parent_org_id";
    END IF;
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_org_role"
(
    p_org UUID
    , p_rider UUID
)
RETURNS "public"."org_role"
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT "role"
    FROM "org_member"
    WHERE
        "org_id" = p_org
        AND "rider_id" = p_rider
        AND "status" = 'active';
$$;

CREATE OR REPLACE FUNCTION "private"."fn_org_roster_public"
(
    p_org UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT COALESCE ( (SELECT "is_listed" AND "roster_public" FROM "org" WHERE "org_id" = p_org), FALSE );
$$;

CREATE OR REPLACE FUNCTION "private"."fn_permission_status_internal"
(
    p_event UUID
)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    e        "event";
    v_spot   UUID;
    v_day    DATE;
    v_moving BOOLEAN;
BEGIN
    SELECT *
    INTO e
    FROM "event"
    WHERE "event_id" = p_event;
    SELECT "is_moving"
    INTO v_moving
    FROM "event_type"
    WHERE "event_type_id" = e."event_type_id";
    IF v_moving THEN
        RETURN 'not_applicable';
    END IF;
    SELECT "spot_id"
    INTO v_spot
    FROM "event_location"
    WHERE "event_id" = p_event;
    IF v_spot IS NULL THEN
        RETURN 'unconfirmed';
    END IF;
    v_day := CAST ( e."starts_at" AT TIME ZONE 'America/Detroit' AS DATE );
    IF EXISTS
    (
        SELECT 1
        FROM "spot_permission"
        WHERE
            "spot_id" = v_spot
            AND "revoked_at" IS NULL
            AND "granted_on" <= v_day
            AND
            (
                "expires_on" IS NULL
                OR "expires_on" >= v_day
            )
    )
    THEN
        RETURN 'confirmed';
    END IF;
    RETURN 'unconfirmed';
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_privacy"
(
    p_rider UUID
)
RETURNS "public"."rider_privacy"
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT COALESCE (
        (
            SELECT "rider_privacy"
            FROM "rider_privacy"
            WHERE "rider_privacy"."rider_id" = p_rider
        )
        , CAST ( ROW(p_rider, FALSE, 'rode_with', 'rode_with', 'rode_with', 'friends', NOW()) AS "rider_privacy" ) );
$$;

CREATE OR REPLACE FUNCTION "private"."fn_promote_waitlist"
(
    p_event UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_cap   SMALLINT;
    v_taken INTEGER;
    w       "event_rsvp";
BEGIN
    SELECT "capacity"
    INTO v_cap
    FROM "event"
    WHERE "event_id" = p_event;
    IF v_cap IS NULL THEN
        RETURN;
    END IF;
    FOR w IN
        SELECT *
        FROM "event_rsvp"
        WHERE
            "event_id" = p_event
            AND "response" = 'waitlist'
        ORDER BY
            "responded_at"
    LOOP
        SELECT COALESCE ( SUM(1 + "plus_ones"), 0 )
        INTO v_taken
        FROM "event_rsvp"
        WHERE
            "event_id" = p_event
            AND "response" = 'going';
        EXIT WHEN v_taken + 1 + w."plus_ones" > v_cap;
        UPDATE "event_rsvp"
        SET "response" = 'going'
        WHERE "event_rsvp_id" = w."event_rsvp_id";
    END LOOP;
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_relation"
(
    p_me UUID
    , p_other UUID
)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        CASE
            WHEN p_me = p_other THEN 'me'
            WHEN "connection"."status" = 'accepted' THEN 'friend'
            WHEN "connection"."status" = 'pending' AND "connection"."requested_by" = p_me THEN 'outgoing'
            WHEN "connection"."status" = 'pending' THEN 'incoming'
            ELSE 'none'
        END
    FROM
        (SELECT 1) "One"
        LEFT JOIN "connection" ON "connection"."rider_low_id" = LEAST(p_me, p_other)
            AND "connection"."rider_high_id" = GREATEST(p_me, p_other);
$$;

CREATE OR REPLACE FUNCTION "private"."fn_require_me"()
RETURNS UUID
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v UUID := "fn_me"();
BEGIN
    IF v IS NULL THEN
        RAISE EXCEPTION 'No active rider profile for this login' USING ERRCODE = '42501';
    END IF;
    RETURN v;
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_rode_with"
(
    p_a UUID
    , p_b UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        p_a IS NOT NULL
        AND p_b IS NOT NULL
        AND p_a <> p_b
        AND
        (
            EXISTS
            (
                SELECT 1
                FROM
                    "org_member" "MemberA"
                    INNER JOIN "org_member" "MemberB" ON "MemberB"."org_id" = "MemberA"."org_id"
                WHERE
                    "MemberA"."rider_id" = p_a
                    AND "MemberB"."rider_id" = p_b
                    AND "MemberA"."status" = 'active'
                    AND "MemberB"."status" = 'active'
            )
            OR EXISTS
            (
                WITH "Went" AS
                (
                    SELECT
                        "event_id"
                        , "rider_id"
                    FROM "event_rsvp"
                    WHERE
                        "response" = 'going'
                        AND "rider_id" IN (p_a, p_b)
                    UNION
                    SELECT
                        "event_id"
                        , "rider_id"
                    FROM "event_checkin"
                    WHERE "rider_id" IN (p_a, p_b)
                )
                SELECT 1
                FROM
                    "Went" "WentA"
                    INNER JOIN "Went" "WentB" ON "WentB"."event_id" = "WentA"."event_id"
                    INNER JOIN "event" ON "event"."event_id" = "WentA"."event_id"
                WHERE
                    "WentA"."rider_id" = p_a
                    AND "WentB"."rider_id" = p_b
                    AND "event"."status" <> 'canceled'
                    AND "event"."starts_at" > NOW() - INTERVAL '365 days'
                    AND COALESCE ( "event"."ends_at", "event"."starts_at" + INTERVAL '12 hours' ) < NOW()
            )
        );
$$;

CREATE OR REPLACE FUNCTION "private"."fn_rsvp_visible"
(
    p_event UUID
    , p_rider UUID
    , p_viewer UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        CASE
            WHEN p_viewer IS NULL THEN FALSE
            WHEN p_rider = p_viewer THEN TRUE
            WHEN "fn_can_manage_event"(p_event, p_viewer) THEN TRUE
            WHEN NOT "fn_can_see_event"(p_event, p_viewer) OR "fn_is_blocked"(p_rider, p_viewer) THEN FALSE
            WHEN "fn_can_manage_event"(p_event, p_rider) THEN TRUE          -- the host is no secret
            ELSE
                CASE ("fn_privacy"(p_rider))."guest_list"
                    WHEN 'everyone' THEN TRUE
                    WHEN 'friends'  THEN "fn_are_friends"(p_rider, p_viewer)
                    ELSE FALSE
                END
        END;
$$;

CREATE OR REPLACE FUNCTION "private"."fn_run_chat_lifecycle"()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    WITH "Due" AS
    (
        SELECT "conversation_id"
        FROM "conversation"
        WHERE
            "purge_at" IS NOT NULL
            AND "purge_at" <= NOW()
            AND "purged_at" IS NULL
    )
    , "Gone" AS
    (
        DELETE FROM "message"
        USING "Due"
        WHERE "message"."conversation_id" = "Due"."conversation_id"
        RETURNING 1
    )
    SELECT COUNT(*)
    INTO v_count
    FROM "Gone";
    UPDATE "conversation"
    SET "purged_at" = NOW()
    WHERE
        "purge_at" IS NOT NULL
        AND "purge_at" <= NOW()
        AND "purged_at" IS NULL;
    RETURN v_count;
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_setting"
(
    p_key TEXT
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT "value"
    FROM "app_setting"
    WHERE "key" = p_key;
$$;

CREATE OR REPLACE FUNCTION "private"."fn_touch_updated_at"()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW."updated_at" := NOW();
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_tr_event_chat"()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    t      RECORD;
    v_conv UUID;
BEGIN
    SELECT *
    INTO t
    FROM "fn_event_chat_times"(NEW);
    IF TG_OP = 'INSERT' THEN
        INSERT INTO "conversation"
        (
            "kind"
            , "event_id"
            , "locked_at"
            , "hidden_at"
            , "purge_at"
        )
        VALUES
        (
            'event'
            , NEW."event_id"
            , t."o_locked"
            , t."o_hidden"
            , t."o_purge"
        )
        RETURNING "conversation_id"
        INTO v_conv;
        INSERT INTO "conversation_member"
        (
            "conversation_id"
            , "rider_id"
            , "role"
        )
        VALUES
        (
            v_conv
            , NEW."created_by"
            , 'admin'
        );
    ELSE
        UPDATE "conversation"
        SET
            "locked_at" = t."o_locked"
            , "hidden_at" = t."o_hidden"
            , "purge_at" = t."o_purge"
        WHERE
            "event_id" = NEW."event_id"
            AND "purged_at" IS NULL;
    END IF;
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_tr_event_default_area"()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
BEGIN
    IF NEW."area_place_id" IS NULL THEN
        SELECT "home_place_id"
        INTO NEW."area_place_id"
        FROM "rider"
        WHERE "rider_id" = NEW."created_by";
    END IF;
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_tr_org_chat"()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
BEGIN
    INSERT INTO "conversation"
    (
        "kind"
        , "org_id"
    )
    VALUES
    (
        'crew'
        , NEW."org_id"
    );
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_tr_org_member_chat"()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_conv UUID;
BEGIN
    SELECT "conversation_id"
    INTO v_conv
    FROM "conversation"
    WHERE "org_id" = NEW."org_id";
    IF v_conv IS NULL THEN
        RETURN NEW;
    END IF;
    IF NEW."status" = 'active' THEN
        INSERT INTO "conversation_member"
        (
            "conversation_id"
            , "rider_id"
            , "role"
        )
        VALUES
        (
            v_conv
            , NEW."rider_id"
            , CASE
                WHEN NEW."role" IN ('owner', 'admin') THEN 'admin'
                ELSE 'member'
              END
        )
        ON CONFLICT ("conversation_id", "rider_id") DO UPDATE
        SET
            "left_at" = NULL
            , "role" = EXCLUDED."role";
    ELSE
        UPDATE "conversation_member"
        SET "left_at" = NOW()
        WHERE
            "conversation_id" = v_conv
            AND "rider_id" = NEW."rider_id"
            AND "left_at" IS NULL;
    END IF;
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_tr_photo_path"()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public, private
AS $$
DECLARE
    v_path TEXT :=
        CASE TG_TABLE_NAME
            WHEN 'rider' THEN TO_JSONB(NEW) ->> 'avatar_url'
            ELSE TO_JSONB(NEW) ->> 'photo_url'
        END;
BEGIN
    IF v_path IS NOT NULL
        AND NOT "fn_is_own_photo_path"(v_path, NEW."rider_id")
    THEN
        RAISE EXCEPTION 'Photo must be one of your own uploads' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_tr_reserved_name"()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_col  TEXT :=
        CASE TG_TABLE_NAME
            WHEN 'rider' THEN 'handle'
            ELSE 'slug'
        END;   -- rider.handle / org.slug
    v_name TEXT := TO_JSONB(NEW) ->> v_col;
    v_old  TEXT :=
        CASE
            WHEN TG_OP = 'UPDATE' THEN TO_JSONB(OLD) ->> v_col
        END;
BEGIN
    IF v_name IS DISTINCT FROM v_old
        AND "auth"."uid"() IS NOT NULL                                  -- a signed-in rider, not the SQL editor
        AND "fn_is_reserved_name"(v_name)
        AND NOT "fn_is_staff"((SELECT "rider_id" FROM "rider" WHERE "auth_subject" = "auth"."uid"()), 'app_admin')
    THEN
        RAISE EXCEPTION 'That name is reserved — pick another' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_tr_rider_privacy_row"()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
BEGIN
    INSERT INTO "rider_privacy"
    (
        "rider_id"
    )
    VALUES
    (
        NEW."rider_id"
    )
    ON CONFLICT DO NOTHING;
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_tr_rsvp_chat"()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_conv UUID;
BEGIN
    SELECT "conversation_id"
    INTO v_conv
    FROM "conversation"
    WHERE "event_id" = NEW."event_id";
    IF v_conv IS NULL THEN
        RETURN NEW;
    END IF;
    IF NEW."response" IN ('going', 'maybe') THEN
        INSERT INTO "conversation_member"
        (
            "conversation_id"
            , "rider_id"
            , "role"
        )
        VALUES
        (
            v_conv
            , NEW."rider_id"
            , CASE
                WHEN "fn_can_manage_event"(NEW."event_id", NEW."rider_id") THEN 'admin'
                ELSE 'member'
              END
        )
        ON CONFLICT ("conversation_id", "rider_id") DO UPDATE
        SET "left_at" = NULL;
    ELSIF NOT "fn_can_manage_event"(NEW."event_id", NEW."rider_id") THEN
        UPDATE "conversation_member"
        SET "left_at" = NOW()
        WHERE
            "conversation_id" = v_conv
            AND "rider_id" = NEW."rider_id"
            AND "left_at" IS NULL;
    END IF;
    RETURN NEW;
END $$;

-- -----------------------------------------------------------------------------
-- public
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION "public"."fn_admin_review_conversation"
(
    p_conv UUID
    , p_reason TEXT
)
RETURNS SETOF "public"."message"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
BEGIN
    IF NOT "fn_is_staff"(me, 'moderator') THEN
        RAISE EXCEPTION 'Moderators only' USING ERRCODE = '42501';
    END IF;
    IF NULLIF ( BTRIM(p_reason), '' ) IS NULL THEN
        RAISE EXCEPTION 'Give a reason for the review (e.g. the report id)';
    END IF;
    INSERT INTO "audit_log"
    (
        "table_name"
        , "row_pk"
        , "operation"
        , "changed_by"
        , "new_row"
    )
    VALUES
    (
        'conversation'
        , p_conv
        , 'UPDATE'
        , "auth"."uid"()
        , JSONB_BUILD_OBJECT('action', 'admin_review', 'reviewer', me, 'reason', p_reason)
    );
    RETURN QUERY
    SELECT *
    FROM "message"
    WHERE "conversation_id" = p_conv
    ORDER BY
        "created_at";
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_block_rider"
(
    p_other UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
BEGIN
    IF p_other = me THEN
        RAISE EXCEPTION 'Cannot block yourself';
    END IF;
    INSERT INTO "connection"
    (
        "rider_low_id"
        , "rider_high_id"
        , "status"
        , "requested_by"
        , "blocked_by"
        , "responded_at"
    )
    VALUES
    (
        LEAST(me, p_other)
        , GREATEST(me, p_other)
        , 'blocked'
        , me
        , me
        , NOW()
    )
    ON CONFLICT ("rider_low_id", "rider_high_id") DO UPDATE
    SET
        "status" = 'blocked'
        , "blocked_by" = me
        , "responded_at" = NOW()
    WHERE "connection"."status" <> 'blocked';        -- first blocker keeps ownership
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_check_in"
(
    p_event UUID
)
RETURNS "public"."event_checkin"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    e  "event";
    c  "event_checkin";
BEGIN
    SELECT *
    INTO e
    FROM "event"
    WHERE "event_id" = p_event;
    IF NOT FOUND
        OR NOT "fn_can_see_event"(p_event, me)
    THEN
        RAISE EXCEPTION 'Event not found';
    END IF;
    IF e."status" NOT IN ('scheduled', 'live') THEN
        RAISE EXCEPTION 'Event is %', e."status";
    END IF;
    IF NOW() < e."starts_at" - INTERVAL '2 hours'
        OR NOW() > COALESCE ( e."ends_at", e."starts_at" ) + INTERVAL '12 hours'
    THEN
        RAISE EXCEPTION 'Check-in is not open right now';
    END IF;
    INSERT INTO "event_checkin"
    (
        "event_id"
        , "rider_id"
    )
    VALUES
    (
        p_event
        , me
    )
    ON CONFLICT DO NOTHING;
    SELECT *
    INTO c
    FROM "event_checkin"
    WHERE
        "event_id" = p_event
        AND "rider_id" = me;
    RETURN c;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_close_org"
(
    p_org UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
BEGIN
    IF "fn_org_role"(p_org, me) IS DISTINCT FROM 'owner' THEN
        RAISE EXCEPTION 'Only the owner can close the crew' USING ERRCODE = '42501';
    END IF;
    UPDATE "org"
    SET
        "status" = 'deleted'
        , "is_listed" = FALSE
    WHERE "org_id" = p_org;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_create_event"
(
    p_event_type_code TEXT
    , p_title TEXT
    , p_starts_at TIMESTAMPTZ
    , p_general_area TEXT
    , p_visibility "public"."event_visibility" DEFAULT 'invite_only'
    , p_host_org_id UUID DEFAULT NULL
    , p_ends_at TIMESTAMPTZ DEFAULT NULL
    , p_description TEXT DEFAULT NULL
    , p_house_rules TEXT DEFAULT NULL
    , p_location_reveal_at TIMESTAMPTZ DEFAULT NULL
    , p_location_requires_rsvp BOOLEAN DEFAULT TRUE
    , p_capacity SMALLINT DEFAULT NULL
    , p_rsvp_closes_at TIMESTAMPTZ DEFAULT NULL
    , p_place_name TEXT DEFAULT NULL
    , p_address TEXT DEFAULT NULL
    , p_latitude NUMERIC DEFAULT NULL
    , p_longitude NUMERIC DEFAULT NULL
    , p_meet_notes TEXT DEFAULT NULL
    , p_route_url TEXT DEFAULT NULL
    , p_spot_id UUID DEFAULT NULL
    , p_publish BOOLEAN DEFAULT TRUE
)
RETURNS "public"."event"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me     UUID := "fn_require_me"();
    v_type SMALLINT;
    s      "spot";
    e      "event";
BEGIN
    SELECT "event_type_id"
    INTO v_type
    FROM "event_type"
    WHERE "code" = p_event_type_code;
    IF v_type IS NULL THEN
        RAISE EXCEPTION 'Unknown event type %', p_event_type_code;
    END IF;

    IF p_host_org_id IS NOT NULL
        AND NOT "fn_is_org_admin"(p_host_org_id, me)
    THEN
        RAISE EXCEPTION 'Only org admins can host events for the org' USING ERRCODE = '42501';
    END IF;
    IF p_visibility = 'org'
        AND p_host_org_id IS NULL
    THEN
        RAISE EXCEPTION 'Crew-only events have to be hosted as a crew';
    END IF;
    IF p_starts_at < NOW() - INTERVAL '1 hour' THEN
        RAISE EXCEPTION 'Start time is in the past';
    END IF;

    -- Using a saved spot? It has to be one you control.
    IF p_spot_id IS NOT NULL THEN
        SELECT *
        INTO s
        FROM "spot"
        WHERE "spot_id" = p_spot_id;
        IF NOT FOUND
            OR NOT
            (
                s."owner_rider_id" = me
                OR
                (
                    s."owner_org_id" IS NOT NULL
                    AND "fn_is_org_admin"(s."owner_org_id", me)
                )
            )
        THEN
            RAISE EXCEPTION 'Spot not found';
        END IF;
    END IF;

    INSERT INTO "event"
    (
        "event_type_id"
        , "host_rider_id"
        , "host_org_id"
        , "title"
        , "description"
        , "house_rules"
        , "general_area"
        , "starts_at"
        , "ends_at"
        , "visibility"
        , "location_reveal_at"
        , "location_requires_rsvp"
        , "status"
        , "capacity"
        , "rsvp_closes_at"
        , "created_by"
    )
    VALUES
    (
        v_type
        , CASE
            WHEN p_host_org_id IS NULL THEN me
          END
        , p_host_org_id
        , p_title
        , p_description
        , p_house_rules
        , p_general_area
        , p_starts_at
        , p_ends_at
        , p_visibility
        , p_location_reveal_at
        , p_location_requires_rsvp
        , CASE
            WHEN p_publish THEN CAST ( 'scheduled' AS "event_status" )
            ELSE 'draft'
          END
        , p_capacity
        , p_rsvp_closes_at
        , me
    )
    RETURNING *
    INTO e;

    IF p_spot_id IS NOT NULL
        OR p_place_name IS NOT NULL
    THEN
        INSERT INTO "event_location"
        (
            "event_id"
            , "spot_id"
            , "place_name"
            , "address"
            , "latitude"
            , "longitude"
            , "meet_notes"
            , "route_url"
        )
        VALUES
        (
            e."event_id"
            , p_spot_id
            , COALESCE ( p_place_name, s."name" )
            , COALESCE ( p_address, s."address" )
            , COALESCE ( p_latitude, s."latitude" )
            , COALESCE ( p_longitude, s."longitude" )
            , COALESCE ( p_meet_notes, s."notes" )
            , p_route_url
        );
    END IF;

    INSERT INTO "event_rsvp"
    (
        "event_id"
        , "rider_id"
        , "response"
    )
    VALUES
    (
        e."event_id"
        , me
        , 'going'
    );
    RETURN e;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_create_org"
(
    p_name TEXT
    , p_slug TEXT
    , p_org_type TEXT DEFAULT 'crew'
    , p_join_policy "public"."join_policy" DEFAULT 'request'
    , p_parent_org_id UUID DEFAULT NULL
    , p_home_area TEXT DEFAULT NULL
)
RETURNS "public"."org"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    o  "org";
BEGIN
    -- Only the parent's owners/admins can hang a crew under it.
    IF p_parent_org_id IS NOT NULL
        AND NOT "fn_is_org_admin"(p_parent_org_id, me)
    THEN
        RAISE EXCEPTION 'Only admins of the parent org can add a crew under it' USING ERRCODE = '42501';
    END IF;
    INSERT INTO "org"
    (
        "name"
        , "slug"
        , "org_type"
        , "join_policy"
        , "parent_org_id"
        , "home_area"
        , "created_by"
    )
    VALUES
    (
        p_name
        , p_slug
        , p_org_type
        , p_join_policy
        , p_parent_org_id
        , p_home_area
        , me
    )
    RETURNING *
    INTO o;
    INSERT INTO "org_member"
    (
        "org_id"
        , "rider_id"
        , "role"
        , "status"
        , "joined_at"
    )
    VALUES
    (
        o."org_id"
        , me
        , 'owner'
        , 'active'
        , NOW()
    );
    RETURN o;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_create_profile"
(
    p_handle TEXT
    , p_attest_18 BOOLEAN
    , p_accept_terms BOOLEAN
    , p_display_name TEXT DEFAULT NULL
    , p_home_area TEXT DEFAULT NULL
)
RETURNS "public"."rider"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    r "rider";
BEGIN
    IF "auth"."uid"() IS NULL THEN
        RAISE EXCEPTION 'Not signed in' USING ERRCODE = '42501';
    END IF;
    IF p_attest_18 IS NOT TRUE THEN
        RAISE EXCEPTION 'LotDaze is for riders 18 and older';
    END IF;
    IF p_accept_terms IS NOT TRUE THEN
        RAISE EXCEPTION 'You need to accept the terms to continue';
    END IF;
    INSERT INTO "rider"
    (
        "auth_subject"
        , "handle"
        , "display_name"
        , "home_area"
        , "age_attested_at"
        , "terms_version"
        , "terms_accepted_at"
    )
    VALUES
    (
        "auth"."uid"()
        , p_handle
        , p_display_name
        , p_home_area
        , NOW()
        , "fn_setting"('terms_version') #>> '{}'
        , NOW()
    )
    RETURNING *
    INTO r;
    RETURN r;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_delete_message"
(
    p_message UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
BEGIN
    UPDATE "message"
    SET "deleted_at" = NOW()
    WHERE
        "message_id" = p_message
        AND "sender_id" = me
        AND "deleted_at" IS NULL;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Message not found';
    END IF;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_event_view_as"
(
    p_event UUID
    , p_audience TEXT
    , p_at TIMESTAMPTZ DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me     UUID := "fn_require_me"();
    e      "event";
    a      RECORD;
    v_at   TIMESTAMPTZ := COALESCE ( p_at, NOW() );
    v_rsvp "rsvp_response" :=
        CASE p_audience
            WHEN 'going' THEN CAST ( 'going' AS "rsvp_response" )
        END;
BEGIN
    SELECT *
    INTO e
    FROM "event"
    WHERE "event_id" = p_event;
    IF NOT FOUND
        OR NOT "fn_can_manage_event"(p_event, me)
    THEN
        RAISE EXCEPTION 'Event not found';
    END IF;
    IF p_audience NOT IN ('stranger', 'friend', 'crew', 'invited', 'going') THEN
        RAISE EXCEPTION 'Unknown audience %', p_audience;
    END IF;

    SELECT *
    INTO a
    FROM "fn_event_access"(
        e
        , p_is_manager => FALSE
        , p_blocked    => FALSE
        , p_banned     => FALSE
        , p_invited    => p_audience IN ('invited', 'going')
        , p_member     => p_audience = 'crew' AND e."host_org_id" IS NOT NULL
        , p_friend     => p_audience = 'friend'
        , p_rsvp       => v_rsvp
        , p_at         => v_at
    );

    RETURN JSONB_BUILD_OBJECT('audience', p_audience, 'at', v_at, 'rsvp', v_rsvp,
                              'sees_event', a."sees_event", 'sees_spot', a."sees_spot", 'reason', a."reason");
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_events_near"
(
    p_lat NUMERIC
    , p_lng NUMERIC
    , p_miles INTEGER DEFAULT 25
)
RETURNS TABLE
(
    "event_id" UUID
    , "distance_miles" INTEGER
    , "area_label" TEXT
    , "card" JSONB
)
LANGUAGE plpgsql
STABLE
SET search_path = public, private
AS $$
DECLARE
    v_lat   NUMERIC := ROUND(p_lat, 2);                  -- ~1 km: never finer than this
    v_lng   NUMERIC := ROUND(p_lng, 2);
    v_miles INTEGER := LEAST(GREATEST(COALESCE ( p_miles, 25 ), 1), 500);
    v_dlat  NUMERIC;
    v_dlng  NUMERIC;
BEGIN
    IF v_lat IS NULL
        OR v_lng IS NULL
        OR v_lat NOT BETWEEN -90 AND 90
        OR v_lng NOT BETWEEN -180 AND 180
    THEN
        RAISE EXCEPTION 'Invalid location';
    END IF;
    v_dlat := v_miles / 69.0;
    v_dlng := v_miles / GREATEST(69.0 * COS(RADIANS(CAST ( v_lat AS FLOAT8 ))), 1);
    RETURN QUERY
    SELECT
        "vw_upcoming_events"."event_id"
        , GREATEST(CAST ( ROUND("fn_miles"(v_lat, v_lng, "place"."latitude", "place"."longitude")) AS INTEGER ), 1)
        , "place"."name" || ', ' || "place"."state"
        , TO_JSONB("vw_upcoming_events")
    FROM
        "vw_upcoming_events"
        INNER JOIN "event" ON "event"."event_id" = "vw_upcoming_events"."event_id"
        INNER JOIN "place" ON "place"."place_id" = "event"."area_place_id"
    WHERE
        "place"."latitude" BETWEEN v_lat - v_dlat AND v_lat + v_dlat          -- index-friendly box first
        AND "place"."longitude" BETWEEN v_lng - v_dlng AND v_lng + v_dlng
        AND "fn_miles"(v_lat, v_lng, "place"."latitude", "place"."longitude") <= v_miles      -- then the true circle
    ORDER BY
        "vw_upcoming_events"."starts_at"
        , 2;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_events_near_home"
(
    p_miles INTEGER DEFAULT 25
)
RETURNS TABLE
(
    "event_id" UUID
    , "distance_miles" INTEGER
    , "area_label" TEXT
    , "card" JSONB
)
LANGUAGE plpgsql
STABLE
SET search_path = public, private
AS $$
DECLARE
    v_home INTEGER;
BEGIN
    SELECT "home_place_id"
    INTO v_home
    FROM "vw_me";
    IF v_home IS NULL THEN
        RAISE EXCEPTION 'Set your home city first' USING HINT = 'home_city_required';
    END IF;
    RETURN QUERY
    SELECT *
    FROM "fn_events_near_place"(v_home, p_miles);
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_events_near_place"
(
    p_place_id INTEGER
    , p_miles INTEGER DEFAULT 25
)
RETURNS TABLE
(
    "event_id" UUID
    , "distance_miles" INTEGER
    , "area_label" TEXT
    , "card" JSONB
)
LANGUAGE plpgsql
STABLE
SET search_path = public, private
AS $$
DECLARE
    pl "place";
BEGIN
    SELECT *
    INTO pl
    FROM "place"
    WHERE "place_id" = p_place_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown place';
    END IF;
    RETURN QUERY
    SELECT *
    FROM "fn_events_near"(pl."latitude", pl."longitude", p_miles);
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_file_event_report"
(
    p_event UUID
    , p_attendance_estimate INTEGER
    , p_lot_left_clean BOOLEAN DEFAULT NULL
    , p_incident_count SMALLINT DEFAULT 0
    , p_incident_summary TEXT DEFAULT NULL
    , p_police_contact TEXT DEFAULT 'none'
    , p_notes TEXT DEFAULT NULL
)
RETURNS "public"."event_report"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    e  "event";
    r  "event_report";
BEGIN
    SELECT *
    INTO e
    FROM "event"
    WHERE "event_id" = p_event
    FOR UPDATE;
    IF NOT FOUND
        OR NOT "fn_can_manage_event"(p_event, me)
    THEN
        RAISE EXCEPTION 'Only hosts can file the after-event report' USING ERRCODE = '42501';
    END IF;
    IF NOW() < e."starts_at" THEN
        RAISE EXCEPTION 'The event has not started yet';
    END IF;
    IF e."status" IN ('canceled', 'postponed', 'draft') THEN
        RAISE EXCEPTION 'Event is %', e."status";
    END IF;

    INSERT INTO "event_report"
    (
        "event_id"
        , "filed_by"
        , "attendance_estimate"
        , "lot_left_clean"
        , "incident_count"
        , "incident_summary"
        , "police_contact"
        , "notes"
    )
    VALUES
    (
        p_event
        , me
        , p_attendance_estimate
        , p_lot_left_clean
        , COALESCE ( p_incident_count, 0 )
        , p_incident_summary
        , COALESCE ( p_police_contact, 'none' )
        , p_notes
    )
    ON CONFLICT ("event_id") DO UPDATE
    SET
        "attendance_estimate" = EXCLUDED."attendance_estimate"
        , "lot_left_clean" = EXCLUDED."lot_left_clean"
        , "incident_count" = EXCLUDED."incident_count"
        , "incident_summary" = EXCLUDED."incident_summary"
        , "police_contact" = EXCLUDED."police_contact"
        , "notes" = EXCLUDED."notes"
    RETURNING *
    INTO r;

    UPDATE "event"
    SET "status" = 'completed'
    WHERE "event_id" = p_event;
    RETURN r;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_find_rider"
(
    p_handle TEXT
)
RETURNS TABLE
(
    "rider_id" UUID
    , "handle" TEXT
    , "display_name" TEXT
    , "avatar_url" TEXT
    , "relation" TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        "rider"."rider_id"
        , CAST ( "rider"."handle" AS TEXT )
        , "rider"."display_name"
        , "rider"."avatar_url"
        , "fn_relation"("fn_require_me"(), "rider"."rider_id")
    FROM "rider"
    WHERE
        "rider"."handle" = CAST ( BTRIM(LTRIM(p_handle, '@')) AS CITEXT )
        AND "rider"."status" = 'active'
        AND NOT "fn_is_blocked"("rider"."rider_id", "fn_require_me"());
$$;

CREATE OR REPLACE FUNCTION "public"."fn_invite_to_event"
(
    p_event UUID
    , p_rider UUID DEFAULT NULL
    , p_org UUID DEFAULT NULL
)
RETURNS "public"."event_invite"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    e  "event";
    i  "event_invite";
BEGIN
    IF NUM_NONNULLS(p_rider, p_org) <> 1 THEN
        RAISE EXCEPTION 'Invite exactly one rider or one org';
    END IF;
    SELECT *
    INTO e
    FROM "event"
    WHERE "event_id" = p_event;
    IF NOT FOUND
        OR NOT "fn_can_see_event"(p_event, me)
    THEN
        RAISE EXCEPTION 'Event not found';
    END IF;

    IF NOT "fn_can_manage_event"(p_event, me)
        AND NOT
        (
            e."visibility" = 'public'
            AND EXISTS
            (
                SELECT 1
                FROM "event_rsvp"
                WHERE
                    "event_id" = p_event
                    AND "rider_id" = me
                    AND "response" = 'going'
            )
        )
    THEN
        RAISE EXCEPTION 'Only the host can invite people to this event' USING ERRCODE = '42501';
    END IF;
    IF p_rider IS NOT NULL
        AND
        (
            p_rider = me
            OR "fn_is_blocked"(me, p_rider)
        )
    THEN
        RAISE EXCEPTION 'Rider not found';
    END IF;
    -- Only an org's own admins can invite the whole org.
    IF p_org IS NOT NULL
        AND NOT "fn_is_org_admin"(p_org, me)
    THEN
        RAISE EXCEPTION 'Only that crew''s admins can invite the whole crew' USING ERRCODE = '42501';
    END IF;

    IF p_rider IS NOT NULL THEN
        INSERT INTO "event_invite"
        (
            "event_id"
            , "invited_rider_id"
            , "invited_by"
        )
        VALUES
        (
            p_event
            , p_rider
            , me
        )
        ON CONFLICT ("event_id", "invited_rider_id") WHERE "invited_rider_id" IS NOT NULL
        DO UPDATE
        SET
            "status" = 'sent'
            , "invited_by" = me
        WHERE "event_invite"."status" = 'revoked'
        RETURNING *
        INTO i;
    ELSE
        INSERT INTO "event_invite"
        (
            "event_id"
            , "invited_org_id"
            , "invited_by"
        )
        VALUES
        (
            p_event
            , p_org
            , me
        )
        ON CONFLICT ("event_id", "invited_org_id") WHERE "invited_org_id" IS NOT NULL
        DO UPDATE
        SET
            "status" = 'sent'
            , "invited_by" = me
        WHERE "event_invite"."status" = 'revoked'
        RETURNING *
        INTO i;
    END IF;
    RETURN i;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_invite_to_org"
(
    p_org UUID
    , p_rider UUID
)
RETURNS "public"."org_member"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    m  "org_member";
BEGIN
    IF NOT "fn_is_org_admin"(p_org, me) THEN
        RAISE EXCEPTION 'Only org admins can invite' USING ERRCODE = '42501';
    END IF;
    IF "fn_is_blocked"(me, p_rider) THEN
        RAISE EXCEPTION 'Rider not found';
    END IF;

    INSERT INTO "org_member"
    (
        "org_id"
        , "rider_id"
        , "status"
        , "invited_by"
    )
    VALUES
    (
        p_org
        , p_rider
        , 'invited'
        , me
    )
    ON CONFLICT ("org_id", "rider_id") DO UPDATE
    SET
        "status" =
            CASE
                WHEN "org_member"."status" = 'requested' THEN CAST ( 'active' AS "member_status" )
                WHEN "org_member"."status" IN ('left', 'removed') THEN 'invited'
                ELSE "org_member"."status"      -- active/banned/invited unchanged
            END
        , "joined_at" =
            CASE
                WHEN "org_member"."status" = 'requested' THEN NOW()
                ELSE "org_member"."joined_at"
            END
        , "invited_by" = me
    RETURNING *
    INTO m;
    RETURN m;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_join_org"
(
    p_org UUID
)
RETURNS "public"."org_member"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me  UUID := "fn_require_me"();
    o   "org";
    m   "org_member";
BEGIN
    SELECT *
    INTO o
    FROM "org"
    WHERE
        "org_id" = p_org
        AND "status" = 'active';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Org not found';
    END IF;

    SELECT *
    INTO m
    FROM "org_member"
    WHERE
        "org_id" = p_org
        AND "rider_id" = me
    FOR UPDATE;
    IF FOUND THEN
        IF m."status" = 'banned' THEN
            RAISE EXCEPTION 'Org not found';
        END IF;
        IF m."status" IN ('active', 'requested') THEN
            RETURN m;
        END IF;
        IF m."status" = 'invited' THEN
            UPDATE "org_member"
            SET
                "status" = 'active'
                , "joined_at" = NOW()
            WHERE "org_member_id" = m."org_member_id"
            RETURNING *
            INTO m;
            RETURN m;
        END IF;
        -- left / removed: fall through and re-apply under current policy
    END IF;

    IF o."join_policy" = 'invite_only' THEN
        RAISE EXCEPTION 'This org is invite only';
    END IF;

    INSERT INTO "org_member"
    (
        "org_id"
        , "rider_id"
        , "role"
        , "status"
        , "joined_at"
    )
    VALUES
    (
        p_org
        , me
        , 'member'
        , CASE
            WHEN o."join_policy" = 'open' THEN CAST ( 'active' AS "member_status" )
            ELSE 'requested'
          END
        , CASE
            WHEN o."join_policy" = 'open' THEN NOW()
          END
    )
    ON CONFLICT ("org_id", "rider_id") DO UPDATE
    SET
        "status" = EXCLUDED."status"
        , "role" = 'member'
        , "joined_at" = EXCLUDED."joined_at"
    RETURNING *
    INTO m;
    RETURN m;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_leave_org"
(
    p_org UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
BEGIN
    IF "fn_org_role"(p_org, me) = 'owner' THEN
        RAISE EXCEPTION 'Hand ownership to another member before leaving';
    END IF;
    UPDATE "org_member"
    SET
        "status" = 'left'
        , "role" = 'member'
    WHERE
        "org_id" = p_org
        AND "rider_id" = me
        AND "status" IN ('active', 'invited', 'requested');
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_mark_read"
(
    p_conv UUID
)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, private
AS $$
    UPDATE "conversation_member"
    SET "last_read_at" = NOW()
    WHERE
        "conversation_id" = p_conv
        AND "rider_id" = "fn_require_me"();
$$;

CREATE OR REPLACE FUNCTION "public"."fn_my_rider_code"()
RETURNS TABLE
(
    "code" TEXT
    , "expires_at" TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    rc "rider_code";
BEGIN
    DELETE FROM "rider_code"
    WHERE "rider_code"."expires_at" < NOW() - INTERVAL '1 day';
    SELECT *
    INTO rc
    FROM "rider_code"
    WHERE
        "rider_code"."rider_id" = me
        AND "rider_code"."expires_at" > NOW() + INTERVAL '60 seconds'
    ORDER BY
        "rider_code"."expires_at" DESC
    LIMIT 1;
    IF NOT FOUND THEN
        INSERT INTO "rider_code"
        (
            "code"
            , "rider_id"
            , "expires_at"
        )
        VALUES
        (
            REPLACE(CAST ( GEN_RANDOM_UUID() AS TEXT ), '-', '')
            , me
            , NOW() + INTERVAL '3 minutes'
        )
        RETURNING *
        INTO rc;
    END IF;
    RETURN QUERY
    SELECT
        rc."code"
        , rc."expires_at";
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_answer_migration"
(
    p_migration UUID
    , p_confirm BOOLEAN
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    m  "pbs"."migration";
BEGIN
    SELECT *
    INTO m
    FROM "pbs"."migration"
    WHERE "migration_id" = p_migration
    FOR UPDATE;
    IF NOT FOUND
        OR m."status" <> 'pending'
        OR m."from_rider" <> me
    THEN
        RAISE EXCEPTION 'No pending migration for your profile';
    END IF;
    IF p_confirm THEN
        PERFORM "pbs"."fn_complete_migration"(p_migration, 'migration_confirmed', me);
    ELSE
        UPDATE "pbs"."migration"
        SET
            "status" = 'rejected'
            , "decided_by" = me
            , "closed_at" = NOW()
            , "decision_note" = 'declined by current account'
        WHERE "migration_id" = p_migration;
        PERFORM "pbs"."fn_notify"(m."to_rider", 'pbs_migration_rejected', JSONB_BUILD_OBJECT('migration_id', p_migration));
    END IF;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_cancel_migration"
(
    p_migration UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pbs
AS $$
DECLARE
    me UUID := "fn_require_me"();
BEGIN
    UPDATE "pbs"."migration"
    SET
        "status" = 'canceled'
        , "closed_at" = NOW()
    WHERE
        "migration_id" = p_migration
        AND "to_rider" = me
        AND "status" = 'pending';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No pending request of yours with that id';
    END IF;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_catalog"()
RETURNS TABLE
(
    "vibe_code" TEXT
    , "vibe" TEXT
    , "code" TEXT
    , "name" TEXT
    , "description" TEXT
    , "kind" TEXT
    , "season_label" TEXT
    , "available_from" DATE
    , "available_until" DATE
    , "evidence_guidance" TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
    SELECT
        "vibe"."code"
        , "vibe"."name"
        , "accomplishment"."code"
        , "accomplishment"."name"
        , "accomplishment"."description"
        , "accomplishment"."kind"
        , "accomplishment"."season_label"
        , "accomplishment"."available_from"
        , "accomplishment"."available_until"
        , "accomplishment"."evidence_guidance"
    FROM
        "pbs"."accomplishment"
        INNER JOIN "pbs"."vibe" ON "vibe"."vibe_id" = "accomplishment"."vibe_id"
    WHERE "accomplishment"."status" = 'active'
    ORDER BY
        "vibe"."sort_order"
        , "accomplishment"."sort_order"
        , "accomplishment"."code";
$$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_challenge"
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
    me   UUID := "fn_require_me"();
    v_id UUID;
BEGIN
    IF NOT EXISTS
    (
        SELECT 1
        FROM "pbs"."award"
        WHERE "award_id" = p_award
    )
    THEN
        RAISE EXCEPTION 'Award not found';
    END IF;
    INSERT INTO "pbs"."challenge"
    (
        "award_id"
        , "raised_by"
        , "reason"
        , "evidence_url"
    )
    VALUES
    (
        p_award
        , me
        , p_reason
        , p_evidence_url
    )
    RETURNING "challenge_id"
    INTO v_id;
    RETURN v_id;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_claim_holder"
(
    p_public_code TEXT
    , p_claim_code TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    h  "pbs"."holder";
BEGIN
    IF "pbs"."fn_holder_of"(me) IS NOT NULL THEN
        RAISE EXCEPTION 'You already have a Proper BoltStack profile linked';
    END IF;
    SELECT *
    INTO h
    FROM "pbs"."holder"
    WHERE "public_code" = UPPER(BTRIM(p_public_code))
    FOR UPDATE;
    IF NOT FOUND
        OR h."claim_code_hash" IS NULL
        OR h."claim_code_hash" <> "pbs"."fn_hash_claim"(p_claim_code)
        OR "pbs"."fn_rider_of"(h."holder_id") IS NOT NULL
    THEN
        RAISE EXCEPTION 'Code not valid';                      -- one message for every failure
    END IF;
    INSERT INTO "pbs"."holder_link"
    (
        "holder_id"
        , "rider_id"
        , "link_method"
    )
    VALUES
    (
        h."holder_id"
        , me
        , 'claim_code'
    );
    UPDATE "pbs"."holder"
    SET "claim_code_hash" = NULL
    WHERE "holder_id" = h."holder_id";   -- single use
    RETURN h."holder_id";
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_create_my_holder"
(
    p_display_name TEXT
)
RETURNS TABLE
(
    "holder_id" UUID
    , "public_code" TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    h  "pbs"."holder";
BEGIN
    IF "pbs"."fn_holder_of"(me) IS NOT NULL THEN
        RAISE EXCEPTION 'You already have a Proper BoltStack profile linked';
    END IF;
    INSERT INTO "pbs"."holder"
    (
        "public_code"
        , "display_name"
        , "created_via"
        , "created_by"
    )
    VALUES
    (
        "pbs"."fn_new_code"('PB-', 8)
        , p_display_name
        , 'self'
        , me
    )
    RETURNING *
    INTO h;
    INSERT INTO "pbs"."holder_link"
    (
        "holder_id"
        , "rider_id"
        , "link_method"
    )
    VALUES
    (
        h."holder_id"
        , me
        , 'self_created'
    );
    RETURN QUERY
    SELECT
        h."holder_id"
        , h."public_code";
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_decide_migration"
(
    p_migration UUID
    , p_approve BOOLEAN
    , p_note TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    m  "pbs"."migration";
BEGIN
    IF NOT "pbs"."fn_has_role"(me, CAST ( "pbs"."fn_setting"('migration_admin_role') #>> '{}' AS "pbs"."staff_role" )) THEN
        RAISE EXCEPTION 'Not allowed to decide migrations' USING ERRCODE = '42501';
    END IF;
    SELECT *
    INTO m
    FROM "pbs"."migration"
    WHERE "migration_id" = p_migration
    FOR UPDATE;
    IF NOT FOUND
        OR m."status" <> 'pending'
        OR m."method" <> 'admin_review'
    THEN
        RAISE EXCEPTION 'No pending admin-review migration with that id';
    END IF;
    IF me IN (m."from_rider", m."to_rider") THEN
        RAISE EXCEPTION 'You cannot decide your own migration';
    END IF;
    IF p_approve THEN
        IF NOW() < m."eligible_at" THEN
            RAISE EXCEPTION 'Waiting period runs until %', m."eligible_at";
        END IF;
        UPDATE "pbs"."migration"
        SET "decision_note" = p_note
        WHERE "migration_id" = p_migration;
        PERFORM "pbs"."fn_complete_migration"(p_migration, 'migration_admin', me);
    ELSE
        UPDATE "pbs"."migration"
        SET
            "status" = 'rejected'
            , "decided_by" = me
            , "decision_note" = p_note
            , "closed_at" = NOW()
        WHERE "migration_id" = p_migration;
        PERFORM "pbs"."fn_notify"(m."to_rider", 'pbs_migration_rejected', JSONB_BUILD_OBJECT('migration_id', p_migration));
    END IF;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_grant_role"
(
    p_rider UUID
    , p_role TEXT
    , p_grant BOOLEAN DEFAULT TRUE
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
BEGIN
    IF NOT "pbs"."fn_has_role"(me, 'pbs_admin') THEN
        RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501';
    END IF;
    IF p_grant THEN
        INSERT INTO "pbs"."staff"
        (
            "rider_id"
            , "role"
            , "granted_by"
        )
        VALUES
        (
            p_rider
            , CAST ( p_role AS "pbs"."staff_role" )
            , me
        )
        ON CONFLICT ("rider_id", "role") DO UPDATE
        SET
            "revoked_at" = NULL
            , "granted_by" = me
            , "granted_at" = NOW();
    ELSE
        UPDATE "pbs"."staff"
        SET "revoked_at" = NOW()
        WHERE
            "rider_id" = p_rider
            AND "role" = CAST ( p_role AS "pbs"."staff_role" );
    END IF;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_holder_stack"
(
    p_holder_code TEXT
)
RETURNS TABLE
(
    "holder_name" TEXT
    , "accomplishment_code" TEXT
    , "accomplishment" TEXT
    , "vibe" TEXT
    , "serial" TEXT
    , "stamped_at" TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
    SELECT
        "holder_name"
        , "accomplishment_code"
        , "accomplishment"
        , "vibe"
        , "serial"
        , "stamped_at"
    FROM "pbs"."vw_award_status"
    WHERE
        "holder_code" = UPPER(BTRIM(p_holder_code))
        AND "stage" = 'proper'
    ORDER BY
        "stamped_at";
$$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_ledger_head"()
RETURNS TABLE
(
    "seq" BIGINT
    , "entry_hash" TEXT
    , "recorded_at" TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
    SELECT
        "seq"
        , "entry_hash"
        , "recorded_at"
    FROM "pbs"."ledger"
    ORDER BY
        "seq" DESC
    LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_log_award"
(
    p_accomplishment_code TEXT
    , p_performed_at TIMESTAMPTZ
    , p_evidence_kind TEXT DEFAULT 'eyewitness'
    , p_evidence_url TEXT DEFAULT NULL
    , p_for_holder_code TEXT DEFAULT NULL
    , p_event_id UUID DEFAULT NULL
    , p_area TEXT DEFAULT NULL
    , p_note TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    me        UUID := "fn_require_me"();
    my_holder UUID := "pbs"."fn_holder_of"(me);
    v_holder  UUID;
    ac        "pbs"."accomplishment";
    v_award   UUID;
BEGIN
    IF p_for_holder_code IS NULL THEN
        IF my_holder IS NULL THEN
            RAISE EXCEPTION 'Create your Proper BoltStack profile first';
        END IF;
        v_holder := my_holder;
    ELSE
        SELECT "holder_id"
        INTO v_holder
        FROM "pbs"."holder"
        WHERE
            "public_code" = UPPER(BTRIM(p_for_holder_code))
            AND "status" = 'active';
        IF v_holder IS NULL THEN
            RAISE EXCEPTION 'Holder not found';
        END IF;
        -- Logging for someone else: you need your own profile (you become a witness), or be staff.
        IF my_holder IS NULL
            AND NOT "pbs"."fn_has_role"(me, 'stamper')
        THEN
            RAISE EXCEPTION 'Create your Proper BoltStack profile to log for a friend';
        END IF;
    END IF;

    SELECT *
    INTO ac
    FROM "pbs"."accomplishment"
    WHERE "code" = UPPER(BTRIM(p_accomplishment_code));
    IF NOT FOUND
        OR ac."status" <> 'active'
    THEN
        RAISE EXCEPTION 'Unknown accomplishment';
    END IF;
    IF p_performed_at > NOW() + INTERVAL '1 hour' THEN
        RAISE EXCEPTION 'That is in the future';
    END IF;
    IF
    (
        ac."available_from" IS NOT NULL
        AND CAST ( p_performed_at AS DATE ) < ac."available_from"
    )
    OR
    (
        ac."available_until" IS NOT NULL
        AND CAST ( p_performed_at AS DATE ) > ac."available_until"
    )
    THEN
        RAISE EXCEPTION '% was only available % to %', ac."name", ac."available_from", ac."available_until";
    END IF;
    IF EXISTS
    (
        SELECT 1
        FROM "pbs"."vw_award_status"
        WHERE
            "holder_id" = v_holder
            AND "accomplishment_code" = ac."code"
            AND "stage" <> 'voided'
    )
    THEN
        RAISE EXCEPTION 'Already logged for this holder';
    END IF;

    INSERT INTO "pbs"."award"
    (
        "holder_id"
        , "accomplishment_id"
        , "performed_at"
        , "event_id"
        , "area"
        , "evidence_kind"
        , "evidence_url"
        , "note"
        , "logged_by"
    )
    VALUES
    (
        v_holder
        , ac."accomplishment_id"
        , p_performed_at
        , p_event_id
        , p_area
        , p_evidence_kind
        , p_evidence_url
        , p_note
        , me
    )
    RETURNING "award_id"
    INTO v_award;

    -- Logged it for someone else with your own profile -> you're a witness.
    IF my_holder IS NOT NULL
        AND my_holder <> v_holder
    THEN
        INSERT INTO "pbs"."award_witness"
        (
            "award_id"
            , "witness_holder_id"
            , "entered_via"
            , "recorded_by"
        )
        VALUES
        (
            v_award
            , my_holder
            , 'app'
            , me
        );
    END IF;
    RETURN v_award;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_me"()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private, pbs
AS $$
    WITH "Me" AS
    (
        SELECT "fn_require_me"() "id"
    )
    , "MyHolder" AS
    (
        SELECT
            "holder".*
            , "holder_link"."linked_at"
            , "holder_link"."link_method"
        FROM
            "Me"
            INNER JOIN "pbs"."holder_link" ON "holder_link"."rider_id" = "Me"."id"
                AND "holder_link"."unlinked_at" IS NULL
            INNER JOIN "pbs"."holder" ON "holder"."holder_id" = "holder_link"."holder_id"
    )
    SELECT JSONB_BUILD_OBJECT(
        'holder'
        ,
        (
            SELECT JSONB_BUILD_OBJECT(
                'code', "MyHolder"."public_code"
                , 'name', "MyHolder"."display_name"
                , 'linked_at', "MyHolder"."linked_at"
                , 'link_method', "MyHolder"."link_method"
                , 'status', "MyHolder"."status"
            )
            FROM "MyHolder"
        )
        , 'counts'
        ,
        (
            SELECT JSONB_BUILD_OBJECT(
                'proper', COUNT(*) FILTER (WHERE "vw_award_status"."stage" = 'proper')
                , 'witnessed', COUNT(*) FILTER (WHERE "vw_award_status"."stage" = 'witnessed')
                , 'logged', COUNT(*) FILTER (WHERE "vw_award_status"."stage" = 'logged')
            )
            FROM "pbs"."vw_award_status"
            WHERE "vw_award_status"."holder_id" = (SELECT "holder_id" FROM "MyHolder")
        )
        , 'roles'
        , COALESCE (
            (
                SELECT JSONB_AGG("staff"."role")
                FROM
                    "pbs"."staff"
                    , "Me"
                WHERE
                    "staff"."rider_id" = "Me"."id"
                    AND "staff"."revoked_at" IS NULL
            )
            , CAST ( '[]' AS JSONB ) )
        -- Someone asked to move MY holder to their account: I answer.
        , 'to_answer'
        , COALESCE (
            (
                SELECT JSONB_AGG(
                    JSONB_BUILD_OBJECT(
                        'migration_id', "migration"."migration_id"
                        , 'method', "migration"."method"
                        , 'requested_at', "migration"."requested_at"
                        , 'to_handle', "rider"."handle"
                    )
                    ORDER BY "migration"."requested_at"
                )
                FROM
                    "pbs"."migration"
                    INNER JOIN "rider" ON "rider"."rider_id" = "migration"."to_rider"
                    , "Me"
                WHERE
                    "migration"."from_rider" = "Me"."id"
                    AND "migration"."status" = 'pending'
            )
            , CAST ( '[]' AS JSONB ) )
        -- I asked to move a holder to this account.
        , 'my_request'
        ,
        (
            SELECT JSONB_BUILD_OBJECT(
                'migration_id', "migration"."migration_id"
                , 'holder_code', "holder"."public_code"
                , 'method', "migration"."method"
                , 'status', "migration"."status"
                , 'eligible_at', "migration"."eligible_at"
                , 'requested_at', "migration"."requested_at"
            )
            FROM
                "pbs"."migration"
                INNER JOIN "pbs"."holder" ON "holder"."holder_id" = "migration"."holder_id"
                , "Me"
            WHERE "migration"."to_rider" = "Me"."id"
            ORDER BY
                "migration"."requested_at" DESC
            LIMIT 1
        )
    );
$$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_my_awards"()
RETURNS TABLE
(
    "award_id" UUID
    , "accomplishment_code" TEXT
    , "accomplishment" TEXT
    , "vibe" TEXT
    , "stage" TEXT
    , "witness_count" BIGINT
    , "witnesses_required" SMALLINT
    , "serial" TEXT
    , "performed_at" TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
    SELECT
        "award_id"
        , "accomplishment_code"
        , "accomplishment"
        , "vibe"
        , "stage"
        , "witness_count"
        , "witnesses_required"
        , "serial"
        , "performed_at"
    FROM "pbs"."vw_award_status"
    WHERE "holder_id" = "pbs"."fn_holder_of"("fn_require_me"())
    ORDER BY
        "performed_at" DESC;
$$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_rename_my_holder"
(
    p_display_name TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pbs
AS $$
DECLARE
    me       UUID := "fn_require_me"();
    v_holder UUID := "pbs"."fn_holder_of"(me);
BEGIN
    IF v_holder IS NULL THEN
        RAISE EXCEPTION 'No Proper BoltStack profile linked';
    END IF;
    UPDATE "pbs"."holder"
    SET "display_name" = BTRIM(p_display_name)
    WHERE "holder_id" = v_holder;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_request_migration"
(
    p_holder_code TEXT
    , p_method TEXT
    , p_witness_code TEXT DEFAULT NULL
    , p_witness_statement TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    me        UUID := "fn_require_me"();
    v_holder  UUID;
    v_from    UUID;
    v_witness UUID;
    v_id      UUID;
BEGIN
    IF "pbs"."fn_holder_of"(me) IS NOT NULL THEN
        RAISE EXCEPTION 'This account already has a Proper BoltStack profile linked';
    END IF;
    SELECT "holder_id"
    INTO v_holder
    FROM "pbs"."holder"
    WHERE "public_code" = UPPER(BTRIM(p_holder_code));
    v_from := "pbs"."fn_rider_of"(v_holder);
    IF v_holder IS NULL
        OR v_from IS NULL
    THEN
        RAISE EXCEPTION 'Holder not found or not linked to an account (use its claim code instead)';
    END IF;
    IF p_method = 'admin_review' THEN
        SELECT "holder_id"
        INTO v_witness
        FROM "pbs"."holder"
        WHERE "public_code" = UPPER(BTRIM(p_witness_code));
        IF v_witness IS NULL
            OR v_witness = v_holder
            OR NULLIF ( BTRIM(p_witness_statement), '' ) IS NULL
        THEN
            RAISE EXCEPTION 'Admin review needs another holder as a witness, and their statement';
        END IF;
    ELSIF p_method <> 'old_account_confirm' THEN
        RAISE EXCEPTION 'Unknown method';
    END IF;

    INSERT INTO "pbs"."migration"
    (
        "holder_id"
        , "from_rider"
        , "to_rider"
        , "method"
        , "witness_holder_id"
        , "witness_statement"
        , "eligible_at"
    )
    VALUES
    (
        v_holder
        , v_from
        , me
        , p_method
        , v_witness
        , p_witness_statement
        , CASE
            WHEN p_method = 'admin_review'
                THEN NOW() + MAKE_INTERVAL(days => CAST ( "pbs"."fn_setting"('migration_admin_wait_days') #>> '{}' AS INT ))
          END
    )
    RETURNING "migration_id"
    INTO v_id;

    PERFORM "pbs"."fn_notify"(v_from, 'pbs_migration_requested',
        JSONB_BUILD_OBJECT('migration_id', v_id, 'method', p_method));
    RETURN v_id;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_rule_challenge"
(
    p_challenge UUID
    , p_uphold BOOLEAN
    , p_ruling TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    c  "pbs"."challenge";
BEGIN
    IF NOT "pbs"."fn_has_role"(me, 'pbs_admin') THEN
        RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501';
    END IF;
    SELECT *
    INTO c
    FROM "pbs"."challenge"
    WHERE "challenge_id" = p_challenge
    FOR UPDATE;
    IF NOT FOUND
        OR c."status" <> 'open'
    THEN
        RAISE EXCEPTION 'No open challenge with that id';
    END IF;
    IF NULLIF ( BTRIM(p_ruling), '' ) IS NULL THEN
        RAISE EXCEPTION 'Write the ruling';
    END IF;
    UPDATE "pbs"."challenge"
    SET
        "status" =
            CASE
                WHEN p_uphold THEN 'upheld'
                ELSE 'dismissed'
            END
        , "ruling" = p_ruling
        , "ruled_by" = me
        , "ruled_at" = NOW()
    WHERE "challenge_id" = p_challenge;
    IF p_uphold THEN
        INSERT INTO "pbs"."void"
        (
            "award_id"
            , "challenge_id"
            , "voided_by"
        )
        VALUES
        (
            c."award_id"
            , c."challenge_id"
            , me
        )
        ON CONFLICT DO NOTHING;
    END IF;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_staff_create_holder"
(
    p_display_name TEXT
)
RETURNS TABLE
(
    "holder_id" UUID
    , "public_code" TEXT
    , "claim_code" TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    me      UUID := "fn_require_me"();
    h       "pbs"."holder";
    v_claim TEXT := "pbs"."fn_new_code"('', 10);
BEGIN
    IF NOT "pbs"."fn_has_role"(me, 'stamper') THEN
        RAISE EXCEPTION 'PBS staff only' USING ERRCODE = '42501';
    END IF;
    INSERT INTO "pbs"."holder"
    (
        "public_code"
        , "display_name"
        , "claim_code_hash"
        , "created_via"
        , "created_by"
    )
    VALUES
    (
        "pbs"."fn_new_code"('PB-', 8)
        , p_display_name
        , "pbs"."fn_hash_claim"(v_claim)
        , 'staff'
        , me
    )
    RETURNING *
    INTO h;
    RETURN QUERY
    SELECT
        h."holder_id"
        , h."public_code"
        , v_claim;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_staff_record_witness"
(
    p_award UUID
    , p_witness_code TEXT
    , p_statement TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    me        UUID := "fn_require_me"();
    v_witness UUID;
    s         RECORD;
BEGIN
    IF NOT "pbs"."fn_has_role"(me, 'stamper') THEN
        RAISE EXCEPTION 'PBS staff only' USING ERRCODE = '42501';
    END IF;
    SELECT "holder_id"
    INTO v_witness
    FROM "pbs"."holder"
    WHERE "public_code" = UPPER(BTRIM(p_witness_code));
    IF v_witness IS NULL THEN
        RAISE EXCEPTION 'Witness holder not found';
    END IF;
    SELECT *
    INTO s
    FROM "pbs"."vw_award_status"
    WHERE "award_id" = p_award;
    IF NOT FOUND
        OR s."stage" = 'voided'
    THEN
        RAISE EXCEPTION 'Award not found';
    END IF;
    IF s."holder_id" = v_witness THEN
        RAISE EXCEPTION 'A holder cannot witness their own accomplishment';
    END IF;
    IF NULLIF ( BTRIM(p_statement), '' ) IS NULL THEN
        RAISE EXCEPTION 'Record what the witness said';
    END IF;
    INSERT INTO "pbs"."award_witness"
    (
        "award_id"
        , "witness_holder_id"
        , "statement"
        , "entered_via"
        , "recorded_by"
    )
    VALUES
    (
        p_award
        , v_witness
        , p_statement
        , 'staff_entry'
        , me
    )
    ON CONFLICT DO NOTHING;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_stamp"
(
    p_award UUID
    , p_serial TEXT
    , p_material TEXT DEFAULT 'steel'
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    s  RECORD;
BEGIN
    IF NOT "pbs"."fn_has_role"(me, 'stamper') THEN
        RAISE EXCEPTION 'Stampers only' USING ERRCODE = '42501';
    END IF;
    SELECT *
    INTO s
    FROM "pbs"."vw_award_status"
    WHERE "award_id" = p_award;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Award not found';
    END IF;
    IF s."holder_id" = "pbs"."fn_holder_of"(me) THEN
        RAISE EXCEPTION 'You cannot stamp your own proper';
    END IF;
    IF s."stage" = 'proper' THEN
        RAISE EXCEPTION 'Already stamped (serial %)', s."serial";
    END IF;
    IF s."stage" = 'voided' THEN
        RAISE EXCEPTION 'This award was voided';
    END IF;
    IF s."stage" = 'logged' THEN
        RAISE EXCEPTION 'Needs % witness(es) before stamping; has %', s."witnesses_required", s."witness_count";
    END IF;
    INSERT INTO "pbs"."proper"
    (
        "award_id"
        , "serial"
        , "stamper_id"
        , "material"
    )
    VALUES
    (
        p_award
        , UPPER(BTRIM(p_serial))
        , me
        , p_material
    );
    RETURN UPPER(BTRIM(p_serial));
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_upsert_accomplishment"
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
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    v_vibe SMALLINT;
BEGIN
    IF NOT "pbs"."fn_has_role"("fn_require_me"(), 'pbs_admin') THEN
        RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501';
    END IF;
    SELECT "vibe_id"
    INTO v_vibe
    FROM "pbs"."vibe"
    WHERE "code" = UPPER(p_vibe_code);
    IF v_vibe IS NULL THEN
        RAISE EXCEPTION 'Unknown vibe %', p_vibe_code;
    END IF;
    INSERT INTO "pbs"."accomplishment"
    (
        "code"
        , "vibe_id"
        , "name"
        , "description"
        , "kind"
        , "season_label"
        , "available_from"
        , "available_until"
        , "min_witnesses"
        , "evidence_guidance"
        , "sort_order"
        , "status"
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
    )
    ON CONFLICT ("code") DO UPDATE
    SET
        "vibe_id" = EXCLUDED."vibe_id"
        , "name" = EXCLUDED."name"
        , "description" = EXCLUDED."description"
        , "kind" = EXCLUDED."kind"
        , "season_label" = EXCLUDED."season_label"
        , "available_from" = EXCLUDED."available_from"
        , "available_until" = EXCLUDED."available_until"
        , "min_witnesses" = EXCLUDED."min_witnesses"
        , "evidence_guidance" = EXCLUDED."evidence_guidance"
        , "sort_order" = EXCLUDED."sort_order"
        , "status" = EXCLUDED."status"
        , "updated_at" = NOW();
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_upsert_vibe"
(
    p_code TEXT
    , p_name TEXT
    , p_description TEXT DEFAULT NULL
    , p_sort SMALLINT DEFAULT 100
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
BEGIN
    IF NOT "pbs"."fn_has_role"("fn_require_me"(), 'pbs_admin') THEN
        RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501';
    END IF;
    INSERT INTO "pbs"."vibe"
    (
        "code"
        , "name"
        , "description"
        , "sort_order"
    )
    VALUES
    (
        UPPER(p_code)
        , p_name
        , p_description
        , p_sort
    )
    ON CONFLICT ("code") DO UPDATE
    SET
        "name" = EXCLUDED."name"
        , "description" = EXCLUDED."description"
        , "sort_order" = EXCLUDED."sort_order";
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_verify_ledger"()
RETURNS TABLE
(
    "ok" BOOLEAN
    , "entries" BIGINT
    , "first_bad_seq" BIGINT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    r      "pbs"."ledger";
    v_prev TEXT := 'GENESIS:properboltstack';
    v_n    BIGINT := 0;
BEGIN
    FOR r IN
        SELECT *
        FROM "pbs"."ledger"
        ORDER BY
            "seq"
    LOOP
        v_n := v_n + 1;
        IF r."prev_hash" <> v_prev
            OR r."entry_hash" <> "pbs"."fn_entry_hash"(r."prev_hash", r."seq", r."recorded_at", r."table_name",
                                                       r."operation", r."row_key", r."payload")
        THEN
            RETURN QUERY
            SELECT
                FALSE
                , v_n
                , r."seq";
            RETURN;
        END IF;
        v_prev := r."entry_hash";
    END LOOP;
    RETURN QUERY
    SELECT
        TRUE
        , v_n
        , CAST ( NULL AS BIGINT );
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_verify_washer"
(
    p_serial TEXT
)
RETURNS TABLE
(
    "serial" TEXT
    , "status" TEXT
    , "accomplishment_code" TEXT
    , "accomplishment" TEXT
    , "vibe" TEXT
    , "holder_code" TEXT
    , "holder_name" TEXT
    , "performed_at" TIMESTAMPTZ
    , "area" TEXT
    , "witness_count" BIGINT
    , "stamped_at" TIMESTAMPTZ
    , "voided_at" TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
    SELECT
        "serial"
        , CASE
            WHEN "stage" = 'voided' THEN 'voided'
            ELSE 'valid'
          END
        , "accomplishment_code"
        , "accomplishment"
        , "vibe"
        , "holder_code"
        , "holder_name"
        , "performed_at"
        , "area"
        , "witness_count"
        , "stamped_at"
        , "voided_at"
    FROM "pbs"."vw_award_status"
    WHERE "serial" = UPPER(BTRIM(p_serial));
$$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_witness"
(
    p_award UUID
    , p_statement TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    me        UUID := "fn_require_me"();
    my_holder UUID := "pbs"."fn_holder_of"(me);
    s         RECORD;
BEGIN
    IF my_holder IS NULL THEN
        RAISE EXCEPTION 'Create your Proper BoltStack profile to witness';
    END IF;
    SELECT *
    INTO s
    FROM "pbs"."vw_award_status"
    WHERE "award_id" = p_award;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Award not found';
    END IF;
    IF s."holder_id" = my_holder THEN
        RAISE EXCEPTION 'You cannot witness your own accomplishment';
    END IF;
    IF s."stage" = 'voided' THEN
        RAISE EXCEPTION 'This award was voided';
    END IF;
    INSERT INTO "pbs"."award_witness"
    (
        "award_id"
        , "witness_holder_id"
        , "statement"
        , "entered_via"
        , "recorded_by"
    )
    VALUES
    (
        p_award
        , my_holder
        , p_statement
        , 'app'
        , me
    )
    ON CONFLICT DO NOTHING;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_peek_rider_code"
(
    p_code TEXT
)
RETURNS TABLE
(
    "rider_id" UUID
    , "handle" TEXT
    , "display_name" TEXT
    , "avatar_url" TEXT
    , "relation" TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        "rider"."rider_id"
        , CAST ( "rider"."handle" AS TEXT )
        , "rider"."display_name"
        , "rider"."avatar_url"
        , "fn_relation"("fn_require_me"(), "rider"."rider_id")
    FROM
        "rider_code"
        INNER JOIN "rider" ON "rider"."rider_id" = "rider_code"."rider_id"
    WHERE
        "rider_code"."code" = BTRIM(p_code)
        AND "rider_code"."expires_at" > NOW()
        AND "rider"."status" = 'active'
        AND NOT "fn_is_blocked"("rider"."rider_id", "fn_require_me"());
$$;

CREATE OR REPLACE FUNCTION "public"."fn_post_event_update"
(
    p_event UUID
    , p_body TEXT
    , p_kind TEXT DEFAULT 'info'
)
RETURNS "public"."event_update"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    u  "event_update";
BEGIN
    IF NOT "fn_can_manage_event"(p_event, me) THEN
        RAISE EXCEPTION 'Only hosts can post updates' USING ERRCODE = '42501';
    END IF;
    INSERT INTO "event_update"
    (
        "event_id"
        , "posted_by"
        , "update_kind"
        , "body"
    )
    VALUES
    (
        p_event
        , me
        , p_kind
        , p_body
    )
    RETURNING *
    INTO u;
    IF p_kind = 'canceled' THEN
        UPDATE "event"
        SET "status" = 'canceled'
        WHERE "event_id" = p_event;
    END IF;
    RETURN u;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_public_stats"
(
    p_area TEXT DEFAULT NULL
    , p_from DATE DEFAULT CAST ( NOW() - INTERVAL '12 months' AS DATE )
    , p_to DATE DEFAULT CAST ( NOW() AS DATE )
)
RETURNS TABLE
(
    "area" TEXT
    , "month" DATE
    , "events" BIGINT
    , "headcount" BIGINT
    , "checked_in_on_app" BIGINT
    , "fixed_spot_events" BIGINT
    , "permission_confirmed_pct" NUMERIC
    , "ride_outs" BIGINT
    , "officials_coordinated_pct" NUMERIC
    , "left_clean_pct" NUMERIC
    , "incident_free_events" BIGINT
    , "incidents" BIGINT
    , "police_contacts" JSONB
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        "vw_stats_events"."area"
        , "vw_stats_events"."month"
        , COUNT(*)
        , COALESCE ( SUM("vw_stats_events"."attendance_estimate"), 0 )
        , COALESCE ( SUM("vw_stats_events"."checkins"), 0 )
        , COUNT(*) FILTER (WHERE NOT "vw_stats_events"."is_moving")
        , ROUND(100.0 * COUNT(*) FILTER (WHERE NOT "vw_stats_events"."is_moving" AND "vw_stats_events"."permission_status" = 'confirmed')
            / NULLIF ( COUNT(*) FILTER (WHERE NOT "vw_stats_events"."is_moving"), 0 ), 1)
        , COUNT(*) FILTER (WHERE "vw_stats_events"."is_moving")
        , ROUND(100.0 * COUNT(*) FILTER (WHERE "vw_stats_events"."is_moving" AND "vw_stats_events"."coordinated")
            / NULLIF ( COUNT(*) FILTER (WHERE "vw_stats_events"."is_moving"), 0 ), 1)
        , ROUND(100.0 * COUNT(*) FILTER (WHERE "vw_stats_events"."lot_left_clean")
            / NULLIF ( COUNT(*) FILTER (WHERE "vw_stats_events"."lot_left_clean" IS NOT NULL), 0 ), 1)
        , COUNT(*) FILTER (WHERE "vw_stats_events"."incident_count" = 0)
        , COALESCE ( SUM("vw_stats_events"."incident_count"), 0 )
        , COALESCE (
            (
                SELECT JSONB_OBJECT_AGG("pc", "n")
                FROM
                (
                    SELECT
                        "Cell"."police_contact" "pc"
                        , COUNT(*) "n"
                    FROM "vw_stats_events" "Cell"
                    WHERE
                        "Cell"."area" = "vw_stats_events"."area"
                        AND "Cell"."month" = "vw_stats_events"."month"
                        AND "Cell"."police_contact" <> 'none'
                    GROUP BY
                        "Cell"."police_contact"
                ) "Contacts"
            )
            , CAST ( '{}' AS JSONB ) )
    FROM "vw_stats_events"
    WHERE
        (
            p_area IS NULL
            OR "vw_stats_events"."area" = LOWER(BTRIM(p_area))
        )
        AND "vw_stats_events"."month" BETWEEN CAST ( DATE_TRUNC('month', p_from) AS DATE ) AND p_to
    GROUP BY
        "vw_stats_events"."area"
        , "vw_stats_events"."month"
    HAVING
        COUNT(*) >= CAST ( "fn_setting"('stats_min_events_per_cell') #>> '{}' AS INT )
    ORDER BY
        "vw_stats_events"."area"
        , "vw_stats_events"."month";
$$;

CREATE OR REPLACE FUNCTION "public"."fn_redeem_rider_code"
(
    p_code TEXT
)
RETURNS "public"."connection"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me    UUID := "fn_require_me"();
    other UUID;
    c     "connection";
BEGIN
    SELECT "rider_code"."rider_id"
    INTO other
    FROM
        "rider_code"
        INNER JOIN "rider" ON "rider"."rider_id" = "rider_code"."rider_id"
    WHERE
        "rider_code"."code" = BTRIM(p_code)
        AND "rider_code"."expires_at" > NOW()
        AND "rider"."status" = 'active';
    IF other IS NULL
        OR "fn_is_blocked"(me, other)
    THEN
        RAISE EXCEPTION 'That code has expired — ask them to show it again';
    END IF;
    IF other = me THEN
        RAISE EXCEPTION 'That''s your own code';
    END IF;

    INSERT INTO "connection"
    (
        "rider_low_id"
        , "rider_high_id"
        , "status"
        , "requested_by"
        , "responded_at"
    )
    VALUES
    (
        LEAST(me, other)
        , GREATEST(me, other)
        , 'accepted'
        , me
        , NOW()
    )
    ON CONFLICT ("rider_low_id", "rider_high_id") DO UPDATE
    SET
        "status" = 'accepted'
        , "responded_at" = NOW()
    WHERE "connection"."status" IN ('pending', 'declined')
    RETURNING *
    INTO c;
    IF c IS NULL THEN
        SELECT *
        INTO c
        FROM "connection"
        WHERE
            "rider_low_id" = LEAST(me, other)
            AND "rider_high_id" = GREATEST(me, other);
    END IF;
    RETURN c;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_remove_connection"
(
    p_other UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
BEGIN
    DELETE FROM "connection"
    WHERE
        "rider_low_id" = LEAST(me, p_other)
        AND "rider_high_id" = GREATEST(me, p_other)
        AND "status" <> 'blocked';
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_remove_event_route"
(
    p_event UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
BEGIN
    IF NOT "fn_can_manage_event"(p_event, me) THEN
        RAISE EXCEPTION 'Event not found';
    END IF;
    DELETE FROM "event_route"
    WHERE "event_id" = p_event;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_remove_member"
(
    p_org UUID
    , p_rider UUID
    , p_ban BOOLEAN DEFAULT FALSE
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me      UUID := "fn_require_me"();
    my_role "org_role" := "fn_org_role"(p_org, me);
    target  "org_role" := "fn_org_role"(p_org, p_rider);
BEGIN
    IF my_role IS NULL
        OR my_role = 'member'
    THEN
        RAISE EXCEPTION 'Only org admins can remove members' USING ERRCODE = '42501';
    END IF;
    IF target = 'owner'
        OR
        (
            target = 'admin'
            AND my_role <> 'owner'
        )
    THEN
        RAISE EXCEPTION 'Not allowed to remove that member' USING ERRCODE = '42501';
    END IF;
    UPDATE "org_member"
    SET
        "status" =
            CASE
                WHEN p_ban THEN CAST ( 'banned' AS "member_status" )
                ELSE 'removed'
            END
        , "role" = 'member'
    WHERE
        "org_id" = p_org
        AND "rider_id" = p_rider;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_report"
(
    p_target_kind TEXT
    , p_target_id UUID
    , p_reason TEXT
    , p_details TEXT DEFAULT NULL
)
RETURNS "public"."report"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    r "report";
BEGIN
    INSERT INTO "report"
    (
        "reporter_id"
        , "target_kind"
        , "target_id"
        , "reason"
        , "details"
    )
    VALUES
    (
        "fn_require_me"()
        , p_target_kind
        , p_target_id
        , p_reason
        , p_details
    )
    RETURNING *
    INTO r;
    RETURN r;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_request_connection"
(
    p_other UUID
)
RETURNS "public"."connection"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me  UUID := "fn_require_me"();
    lo  UUID := LEAST(me, p_other);
    hi  UUID := GREATEST(me, p_other);
    c   "connection";
BEGIN
    IF p_other = me THEN
        RAISE EXCEPTION 'Cannot connect with yourself';
    END IF;
    IF NOT EXISTS
    (
        SELECT 1
        FROM "rider"
        WHERE
            "rider_id" = p_other
            AND "status" = 'active'
    )
    THEN
        RAISE EXCEPTION 'Rider not found';
    END IF;

    SELECT *
    INTO c
    FROM "connection"
    WHERE
        "rider_low_id" = lo
        AND "rider_high_id" = hi
    FOR UPDATE;

    IF NOT FOUND THEN
        INSERT INTO "connection"
        (
            "rider_low_id"
            , "rider_high_id"
            , "requested_by"
        )
        VALUES
        (
            lo
            , hi
            , me
        )
        RETURNING *
        INTO c;
    ELSIF c."status" = 'blocked' THEN
        RAISE EXCEPTION 'Rider not found';          -- don't reveal the block
    ELSIF c."status" = 'pending'
        AND c."requested_by" <> me
    THEN
        UPDATE "connection"
        SET
            "status" = 'accepted'
            , "responded_at" = NOW()
        WHERE
            "rider_low_id" = lo
            AND "rider_high_id" = hi
        RETURNING *
        INTO c;
    ELSIF c."status" = 'declined' THEN
        UPDATE "connection"
        SET
            "status" = 'pending'
            , "requested_by" = me
            , "requested_at" = NOW()
            , "responded_at" = NULL
        WHERE
            "rider_low_id" = lo
            AND "rider_high_id" = hi
        RETURNING *
        INTO c;
    END IF;                                          -- pending-by-me / accepted: no-op
    RETURN c;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_respond_connection"
(
    p_other UUID
    , p_accept BOOLEAN
)
RETURNS "public"."connection"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    c  "connection";
BEGIN
    UPDATE "connection"
    SET
        "status" =
            CASE
                WHEN p_accept THEN CAST ( 'accepted' AS "connection_status" )
                ELSE 'declined'
            END
        , "responded_at" = NOW()
    WHERE
        "rider_low_id" = LEAST(me, p_other)
        AND "rider_high_id" = GREATEST(me, p_other)
        AND "status" = 'pending'
        AND "requested_by" = p_other
    RETURNING *
    INTO c;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No pending request from that rider';
    END IF;
    RETURN c;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_respond_dm_request"
(
    p_conv UUID
    , p_accept BOOLEAN
)
RETURNS "public"."conversation"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    c  "conversation";
BEGIN
    UPDATE "conversation"
    SET "dm_status" =
        CASE
            WHEN p_accept THEN 'active'
            ELSE 'declined'
        END
    WHERE
        "conversation_id" = p_conv
        AND "kind" = 'dm'
        AND "dm_status" = 'requested'
        AND "requested_by" <> me
        AND me IN ("dm_low_id", "dm_high_id")
    RETURNING *
    INTO c;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No pending message request';
    END IF;
    RETURN c;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_review_join_request"
(
    p_org UUID
    , p_rider UUID
    , p_approve BOOLEAN
)
RETURNS "public"."org_member"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    m  "org_member";
BEGIN
    IF NOT "fn_is_org_admin"(p_org, me) THEN
        RAISE EXCEPTION 'Only org admins can review requests' USING ERRCODE = '42501';
    END IF;
    IF p_approve THEN
        UPDATE "org_member"
        SET
            "status" = 'active'
            , "joined_at" = NOW()
        WHERE
            "org_id" = p_org
            AND "rider_id" = p_rider
            AND "status" = 'requested'
        RETURNING *
        INTO m;
    ELSE
        DELETE FROM "org_member"
        WHERE
            "org_id" = p_org
            AND "rider_id" = p_rider
            AND "status" = 'requested'
        RETURNING *
        INTO m;
    END IF;
    IF m."org_member_id" IS NULL THEN
        RAISE EXCEPTION 'No pending request from that rider';
    END IF;
    RETURN m;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_review_report"
(
    p_report UUID
    , p_status TEXT
    , p_resolution TEXT
)
RETURNS "public"."report"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    r  "report";
BEGIN
    IF NOT "fn_is_staff"(me, 'moderator') THEN
        RAISE EXCEPTION 'Moderators only' USING ERRCODE = '42501';
    END IF;
    UPDATE "report"
    SET
        "status" = p_status
        , "resolution" = p_resolution
        , "reviewed_by" = me
        , "reviewed_at" = NOW()
    WHERE "report_id" = p_report
    RETURNING *
    INTO r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Report not found';
    END IF;
    RETURN r;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_revoke_event_invite"
(
    p_invite UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    i  "event_invite";
BEGIN
    SELECT *
    INTO i
    FROM "event_invite"
    WHERE "event_invite_id" = p_invite;
    IF NOT FOUND
        OR NOT
        (
            i."invited_by" = me
            OR "fn_can_manage_event"(i."event_id", me)
        )
    THEN
        RAISE EXCEPTION 'Invite not found';
    END IF;
    UPDATE "event_invite"
    SET "status" = 'revoked'
    WHERE "event_invite_id" = p_invite;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_rider_propers"
(
    p_rider UUID
)
RETURNS TABLE
(
    "holder_code" TEXT
    , "accomplishment_code" TEXT
    , "accomplishment" TEXT
    , "vibe" TEXT
    , "kind" TEXT
    , "season_label" TEXT
    , "serial" TEXT
    , "stamped_at" TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
    SELECT
        "vw_award_status"."holder_code"
        , "vw_award_status"."accomplishment_code"
        , "vw_award_status"."accomplishment"
        , "vw_award_status"."vibe"
        , "vw_award_status"."kind"
        , "vw_award_status"."season_label"
        , "vw_award_status"."serial"
        , "vw_award_status"."stamped_at"
    FROM "pbs"."vw_award_status"
    WHERE
        "vw_award_status"."holder_id" = "pbs"."fn_holder_of"(p_rider)
        AND "vw_award_status"."stage" = 'proper'
        AND "fn_me"() IS NOT NULL
        AND NOT "fn_is_blocked"(p_rider, "fn_me"())
    ORDER BY
        "vw_award_status"."stamped_at";
$$;

CREATE OR REPLACE FUNCTION "public"."fn_rode_with_suggestions"
(
    p_days INTEGER DEFAULT 30
)
RETURNS TABLE
(
    "rider_id" UUID
    , "handle" TEXT
    , "display_name" TEXT
    , "avatar_url" TEXT
    , "event_id" UUID
    , "event_title" TEXT
    , "last_rode" TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    WITH "Me" AS
    (
        SELECT "fn_require_me"() "id"
    )
    , "Went" AS
    (
        SELECT
            "event_id"
            , "rider_id"
        FROM "event_rsvp"
        WHERE "response" = 'going'
        UNION
        SELECT
            "event_id"
            , "rider_id"
        FROM "event_checkin"
    )
    , "Pairs" AS
    (
        SELECT DISTINCT ON ("Other"."rider_id")
            "Other"."rider_id"
            , "event"."event_id"
            , "event"."title"
            , "event"."starts_at"
        FROM
            "Went" "Mine"
            INNER JOIN "Me" ON "Mine"."rider_id" = "Me"."id"
            INNER JOIN "Went" "Other" ON "Other"."event_id" = "Mine"."event_id"
                AND "Other"."rider_id" <> "Me"."id"
            INNER JOIN "event" ON "event"."event_id" = "Mine"."event_id"
        WHERE
            "event"."status" <> 'canceled'
            AND COALESCE ( "event"."ends_at", "event"."starts_at" + INTERVAL '12 hours' ) < NOW()
            AND "event"."starts_at" > NOW() - MAKE_INTERVAL(days => LEAST(GREATEST(p_days, 1), 365))
        ORDER BY
            "Other"."rider_id"
            , "event"."starts_at" DESC
    )
    SELECT
        "rider"."rider_id"
        , CAST ( "rider"."handle" AS TEXT )
        , "rider"."display_name"
        , "rider"."avatar_url"
        , "Pairs"."event_id"
        , "Pairs"."title"
        , "Pairs"."starts_at"
    FROM
        "Pairs"
        INNER JOIN "rider" ON "rider"."rider_id" = "Pairs"."rider_id"
        , "Me"
    WHERE
        "rider"."status" = 'active'
        AND ("fn_privacy"("rider"."rider_id"))."guest_list" <> 'host'
        AND NOT EXISTS
        (
            SELECT 1
            FROM "connection"
            WHERE
                "connection"."rider_low_id" = LEAST("Me"."id", "rider"."rider_id")
                AND "connection"."rider_high_id" = GREATEST("Me"."id", "rider"."rider_id")
        )
    ORDER BY
        "Pairs"."starts_at" DESC
        , "rider"."handle"
    LIMIT 30;
$$;

CREATE OR REPLACE FUNCTION "public"."fn_search_places"
(
    p_query TEXT
    , p_state TEXT DEFAULT NULL
    , p_limit INTEGER DEFAULT 10
)
RETURNS TABLE
(
    "place_id" INTEGER
    , "name" TEXT
    , "state" CHAR(2)
    , "label" TEXT
)
LANGUAGE sql
STABLE
SET search_path = public, extensions, private
AS $$
    SELECT
        "place"."place_id"
        , "place"."name"
        , "place"."state"
        , "place"."name" || ', ' || "place"."state"
    FROM "place"
    WHERE
        LENGTH(BTRIM(p_query)) >= 2
        AND
        (
            p_state IS NULL
            OR "place"."state" = UPPER(p_state)
        )
        AND
        (
            LOWER("place"."name") LIKE LOWER(BTRIM(p_query)) || '%'
            OR "place"."name" % BTRIM(p_query)
        )
    ORDER BY
        (LOWER("place"."name") LIKE LOWER(BTRIM(p_query)) || '%') DESC
        , SIMILARITY("place"."name", BTRIM(p_query)) DESC
        , LENGTH("place"."name")
        , "place"."name"
    LIMIT LEAST(GREATEST(p_limit, 1), 25);
$$;

CREATE OR REPLACE FUNCTION "public"."fn_search_riders"
(
    p_query TEXT
    , p_limit INTEGER DEFAULT 20
)
RETURNS TABLE
(
    "rider_id" UUID
    , "handle" TEXT
    , "display_name" TEXT
    , "avatar_url" TEXT
    , "relation" TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private, extensions
AS $$
    WITH "Query" AS
    (
        SELECT LOWER(BTRIM(LTRIM(p_query, '@'))) "s"
    )
    SELECT
        "rider"."rider_id"
        , CAST ( "rider"."handle" AS TEXT )
        , "rider"."display_name"
        , "rider"."avatar_url"
        , "fn_relation"("fn_require_me"(), "rider"."rider_id")
    FROM
        "rider"
        INNER JOIN "rider_privacy" ON "rider_privacy"."rider_id" = "rider"."rider_id"
        , "Query"
    WHERE
        LENGTH("Query"."s") >= 2
        AND "rider_privacy"."findable"
        AND "rider"."status" = 'active'
        AND "rider"."rider_id" <> "fn_require_me"()
        AND NOT "fn_is_blocked"("rider"."rider_id", "fn_require_me"())
        AND
        (
            CAST ( "rider"."handle" AS TEXT ) ILIKE "Query"."s" || '%'
            OR LOWER(COALESCE ( "rider"."display_name", '' )) LIKE "Query"."s" || '%'
            OR SIMILARITY(CAST ( "rider"."handle" AS TEXT ), "Query"."s") > 0.3
        )
    ORDER BY
        (CAST ( "rider"."handle" AS TEXT ) ILIKE "Query"."s" || '%') DESC
        , SIMILARITY(CAST ( "rider"."handle" AS TEXT ), "Query"."s") DESC
        , "rider"."handle"
    LIMIT LEAST(GREATEST(p_limit, 1), 50);
$$;

CREATE OR REPLACE FUNCTION "public"."fn_send_message"
(
    p_conv UUID
    , p_body TEXT
    , p_kind TEXT DEFAULT 'text'
    , p_reply_to UUID DEFAULT NULL
)
RETURNS "public"."message"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    c  "conversation";
    m  "message";
BEGIN
    SELECT *
    INTO c
    FROM "conversation"
    WHERE "conversation_id" = p_conv;
    IF NOT FOUND
        OR NOT "fn_can_see_conversation"(p_conv, me)
    THEN
        RAISE EXCEPTION 'Conversation not found';
    END IF;
    IF c."locked_at" IS NOT NULL
        AND NOW() >= c."locked_at"
    THEN
        RAISE EXCEPTION 'This chat is read-only now that the event is over';
    END IF;
    IF p_kind NOT IN ('text', 'location') THEN
        RAISE EXCEPTION 'Unknown message kind';
    END IF;

    IF c."kind" = 'dm' THEN
        IF c."dm_status" = 'declined' THEN
            RAISE EXCEPTION 'They declined the message request';
        END IF;
        IF c."dm_status" = 'requested' THEN
            IF c."requested_by" <> me THEN
                RAISE EXCEPTION 'Accept the message request first';
            END IF;
            IF EXISTS
            (
                SELECT 1
                FROM "message"
                WHERE
                    "conversation_id" = p_conv
                    AND "sender_id" = me
            )
            THEN
                RAISE EXCEPTION 'Wait for them to accept your message request';
            END IF;
        END IF;
    END IF;

    -- Spot drops are a host thing, and only in the event's own chat.
    IF p_kind = 'location'
        AND NOT
        (
            c."kind" = 'event'
            AND "fn_can_manage_event"(c."event_id", me)
        )
    THEN
        RAISE EXCEPTION 'Only hosts can post the spot, in the event chat' USING ERRCODE = '42501';
    END IF;
    IF p_reply_to IS NOT NULL
        AND NOT EXISTS
        (
            SELECT 1
            FROM "message"
            WHERE
                "message_id" = p_reply_to
                AND "conversation_id" = p_conv
        )
    THEN
        RAISE EXCEPTION 'Reply target not in this conversation';
    END IF;

    INSERT INTO "message"
    (
        "conversation_id"
        , "sender_id"
        , "kind"
        , "body"
        , "reply_to_id"
    )
    VALUES
    (
        p_conv
        , me
        , p_kind
        , p_body
        , p_reply_to
    )
    RETURNING *
    INTO m;
    UPDATE "conversation_member"
    SET "last_read_at" = NOW()
    WHERE
        "conversation_id" = p_conv
        AND "rider_id" = me;
    RETURN m;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_set_event_route"
(
    p_event UUID
    , p_geometry JSONB
    , p_name TEXT DEFAULT NULL
    , p_source TEXT DEFAULT NULL
)
RETURNS "public"."event_route"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me      UUID := "fn_require_me"();
    e       "event";
    v_lines JSONB;
    v_pts   INTEGER;
    v_bad   INTEGER;
    v_dist  DOUBLE PRECISION;
    had     BOOLEAN;
    r       "event_route";
BEGIN
    SELECT *
    INTO e
    FROM "event"
    WHERE "event_id" = p_event;
    IF NOT FOUND
        OR NOT "fn_can_manage_event"(p_event, me)
    THEN
        RAISE EXCEPTION 'Event not found';
    END IF;
    IF e."status" IN ('canceled', 'completed')
        OR COALESCE ( e."ends_at", e."starts_at" + INTERVAL '12 hours' ) < NOW()
    THEN
        RAISE EXCEPTION 'This event can''t be changed any more';
    END IF;

    -- Normalize to a list of lines.
    v_lines :=
        CASE p_geometry ->> 'type'
            WHEN 'LineString'      THEN JSONB_BUILD_ARRAY(p_geometry -> 'coordinates')
            WHEN 'MultiLineString' THEN p_geometry -> 'coordinates'
        END;
    IF v_lines IS NULL
        OR JSONB_TYPEOF(v_lines) <> 'array'
    THEN
        RAISE EXCEPTION 'A route must be a line (GeoJSON LineString or MultiLineString)';
    END IF;

    SELECT
        COUNT(*)
        , COUNT(*) FILTER
        (
            WHERE
                JSONB_TYPEOF("Point") <> 'array'
                OR JSONB_ARRAY_LENGTH("Point") < 2
                OR JSONB_TYPEOF("Point" -> 0) <> 'number'
                OR JSONB_TYPEOF("Point" -> 1) <> 'number'
                OR ABS(CAST ( "Point" ->> 0 AS NUMERIC )) > 180
                OR ABS(CAST ( "Point" ->> 1 AS NUMERIC )) > 90
        )
    INTO v_pts, v_bad
    FROM
        JSONB_ARRAY_ELEMENTS(v_lines) "Line"
        , JSONB_ARRAY_ELEMENTS("Line") "Point";
    IF v_bad > 0 THEN
        RAISE EXCEPTION 'The route has points that aren''t valid coordinates';
    END IF;
    IF v_pts < 2 THEN
        RAISE EXCEPTION 'A route needs at least 2 points';
    END IF;
    IF v_pts > 5000 THEN
        RAISE EXCEPTION 'Route is too detailed (% points, max 5000)', v_pts;
    END IF;

    -- Distance: sum of each hop, line by line.
    SELECT COALESCE ( SUM("fn_miles"("lat0", "lon0", "lat1", "lon1")), 0 ) * 1609.344
    INTO v_dist
    FROM
    (
        SELECT
            CAST ( "pt" ->> 1 AS NUMERIC ) "lat1"
            , CAST ( "pt" ->> 0 AS NUMERIC ) "lon1"
            , LAG(CAST ( "pt" ->> 1 AS NUMERIC )) OVER "w" "lat0"
            , LAG(CAST ( "pt" ->> 0 AS NUMERIC )) OVER "w" "lon0"
        FROM
            JSONB_ARRAY_ELEMENTS(v_lines) WITH ORDINALITY "Lines" ("line", "li")
            , JSONB_ARRAY_ELEMENTS("Lines"."line") WITH ORDINALITY "Points" ("pt", "pi")
        WINDOW "w" AS (PARTITION BY "li" ORDER BY "pi")
    ) "Hops"
    WHERE "lat0" IS NOT NULL;

    had := EXISTS
    (
        SELECT 1
        FROM "event_route"
        WHERE "event_id" = p_event
    );
    INSERT INTO "event_route"
    (
        "event_id"
        , "geometry"
        , "distance_m"
        , "point_count"
        , "name"
        , "source"
        , "created_by"
    )
    VALUES
    (
        p_event
        , CASE
            WHEN JSONB_ARRAY_LENGTH(v_lines) = 1
                THEN JSONB_BUILD_OBJECT('type', 'LineString', 'coordinates', v_lines -> 0)
            ELSE JSONB_BUILD_OBJECT('type', 'MultiLineString', 'coordinates', v_lines)
          END
        , CAST ( ROUND(v_dist) AS INTEGER )
        , v_pts
        , NULLIF ( TRIM(p_name), '' )
        , NULLIF ( TRIM(p_source), '' )
        , me
    )
    ON CONFLICT ("event_id") DO UPDATE
    SET
        "geometry" = EXCLUDED."geometry"
        , "distance_m" = EXCLUDED."distance_m"
        , "point_count" = EXCLUDED."point_count"
        , "name" = EXCLUDED."name"
        , "source" = EXCLUDED."source"
        , "created_by" = EXCLUDED."created_by"
    RETURNING *
    INTO r;

    IF e."status" <> 'draft' THEN
        INSERT INTO "event_update"
        (
            "event_id"
            , "posted_by"
            , "update_kind"
            , "body"
        )
        VALUES
        (
            p_event
            , me
            , 'info'
            , CASE
                WHEN had THEN 'The host changed the route.'
                ELSE 'The host added a route.'
              END
        );
    END IF;
    RETURN r;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_set_member_role"
(
    p_org UUID
    , p_rider UUID
    , p_role "public"."org_role"
)
RETURNS "public"."org_member"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    m  "org_member";
BEGIN
    IF "fn_org_role"(p_org, me) IS DISTINCT FROM 'owner' THEN
        RAISE EXCEPTION 'Only the owner can change roles' USING ERRCODE = '42501';
    END IF;
    IF p_rider = me THEN
        RAISE EXCEPTION 'Hand ownership to someone else instead';
    END IF;
    IF p_role = 'owner' THEN
        UPDATE "org_member"
        SET "role" = 'admin'
        WHERE
            "org_id" = p_org
            AND "rider_id" = me;
    END IF;
    UPDATE "org_member"
    SET "role" = p_role
    WHERE
        "org_id" = p_org
        AND "rider_id" = p_rider
        AND "status" = 'active'
    RETURNING *
    INTO m;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'That rider is not an active member';
    END IF;
    RETURN m;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_set_muted"
(
    p_conv UUID
    , p_muted BOOLEAN
)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, private
AS $$
    UPDATE "conversation_member"
    SET "muted" = p_muted
    WHERE
        "conversation_id" = p_conv
        AND "rider_id" = "fn_require_me"();
$$;

CREATE OR REPLACE FUNCTION "public"."fn_set_my_stats_sharing"
(
    p_share BOOLEAN
)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, private
AS $$
    UPDATE "rider"
    SET "share_stats" = p_share
    WHERE "rider_id" = "fn_require_me"();
$$;

CREATE OR REPLACE FUNCTION "public"."fn_set_org_stats_sharing"
(
    p_org UUID
    , p_share BOOLEAN
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
BEGIN
    IF NOT "fn_is_org_admin"(p_org, "fn_require_me"()) THEN
        RAISE EXCEPTION 'Only org admins can change this' USING ERRCODE = '42501';
    END IF;
    UPDATE "org"
    SET "share_stats" = p_share
    WHERE "org_id" = p_org;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_show_crew_on_profile"
(
    p_org UUID
    , p_show BOOLEAN
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
BEGIN
    UPDATE "org_member"
    SET "show_on_profile" = p_show
    WHERE
        "org_id" = p_org
        AND "rider_id" = me
        AND "status" = 'active';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'You''re not an active member of that crew';
    END IF;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_start_dm"
(
    p_other UUID
)
RETURNS "public"."conversation"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
    c  "conversation";
BEGIN
    IF p_other = me THEN
        RAISE EXCEPTION 'Cannot message yourself';
    END IF;
    IF "fn_is_blocked"(me, p_other)
        OR NOT EXISTS
        (
            SELECT 1
            FROM "rider"
            WHERE
                "rider_id" = p_other
                AND "status" = 'active'
        )
    THEN
        RAISE EXCEPTION 'Rider not found';
    END IF;
    SELECT *
    INTO c
    FROM "conversation"
    WHERE
        "kind" = 'dm'
        AND "dm_low_id" = LEAST(me, p_other)
        AND "dm_high_id" = GREATEST(me, p_other);
    IF FOUND THEN
        IF c."dm_status" <> 'active'
            AND "fn_are_friends"(me, p_other)
        THEN
            UPDATE "conversation"
            SET "dm_status" = 'active'
            WHERE "conversation_id" = c."conversation_id"
            RETURNING *
            INTO c;
        END IF;
        RETURN c;
    END IF;

    IF NOT "fn_circle_ok"(me, p_other, ("fn_privacy"(p_other))."dm_circle") THEN
        RAISE EXCEPTION '%',
            CASE ("fn_privacy"(p_other))."dm_circle"
                WHEN 'friends' THEN 'They only take messages from friends'
                ELSE 'They only take messages from riders they''ve ridden with'
            END
            USING ERRCODE = '42501';
    END IF;

    INSERT INTO "conversation"
    (
        "kind"
        , "dm_low_id"
        , "dm_high_id"
        , "dm_status"
        , "requested_by"
    )
    VALUES
    (
        'dm'
        , LEAST(me, p_other)
        , GREATEST(me, p_other)
        , CASE
            WHEN "fn_are_friends"(me, p_other) THEN 'active'
            ELSE 'requested'
          END
        , me
    )
    RETURNING *
    INTO c;
    INSERT INTO "conversation_member"
    (
        "conversation_id"
        , "rider_id"
    )
    VALUES
        (c."conversation_id", me)
        , (c."conversation_id", p_other);
    RETURN c;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_submit_rsvp"
(
    p_event UUID
    , p_response "public"."rsvp_response"
    , p_ack_rules BOOLEAN DEFAULT FALSE
    , p_bike_id UUID DEFAULT NULL
    , p_plus_ones SMALLINT DEFAULT 0
    , p_note TEXT DEFAULT NULL
)
RETURNS "public"."event_rsvp"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me      UUID := "fn_require_me"();
    e       "event";
    v_taken INTEGER;
    r       "event_rsvp";
BEGIN
    IF p_response = 'waitlist' THEN
        RAISE EXCEPTION 'Waitlist is assigned automatically — RSVP going instead';
    END IF;
    SELECT *
    INTO e
    FROM "event"
    WHERE "event_id" = p_event
    FOR UPDATE;   -- serialize capacity math
    IF NOT FOUND
        OR NOT "fn_can_see_event"(p_event, me)
    THEN
        RAISE EXCEPTION 'Event not found';
    END IF;
    IF e."status" NOT IN ('scheduled', 'live') THEN
        RAISE EXCEPTION 'RSVPs are closed: event is %', e."status";
    END IF;
    IF e."rsvp_closes_at" IS NOT NULL
        AND NOW() > e."rsvp_closes_at"
    THEN
        RAISE EXCEPTION 'RSVPs are closed';
    END IF;
    IF p_bike_id IS NOT NULL
        AND NOT EXISTS
        (
            SELECT 1
            FROM "bike"
            WHERE
                "bike_id" = p_bike_id
                AND "rider_id" = me
        )
    THEN
        RAISE EXCEPTION 'That bike is not in your garage';
    END IF;
    IF p_response IN ('going', 'maybe')
        AND NULLIF ( BTRIM(e."house_rules"), '' ) IS NOT NULL
        AND p_ack_rules IS NOT TRUE
        AND NOT "fn_can_manage_event"(p_event, me)
    THEN
        RAISE EXCEPTION 'Read and acknowledge the house rules to RSVP' USING HINT = 'house_rules_required';
    END IF;

    IF p_response = 'going'
        AND e."capacity" IS NOT NULL
    THEN
        SELECT COALESCE ( SUM(1 + "plus_ones"), 0 )
        INTO v_taken
        FROM "event_rsvp"
        WHERE
            "event_id" = p_event
            AND "response" = 'going'
            AND "rider_id" <> me;
        IF v_taken + 1 + COALESCE ( p_plus_ones, 0 ) > e."capacity" THEN
            p_response := 'waitlist';
        END IF;
    END IF;

    INSERT INTO "event_rsvp"
    (
        "event_id"
        , "rider_id"
        , "response"
        , "bike_id"
        , "plus_ones"
        , "note"
        , "rules_acknowledged_at"
    )
    VALUES
    (
        p_event
        , me
        , p_response
        , p_bike_id
        , COALESCE ( p_plus_ones, 0 )
        , p_note
        , CASE
            WHEN p_ack_rules THEN NOW()
          END
    )
    ON CONFLICT ("event_id", "rider_id") DO UPDATE
    SET
        "response" = EXCLUDED."response"
        , "bike_id" = EXCLUDED."bike_id"
        , "plus_ones" = EXCLUDED."plus_ones"
        , "note" = EXCLUDED."note"
        , "responded_at" = NOW()
        , "rules_acknowledged_at" = COALESCE ( "event_rsvp"."rules_acknowledged_at", EXCLUDED."rules_acknowledged_at" )
    RETURNING *
    INTO r;

    UPDATE "event_invite"
    SET "status" =
        CASE
            WHEN p_response = 'not_going' THEN CAST ( 'declined' AS "invite_status" )
            ELSE 'accepted'
        END
    WHERE
        "event_id" = p_event
        AND "invited_rider_id" = me
        AND "status" = 'sent';

    IF p_response <> 'going'
        AND e."capacity" IS NOT NULL
    THEN
        PERFORM "fn_promote_waitlist"(p_event);
    END IF;
    RETURN r;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_track_record"
(
    p_host_rider UUID DEFAULT NULL
    , p_host_org UUID DEFAULT NULL
)
RETURNS TABLE
(
    "events_completed" BIGINT
    , "incident_free" BIGINT
    , "left_clean_pct" NUMERIC
    , "permission_confirmed_pct" NUMERIC
    , "total_headcount" BIGINT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        COUNT(*)
        , COUNT(*) FILTER (WHERE "vw_stats_events"."incident_count" = 0)
        , ROUND(100.0 * COUNT(*) FILTER (WHERE "vw_stats_events"."lot_left_clean")
            / NULLIF ( COUNT(*) FILTER (WHERE "vw_stats_events"."lot_left_clean" IS NOT NULL), 0 ), 1)
        , ROUND(100.0 * COUNT(*) FILTER (WHERE NOT "vw_stats_events"."is_moving" AND "vw_stats_events"."permission_status" = 'confirmed')
            / NULLIF ( COUNT(*) FILTER (WHERE NOT "vw_stats_events"."is_moving"), 0 ), 1)
        , COALESCE ( SUM("vw_stats_events"."attendance_estimate"), 0 )
    FROM
        "vw_stats_events"
        INNER JOIN "event" ON "event"."event_id" = "vw_stats_events"."event_id"
    WHERE
        "fn_me"() IS NOT NULL
        AND NUM_NONNULLS(p_host_rider, p_host_org) = 1
        AND
        (
            "event"."host_rider_id" = p_host_rider
            OR "event"."host_org_id" = p_host_org
        );
$$;

CREATE OR REPLACE FUNCTION "public"."fn_unblock_rider"
(
    p_other UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := "fn_require_me"();
BEGIN
    DELETE FROM "connection"
    WHERE
        "rider_low_id" = LEAST(me, p_other)
        AND "rider_high_id" = GREATEST(me, p_other)
        AND "status" = 'blocked'
        AND "blocked_by" = me;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_update_event"
(
    p_event UUID
    , p_changes JSONB
)
RETURNS "public"."event"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me             UUID := "fn_require_me"();
    old            "event";
    e              "event";
    c              JSONB := COALESCE ( p_changes, CAST ( '{}' AS JSONB ) );
    loc            "event_location";
    v_spot_changed BOOLEAN := FALSE;
BEGIN
    SELECT *
    INTO old
    FROM "event"
    WHERE "event_id" = p_event
    FOR UPDATE;
    IF NOT FOUND
        OR NOT "fn_can_manage_event"(p_event, me)
    THEN
        RAISE EXCEPTION 'Event not found';
    END IF;
    IF old."status" IN ('canceled', 'completed') THEN
        RAISE EXCEPTION 'This event is % and can''t be edited', old."status";
    END IF;
    IF COALESCE ( old."ends_at", old."starts_at" + INTERVAL '12 hours' ) < NOW() THEN
        RAISE EXCEPTION 'This event is over and can''t be edited';
    END IF;

    e := old;
    IF c ? 'title' THEN
        e."title" := c ->> 'title';
    END IF;
    IF c ? 'description' THEN
        e."description" := NULLIF ( TRIM(c ->> 'description'), '' );
    END IF;
    IF c ? 'house_rules' THEN
        e."house_rules" := NULLIF ( TRIM(c ->> 'house_rules'), '' );
    END IF;
    IF c ? 'general_area' THEN
        e."general_area" := c ->> 'general_area';
    END IF;
    IF c ? 'area_place_id' THEN
        e."area_place_id" := CAST ( c ->> 'area_place_id' AS INTEGER );
    END IF;
    IF c ? 'starts_at' THEN
        e."starts_at" := CAST ( c ->> 'starts_at' AS TIMESTAMPTZ );
    END IF;
    IF c ? 'ends_at' THEN
        e."ends_at" := CAST ( c ->> 'ends_at' AS TIMESTAMPTZ );
    END IF;
    IF c ? 'visibility' THEN
        e."visibility" := CAST ( c ->> 'visibility' AS "event_visibility" );
    END IF;
    IF c ? 'location_reveal_at' THEN
        e."location_reveal_at" := CAST ( c ->> 'location_reveal_at' AS TIMESTAMPTZ );
    END IF;
    IF c ? 'location_requires_rsvp' THEN
        e."location_requires_rsvp" := COALESCE ( CAST ( c ->> 'location_requires_rsvp' AS BOOLEAN ), TRUE );
    END IF;
    IF c ? 'capacity' THEN
        e."capacity" := CAST ( c ->> 'capacity' AS SMALLINT );
    END IF;
    IF c ? 'event_type_code' THEN
        SELECT "event_type_id"
        INTO e."event_type_id"
        FROM "event_type"
        WHERE "code" = c ->> 'event_type_code';
        IF e."event_type_id" IS NULL THEN
            RAISE EXCEPTION 'Unknown event type %', c ->> 'event_type_code';
        END IF;
    END IF;
    IF c ? 'publish'
        AND CAST ( c ->> 'publish' AS BOOLEAN )
        AND old."status" = 'draft'
    THEN
        e."status" := 'scheduled';
    END IF;

    IF e."visibility" = 'org'
        AND e."host_org_id" IS NULL
    THEN
        RAISE EXCEPTION 'Crew-only events have to be hosted as a crew';
    END IF;
    IF e."starts_at" IS DISTINCT FROM old."starts_at"
        AND e."starts_at" < NOW() - INTERVAL '1 hour'
    THEN
        RAISE EXCEPTION 'Start time is in the past';
    END IF;

    UPDATE "event"
    SET
        "title" = e."title"
        , "description" = e."description"
        , "house_rules" = e."house_rules"
        , "general_area" = e."general_area"
        , "area_place_id" = e."area_place_id"
        , "event_type_id" = e."event_type_id"
        , "starts_at" = e."starts_at"
        , "ends_at" = e."ends_at"
        , "visibility" = e."visibility"
        , "location_reveal_at" = e."location_reveal_at"
        , "location_requires_rsvp" = e."location_requires_rsvp"
        , "capacity" = e."capacity"
        , "status" = e."status"
    WHERE "event_id" = p_event
    RETURNING *
    INTO e;

    -- The spot.
    IF c ? 'spot'
        AND JSONB_TYPEOF(c -> 'spot') = 'null'
    THEN
        DELETE FROM "event_location"
        WHERE "event_id" = p_event;
        v_spot_changed := FOUND;
    ELSIF c ?| ARRAY['place_name', 'address', 'latitude', 'longitude', 'meet_notes', 'route_url'] THEN
        SELECT *
        INTO loc
        FROM "event_location"
        WHERE "event_id" = p_event;
        IF NOT FOUND THEN
            loc."event_id" := p_event;
        END IF;
        IF c ? 'place_name' THEN
            loc."place_name" := NULLIF ( TRIM(c ->> 'place_name'), '' );
        END IF;
        IF c ? 'address' THEN
            loc."address" := NULLIF ( TRIM(c ->> 'address'), '' );
        END IF;
        IF c ? 'latitude' THEN
            loc."latitude" := CAST ( c ->> 'latitude' AS NUMERIC );
        END IF;
        IF c ? 'longitude' THEN
            loc."longitude" := CAST ( c ->> 'longitude' AS NUMERIC );
        END IF;
        IF c ? 'meet_notes' THEN
            loc."meet_notes" := NULLIF ( TRIM(c ->> 'meet_notes'), '' );
        END IF;
        IF c ? 'route_url' THEN
            loc."route_url" := NULLIF ( TRIM(c ->> 'route_url'), '' );
        END IF;
        loc."place_name" := COALESCE ( loc."place_name", 'Spot' );

        INSERT INTO "event_location"
        (
            "event_id"
            , "place_name"
            , "address"
            , "latitude"
            , "longitude"
            , "meet_notes"
            , "route_url"
        )
        VALUES
        (
            p_event
            , loc."place_name"
            , loc."address"
            , loc."latitude"
            , loc."longitude"
            , loc."meet_notes"
            , loc."route_url"
        )
        ON CONFLICT ("event_id") DO UPDATE
        SET
            "place_name" = EXCLUDED."place_name"
            , "address" = EXCLUDED."address"
            , "latitude" = EXCLUDED."latitude"
            , "longitude" = EXCLUDED."longitude"
            , "meet_notes" = EXCLUDED."meet_notes"
            , "route_url" = EXCLUDED."route_url"
        WHERE
            ("event_location"."place_name", "event_location"."address", "event_location"."latitude",
             "event_location"."longitude", "event_location"."meet_notes")
                IS DISTINCT FROM
            (EXCLUDED."place_name", EXCLUDED."address", EXCLUDED."latitude", EXCLUDED."longitude", EXCLUDED."meet_notes")
            OR "event_location"."route_url" IS DISTINCT FROM EXCLUDED."route_url";
        v_spot_changed := FOUND;
    END IF;

    -- Side effects riders care about. Update text never contains the spot itself.
    IF e."starts_at" IS DISTINCT FROM old."starts_at"
        OR e."ends_at" IS DISTINCT FROM old."ends_at"
    THEN
        INSERT INTO "event_update"
        (
            "event_id"
            , "posted_by"
            , "update_kind"
            , "body"
        )
        VALUES
        (
            p_event
            , me
            , 'time_change'
            , 'The host changed the time — check the event for the new one.'
        );
    END IF;
    IF v_spot_changed
        AND old."status" <> 'draft'
    THEN
        INSERT INTO "event_update"
        (
            "event_id"
            , "posted_by"
            , "update_kind"
            , "body"
        )
        VALUES
        (
            p_event
            , me
            , 'location_change'
            , 'The host changed the spot. If you can see it, check it again before you roll out.'
        );
    END IF;
    -- Tightening who can see it shouldn't kick out people already coming: they get invited.
    IF e."visibility" IS DISTINCT FROM old."visibility" THEN
        INSERT INTO "event_invite"
        (
            "event_id"
            , "invited_rider_id"
            , "invited_by"
        )
        SELECT
            p_event
            , "event_rsvp"."rider_id"
            , me
        FROM "event_rsvp"
        WHERE
            "event_rsvp"."event_id" = p_event
            AND "event_rsvp"."response" IN ('going', 'maybe', 'waitlist')
            AND NOT "fn_can_manage_event"(p_event, "event_rsvp"."rider_id")
        ON CONFLICT ("event_id", "invited_rider_id") WHERE "invited_rider_id" IS NOT NULL
        DO UPDATE
        SET "status" = 'sent'
        WHERE "event_invite"."status" = 'revoked';
    END IF;
    IF e."capacity" IS DISTINCT FROM old."capacity" THEN
        PERFORM "fn_promote_waitlist"(p_event);
    END IF;
    RETURN e;
END $$;
