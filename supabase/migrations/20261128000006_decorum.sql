-- =============================================================================
-- 006_decorum.sql
-- Good conduct as workflow (encourage, never force):
--   * tunable settings table + platform staff roles
--   * 18+ self-attestation and terms acceptance at sign-up
--   * lot permission records on saved spots -> event permission status
--   * ride-out coordination with local officials + on-ride roles
--   * house-rules acknowledgment on RSVP
--   * after-event report (feeds the proving-ground stats in 009)
-- See docs/concept.md.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Fix: the audit trigger must write to audit_log with owner rights. Until now
-- it only fired inside SECURITY DEFINER workflow functions; tables riders edit
-- directly (spot_permission, event_coordination ...) need it to work too.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION "public"."fn_audit_row"()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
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

-- -----------------------------------------------------------------------------
-- Tunable settings. Change values with an UPDATE in a new migration.
-- -----------------------------------------------------------------------------
CREATE TABLE "public"."app_setting"
(
    "key"             TEXT PRIMARY KEY
    , "value"         JSONB NOT NULL
    , "description"   TEXT NOT NULL
    , "updated_at"    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
INSERT INTO "public"."app_setting"
(
    "key"
    , "value"
    , "description"
)
VALUES
    ('terms_version',                '"2026-11-28"', 'Current terms of use version riders accept at sign-up (18+, ride at your own risk)')
    , ('event_chat_hide_days_default', '1',            'Days after an event ends before its chat is hidden from members (host may choose 1-7)')
    , ('event_chat_purge_days',        '30',           'Days after an event ends before its chat is permanently deleted (admin review window)')
    , ('stats_min_events_per_cell',    '3',            'Public stats rows covering fewer events than this are suppressed');

CREATE OR REPLACE FUNCTION "public"."fn_setting"
(
    p_key TEXT
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT "value"
    FROM "app_setting"
    WHERE "key" = p_key;
$$;

-- -----------------------------------------------------------------------------
-- Platform staff (app-wide moderation). Proper BoltStack has its own staff
-- table in 008 — the two are deliberately separate.
-- -----------------------------------------------------------------------------
CREATE TYPE "public"."staff_role" AS ENUM ('app_admin', 'moderator');

CREATE TABLE "public"."platform_staff"
(
    "rider_id"        UUID NOT NULL REFERENCES "public"."rider" ON DELETE CASCADE
    , "role"          "public"."staff_role" NOT NULL
    , "granted_by"    UUID REFERENCES "public"."rider"
    , "granted_at"    TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , PRIMARY KEY ("rider_id", "role")
);
CREATE TRIGGER "tr_platform_staff_audit" AFTER INSERT OR UPDATE OR DELETE ON "public"."platform_staff"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_audit_row"('rider_id');

CREATE OR REPLACE FUNCTION "public"."fn_is_staff"
(
    p_rider UUID
    , p_role "public"."staff_role" DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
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

-- -----------------------------------------------------------------------------
-- 18+ and terms. No birth date is stored — only the attestation.
-- -----------------------------------------------------------------------------
ALTER TABLE "public"."rider"
    ADD COLUMN "age_attested_at" TIMESTAMPTZ
    , ADD COLUMN "terms_version" TEXT
    , ADD COLUMN "terms_accepted_at" TIMESTAMPTZ;

DROP FUNCTION "public"."fn_create_profile"(TEXT, TEXT, TEXT);
CREATE OR REPLACE FUNCTION "public"."fn_create_profile"
(
    p_handle            TEXT
    , p_attest_18       BOOLEAN                     -- "I am 18 or older"
    , p_accept_terms    BOOLEAN                     -- "I accept the terms; I ride at my own risk"
    , p_display_name    TEXT DEFAULT NULL
    , p_home_area       TEXT DEFAULT NULL
)
RETURNS "public"."rider"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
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

-- =============================================================================
-- LOT PERMISSION
-- =============================================================================
-- Recorded against a saved spot. Contact details are private to whoever owns
-- the spot; everyone else only ever sees the resulting status.
CREATE TABLE "public"."spot_permission"
(
    "spot_permission_id"    UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , "spot_id"             UUID NOT NULL REFERENCES "public"."spot" ON DELETE CASCADE
    , "permission_type"     TEXT NOT NULL CHECK ("permission_type" IN
                            ('owner_written', 'owner_verbal', 'manager_written', 'manager_verbal',
                             'public_venue', 'permit', 'rented'))
    , "granted_by_name"     TEXT                    -- 'Dave, property manager'
    , "granted_by_contact"  TEXT                    -- phone/email of the owner — private
    , "granted_on"          DATE NOT NULL
    , "expires_on"          DATE                    -- NULL = open-ended
    , "scope_notes"         TEXT                    -- 'Sundays 10-4, stay off the grass, gone by dark'
    , "document_url"        TEXT                    -- photo/scan of written permission (storage)
    , "recorded_by"         UUID NOT NULL REFERENCES "public"."rider"
    , "revoked_at"          TIMESTAMPTZ
    , "revoked_reason"      TEXT
    , "created_at"          TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , CHECK ("expires_on" IS NULL OR "expires_on" >= "granted_on")
);
CREATE INDEX "ix_spot_permission_spot" ON "public"."spot_permission" ("spot_id");
CREATE TRIGGER "tr_spot_permission_audit" AFTER INSERT OR UPDATE OR DELETE ON "public"."spot_permission"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_audit_row"('spot_permission_id');

-- Status for an event, as anyone who can see the event may see it.
--   not_applicable = moving event (ride out) / no fixed spot type
--   confirmed      = a live permission covers the event date
--   expired        = permission exists but lapsed or was revoked before the event date
--   unconfirmed    = nothing on file
CREATE OR REPLACE FUNCTION "public"."fn_event_permission_status"
(
    p_event UUID
)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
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

-- =============================================================================
-- RIDE-OUT COORDINATION + ROLES
-- =============================================================================
CREATE TABLE "public"."event_coordination"
(
    "event_id"          UUID PRIMARY KEY REFERENCES "public"."event" ON DELETE CASCADE
    , "agency_name"     TEXT NOT NULL               -- 'Portage PD', 'Kalamazoo County Sheriff', 'City of Portage'
    , "agency_kind"     TEXT NOT NULL DEFAULT 'police'
                        CHECK ("agency_kind" IN ('police', 'sheriff', 'state_police', 'municipality', 'parks', 'other'))
    , "contact_name"    TEXT                        -- private to hosts
    , "contact_info"    TEXT                        -- private to hosts
    , "contacted_on"    DATE NOT NULL
    , "method"          TEXT CHECK ("method" IN ('in_person', 'phone', 'email', 'permit_application', 'other'))
    , "permit_number"   TEXT
    , "escort_provided" BOOLEAN NOT NULL DEFAULT FALSE
    , "outcome_notes"   TEXT                        -- 'they asked us to stay off Westnedge after 6'
    , "recorded_by"     UUID NOT NULL REFERENCES "public"."rider"
    , "created_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , "updated_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE TRIGGER "tr_event_coordination_touch" BEFORE UPDATE ON "public"."event_coordination"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_touch_updated_at"();
CREATE TRIGGER "tr_event_coordination_audit" AFTER INSERT OR UPDATE OR DELETE ON "public"."event_coordination"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_audit_row"('event_id');

CREATE TABLE "public"."event_role"
(
    "event_id"          UUID NOT NULL REFERENCES "public"."event" ON DELETE CASCADE
    , "rider_id"        UUID NOT NULL REFERENCES "public"."rider" ON DELETE CASCADE
    , "role"            TEXT NOT NULL CHECK ("role" IN
                        ('road_captain', 'sweep', 'marshal', 'medic', 'photographer', 'lot_lead'))
    , "assigned_by"     UUID NOT NULL REFERENCES "public"."rider"
    , PRIMARY KEY ("event_id", "rider_id", "role")
);

-- =============================================================================
-- HOUSE RULES ACKNOWLEDGMENT
-- =============================================================================
ALTER TABLE "public"."event_rsvp" ADD COLUMN "rules_acknowledged_at" TIMESTAMPTZ;

-- Same as 005's version plus p_ack_rules. Going/maybe on an event with house
-- rules requires acknowledging them. Hosts wrote the rules, so they're exempt.
DROP FUNCTION "public"."fn_submit_rsvp"(UUID, "public"."rsvp_response", UUID, SMALLINT, TEXT);
CREATE OR REPLACE FUNCTION "public"."fn_submit_rsvp"
(
    p_event         UUID
    , p_response    "public"."rsvp_response"
    , p_ack_rules   BOOLEAN  DEFAULT FALSE
    , p_bike_id     UUID     DEFAULT NULL
    , p_plus_ones   SMALLINT DEFAULT 0
    , p_note        TEXT     DEFAULT NULL
)
RETURNS "public"."event_rsvp"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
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

-- =============================================================================
-- AFTER-EVENT REPORT
-- =============================================================================
CREATE TABLE "public"."event_report"
(
    "event_id"              UUID PRIMARY KEY REFERENCES "public"."event" ON DELETE CASCADE
    , "filed_by"            UUID NOT NULL REFERENCES "public"."rider"
    , "attendance_estimate" INTEGER CHECK ("attendance_estimate" >= 0)   -- headcount incl. people not on the app
    , "lot_left_clean"      BOOLEAN                 -- NULL for ride outs
    , "incident_count"      SMALLINT NOT NULL DEFAULT 0 CHECK ("incident_count" >= 0)
    , "incident_summary"    TEXT                    -- crashes, injuries, property damage, conflicts
    , "police_contact"      TEXT NOT NULL DEFAULT 'none'
                            CHECK ("police_contact" IN ('none', 'friendly_check', 'asked_to_leave',
                                                        'warning', 'citation', 'escort', 'shutdown'))
    , "notes"               TEXT
    , "filed_at"            TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , "updated_at"          TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , CHECK ("incident_count" = 0 OR "incident_summary" IS NOT NULL)
);
CREATE TRIGGER "tr_event_report_touch" BEFORE UPDATE ON "public"."event_report"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_touch_updated_at"();
CREATE TRIGGER "tr_event_report_audit" AFTER INSERT OR UPDATE OR DELETE ON "public"."event_report"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_audit_row"('event_id');

-- Host files (or amends) the report once the event has started; marks it completed.
CREATE OR REPLACE FUNCTION "public"."fn_file_event_report"
(
    p_event                 UUID
    , p_attendance_estimate INTEGER
    , p_lot_left_clean      BOOLEAN  DEFAULT NULL
    , p_incident_count      SMALLINT DEFAULT 0
    , p_incident_summary    TEXT     DEFAULT NULL
    , p_police_contact      TEXT     DEFAULT 'none'
    , p_notes               TEXT     DEFAULT NULL
)
RETURNS "public"."event_report"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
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

-- =============================================================================
-- What every attendee sees: the decorum badges for an event, no private details.
-- =============================================================================
-- Yes/no flags for the badges: callers can't read the underlying host-only tables.
CREATE OR REPLACE FUNCTION "public"."fn_event_flags"
(
    p_event UUID
    , OUT o_coordinated BOOLEAN
    , OUT o_report_filed BOOLEAN
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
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

CREATE VIEW "public"."vw_event_decorum" WITH (security_invoker = TRUE) AS
SELECT
    "event"."event_id"
    , "public"."fn_event_permission_status"("event"."event_id") "permission_status"
    , ("public"."fn_event_flags"("event"."event_id"))."o_coordinated" "officials_coordinated"
    , NULLIF ( BTRIM("event"."house_rules"), '' ) IS NOT NULL "has_house_rules"
    ,
    (
        SELECT
            "event_rsvp"."rules_acknowledged_at" IS NOT NULL
            OR "public"."fn_can_manage_event"("event"."event_id", "public"."fn_me"())
        FROM "public"."event_rsvp"
        WHERE
            "event_rsvp"."event_id" = "event"."event_id"
            AND "event_rsvp"."rider_id" = "public"."fn_me"()
    ) "i_acknowledged_rules"
    ,
    (
        SELECT JSONB_AGG(
            JSONB_BUILD_OBJECT('role', "event_role"."role", 'handle', "rider"."handle")
            ORDER BY "event_role"."role"
        )
        FROM
            "public"."event_role"
            INNER JOIN "public"."rider" ON "rider"."rider_id" = "event_role"."rider_id"
        WHERE "event_role"."event_id" = "event"."event_id"
    ) "roles"
    , ("public"."fn_event_flags"("event"."event_id"))."o_report_filed" "report_filed"
FROM "public"."event";

-- =============================================================================
-- ACCESS RULES
-- =============================================================================
ALTER TABLE "public"."app_setting"        ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."platform_staff"     ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."spot_permission"    ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."event_coordination" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."event_role"         ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."event_report"       ENABLE ROW LEVEL SECURITY;

CREATE POLICY "p_app_setting_read" ON "public"."app_setting" FOR SELECT TO "authenticated" USING (TRUE);

CREATE POLICY "p_platform_staff_read" ON "public"."platform_staff"
FOR SELECT
TO "authenticated"
USING
(
    "rider_id" = "public"."fn_me"()
    OR "public"."fn_is_staff"("public"."fn_me"())
);

-- Permission records: same owners as the spot. Moderators can read.
CREATE POLICY "p_spot_permission_owner" ON "public"."spot_permission"
FOR ALL
TO "authenticated"
USING
(
    EXISTS
    (
        SELECT 1
        FROM "public"."spot"
        WHERE
            "spot"."spot_id" = "spot_permission"."spot_id"
            AND
            (
                "spot"."owner_rider_id" = "public"."fn_me"()
                OR
                (
                    "spot"."owner_org_id" IS NOT NULL
                    AND "public"."fn_is_org_admin"("spot"."owner_org_id", "public"."fn_me"())
                )
            )
    )
)
WITH CHECK
(
    "recorded_by" = "public"."fn_me"()
    AND EXISTS
    (
        SELECT 1
        FROM "public"."spot"
        WHERE
            "spot"."spot_id" = "spot_permission"."spot_id"
            AND
            (
                "spot"."owner_rider_id" = "public"."fn_me"()
                OR
                (
                    "spot"."owner_org_id" IS NOT NULL
                    AND "public"."fn_is_org_admin"("spot"."owner_org_id", "public"."fn_me"())
                )
            )
    )
);
CREATE POLICY "p_spot_permission_staff" ON "public"."spot_permission"
FOR SELECT
TO "authenticated"
USING ("public"."fn_is_staff"("public"."fn_me"(), 'moderator'));

-- Coordination details: hosts only (attendees see the badge via vw_event_decorum).
CREATE POLICY "p_event_coordination_hosts" ON "public"."event_coordination"
FOR ALL
TO "authenticated"
USING ("public"."fn_can_manage_event"("event_id", "public"."fn_me"()))
WITH CHECK
(
    "public"."fn_can_manage_event"("event_id", "public"."fn_me"())
    AND "recorded_by" = "public"."fn_me"()
);

CREATE POLICY "p_event_role_read" ON "public"."event_role"
FOR SELECT
TO "authenticated"
USING ("public"."fn_can_see_event"("event_id", "public"."fn_me"()));
CREATE POLICY "p_event_role_hosts" ON "public"."event_role"
FOR ALL
TO "authenticated"
USING ("public"."fn_can_manage_event"("event_id", "public"."fn_me"()))
WITH CHECK
(
    "public"."fn_can_manage_event"("event_id", "public"."fn_me"())
    AND "assigned_by" = "public"."fn_me"()
);

-- Reports: hosts and moderators read; writes through fn_file_event_report only.
CREATE POLICY "p_event_report_read" ON "public"."event_report"
FOR SELECT
TO "authenticated"
USING
(
    "public"."fn_can_manage_event"("event_id", "public"."fn_me"())
    OR "public"."fn_is_staff"("public"."fn_me"(), 'moderator')
);
