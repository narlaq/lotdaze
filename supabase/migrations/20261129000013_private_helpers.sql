-- =============================================================================
-- 013_private_helpers.sql
-- Move internal helpers out of the API.
--
-- Supabase's Data API exposes every function in `public` that a role can
-- execute. RLS policies need riders to have EXECUTE on helpers like
-- fn_are_friends / fn_org_role, so in `public` those were callable as RPCs
-- (e.g. "are these two riders friends?"). Schema `private` is not exposed by the
-- API, so policies can still use them but nobody can call them directly.
--
-- Moving a function keeps its identity (OID): policies, views, triggers and
-- grants that reference it keep working. Functions that call helpers by name get
-- `private` added to their search_path below.
-- =============================================================================

CREATE SCHEMA IF NOT EXISTS "private";
REVOKE ALL ON SCHEMA "private" FROM PUBLIC;
GRANT USAGE ON SCHEMA "private" TO "authenticated";      -- policies run helpers as the rider; still NOT API-exposed

ALTER FUNCTION "public"."fn_touch_updated_at"()                                   SET SCHEMA "private";
ALTER FUNCTION "public"."fn_audit_row"()                                          SET SCHEMA "private";
ALTER FUNCTION "public"."fn_org_no_cycle"()                                       SET SCHEMA "private";
ALTER FUNCTION "public"."fn_me"()                                                 SET SCHEMA "private";
ALTER FUNCTION "public"."fn_require_me"()                                         SET SCHEMA "private";
ALTER FUNCTION "public"."fn_is_blocked"(UUID, UUID)                               SET SCHEMA "private";
ALTER FUNCTION "public"."fn_are_friends"(UUID, UUID)                              SET SCHEMA "private";
ALTER FUNCTION "public"."fn_org_role"(UUID, UUID)                                 SET SCHEMA "private";
ALTER FUNCTION "public"."fn_is_org_admin"(UUID, UUID)                             SET SCHEMA "private";
ALTER FUNCTION "public"."fn_member_status"(UUID, UUID)                            SET SCHEMA "private";
ALTER FUNCTION "public"."fn_org_is_listed"(UUID)                                  SET SCHEMA "private";
ALTER FUNCTION "public"."fn_can_manage_event"(UUID, UUID)                         SET SCHEMA "private";
ALTER FUNCTION "public"."fn_can_see_event"(UUID, UUID)                            SET SCHEMA "private";
ALTER FUNCTION "public"."fn_can_see_location"(UUID, UUID)                         SET SCHEMA "private";
ALTER FUNCTION "public"."fn_promote_waitlist"(UUID)                               SET SCHEMA "private";
ALTER FUNCTION "public"."fn_setting"(TEXT)                                        SET SCHEMA "private";
ALTER FUNCTION "public"."fn_is_staff"(UUID, "public"."staff_role")                SET SCHEMA "private";
ALTER FUNCTION "public"."fn_event_permission_status"(UUID)                        SET SCHEMA "private";
ALTER FUNCTION "public"."fn_event_flags"(UUID)                                    SET SCHEMA "private";
ALTER FUNCTION "public"."fn_event_chat_times"("public"."event")                   SET SCHEMA "private";
ALTER FUNCTION "public"."fn_tr_event_chat"()                                      SET SCHEMA "private";
ALTER FUNCTION "public"."fn_tr_rsvp_chat"()                                       SET SCHEMA "private";
ALTER FUNCTION "public"."fn_tr_org_chat"()                                        SET SCHEMA "private";
ALTER FUNCTION "public"."fn_tr_org_member_chat"()                                 SET SCHEMA "private";
ALTER FUNCTION "public"."fn_tr_event_default_area"()                              SET SCHEMA "private";
ALTER FUNCTION "public"."fn_is_conv_member"(UUID, UUID)                           SET SCHEMA "private";
ALTER FUNCTION "public"."fn_can_see_conversation"(UUID, UUID)                     SET SCHEMA "private";
ALTER FUNCTION "public"."fn_run_chat_lifecycle"()                                 SET SCHEMA "private";
ALTER FUNCTION "public"."fn_permission_status_internal"(UUID)                     SET SCHEMA "private";
ALTER FUNCTION "public"."fn_miles"(NUMERIC, NUMERIC, NUMERIC, NUMERIC)            SET SCHEMA "private";

-- Every function with a pinned search_path can now also see `private`.
DO $$
DECLARE
    f RECORD;
BEGIN
    FOR f IN
        SELECT
            CAST ( "pg_proc"."oid" AS REGPROCEDURE ) "sig"
            ,
            (
                SELECT SUBSTRING("Setting" FROM 'search_path=(.*)')
                FROM UNNEST("pg_proc"."proconfig") "Setting"
                WHERE "Setting" LIKE 'search_path=%'
            ) "sp"
        FROM
            "pg_proc"
            INNER JOIN "pg_namespace" ON "pg_namespace"."oid" = "pg_proc"."pronamespace"
        WHERE
            "pg_namespace"."nspname" IN ('public', 'private', 'pbs')
            AND "pg_proc"."prokind" = 'f'
    LOOP
        IF f."sp" IS NOT NULL
            AND f."sp" NOT LIKE '%private%'
        THEN
            EXECUTE FORMAT('ALTER FUNCTION %s SET search_path = %s, private', f."sig", f."sp");
        END IF;
    END LOOP;
END $$;

-- Privileges: riders may run helpers (only through policies/views — not exposed), never the jobs.
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA "private" FROM PUBLIC, "anon";
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA "private" TO "authenticated";
REVOKE EXECUTE ON FUNCTION
    "private"."fn_run_chat_lifecycle"()
    , "private"."fn_promote_waitlist"(UUID)
    , "private"."fn_permission_status_internal"(UUID)
FROM "authenticated";

-- The hourly purge job calls the function by name: point it at the new schema.
DO $$
BEGIN
    IF EXISTS
    (
        SELECT 1
        FROM "pg_extension"
        WHERE "extname" = 'pg_cron'
    )
    THEN
        BEGIN
            PERFORM "cron"."unschedule"('lotdaze-chat-lifecycle');
        EXCEPTION WHEN OTHERS THEN
            NULL;
        END;
        PERFORM "cron"."schedule"('lotdaze-chat-lifecycle', '7 * * * *', 'SELECT private.fn_run_chat_lifecycle()');
    END IF;
END $$;


-- =============================================================================
-- Private by default.
-- New events start invite-only with the spot locked behind an RSVP. Hosts open
-- them up on purpose: Limited (friends / crew) or Public. Nothing about the
-- spot is shown to anyone until the host's own reveal rules say so.
-- =============================================================================
ALTER TABLE "public"."event" ALTER COLUMN "visibility" SET DEFAULT 'invite_only';
ALTER TABLE "public"."event" ALTER COLUMN "location_requires_rsvp" SET DEFAULT TRUE;

CREATE OR REPLACE FUNCTION "public"."fn_create_event"
(
    p_event_type_code           TEXT
    , p_title                   TEXT
    , p_starts_at               TIMESTAMPTZ
    , p_general_area            TEXT
    , p_visibility              "public"."event_visibility" DEFAULT 'invite_only'
    , p_host_org_id             UUID DEFAULT NULL
    , p_ends_at                 TIMESTAMPTZ DEFAULT NULL
    , p_description             TEXT DEFAULT NULL
    , p_house_rules             TEXT DEFAULT NULL
    , p_location_reveal_at      TIMESTAMPTZ DEFAULT NULL
    , p_location_requires_rsvp  BOOLEAN DEFAULT TRUE
    , p_capacity                SMALLINT DEFAULT NULL
    , p_rsvp_closes_at          TIMESTAMPTZ DEFAULT NULL
    , p_place_name              TEXT DEFAULT NULL
    , p_address                 TEXT DEFAULT NULL
    , p_latitude                NUMERIC DEFAULT NULL
    , p_longitude               NUMERIC DEFAULT NULL
    , p_meet_notes              TEXT DEFAULT NULL
    , p_route_url               TEXT DEFAULT NULL
    , p_spot_id                 UUID DEFAULT NULL
    , p_publish                 BOOLEAN DEFAULT TRUE      -- false = save as draft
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


-- Invite-only means invite-only, even inside a crew: a crew-hosted invite-only
-- event is seen by the crew's admins (they manage it) and the people invited,
-- not by every member. Everything else is unchanged.
CREATE OR REPLACE FUNCTION "private"."fn_can_see_event"
(
    p_event UUID
    , p_rider UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    e "event"%ROWTYPE;
BEGIN
    IF p_rider IS NULL THEN
        RETURN FALSE;
    END IF;
    SELECT *
    INTO e
    FROM "event"
    WHERE "event_id" = p_event;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    IF "fn_can_manage_event"(p_event, p_rider) THEN
        RETURN TRUE;
    END IF;
    IF e."status" = 'draft' THEN
        RETURN FALSE;
    END IF;

    -- Blocked by (or blocking) the host or the creator: invisible.
    IF "fn_is_blocked"(p_rider, e."created_by")
        OR
        (
            e."host_rider_id" IS NOT NULL
            AND "fn_is_blocked"(p_rider, e."host_rider_id")
        )
    THEN
        RETURN FALSE;
    END IF;
    -- Banned from the hosting org: invisible.
    IF e."host_org_id" IS NOT NULL
        AND EXISTS
        (
            SELECT 1
            FROM "org_member"
            WHERE
                "org_id" = e."host_org_id"
                AND "rider_id" = p_rider
                AND "status" = 'banned'
        )
    THEN
        RETURN FALSE;
    END IF;

    -- Personally invited, or a member of an invited org.
    IF EXISTS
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
    THEN
        RETURN TRUE;
    END IF;

    -- Members of the hosting org see its events, unless the host made it invite-only.
    IF e."host_org_id" IS NOT NULL
        AND e."visibility" <> 'invite_only'
        AND "fn_org_role"(e."host_org_id", p_rider) IS NOT NULL
    THEN
        RETURN TRUE;
    END IF;

    RETURN CASE e."visibility"
        WHEN 'public'      THEN TRUE
        WHEN 'friends'     THEN "fn_are_friends"(p_rider, COALESCE ( e."host_rider_id", e."created_by" ))
        WHEN 'org'         THEN FALSE          -- members already handled above
        WHEN 'invite_only' THEN FALSE          -- invitees already handled above
    END;
END $$;

-- Who can invite: the host side, always. Guests who are going can pass along
-- an invite only to PUBLIC events — a limited or private event never grows
-- past the circle the host picked.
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

-- Take an invite back. The host side can revoke any invite; whoever sent one
-- can revoke their own. A revoked invite stops granting visibility right away.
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
REVOKE EXECUTE ON FUNCTION "public"."fn_revoke_event_invite"(UUID) FROM PUBLIC, "anon";
GRANT EXECUTE ON FUNCTION "public"."fn_revoke_event_invite"(UUID) TO "authenticated";

-- =============================================================================
-- Reserved names.
-- Riders can't take handles (or crew slugs) that read like platform staff or
-- an official account: admin, mod, staff, support, official, lotdaze, boltstack…
-- Checked on a squashed form so "Platform_Admin", "l0tdaze" and "Lot.Daze"
-- are all caught. Staff accounts are named from the SQL editor (no signed-in
-- rider there), which skips the check.
-- =============================================================================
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
REVOKE EXECUTE ON FUNCTION
    "private"."fn_is_reserved_name"(TEXT)
    , "private"."fn_tr_reserved_name"()
FROM PUBLIC, "anon", "authenticated";

CREATE TRIGGER "tr_rider_reserved_handle" BEFORE INSERT OR UPDATE OF "handle" ON "public"."rider"
    FOR EACH ROW EXECUTE FUNCTION "private"."fn_tr_reserved_name"();
CREATE TRIGGER "tr_org_reserved_slug" BEFORE INSERT OR UPDATE OF "slug" ON "public"."org"
    FOR EACH ROW EXECUTE FUNCTION "private"."fn_tr_reserved_name"();
