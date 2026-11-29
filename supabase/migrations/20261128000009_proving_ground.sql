-- =============================================================================
-- 009_proving_ground.sql
-- Aggregate-only numbers for justifying future events with municipalities and
-- police: events held, headcount, permission/coordination rates, clean exits,
-- incidents, and how police contacts went.
--
-- * On by default. Opt out in one toggle: rider.share_stats (events you host)
--   or org.share_stats (events your org hosts). Opting out removes those events
--   from every number, past and future.
-- * Only events with a filed after-event report count.
-- * Rows covering fewer than app_setting 'stats_min_events_per_cell' events are
--   suppressed so no single event can be picked out.
-- * Never exposes event names, exact places, or riders.
-- =============================================================================

ALTER TABLE "public"."rider" ADD COLUMN "share_stats" BOOLEAN NOT NULL DEFAULT TRUE;
ALTER TABLE "public"."org"   ADD COLUMN "share_stats" BOOLEAN NOT NULL DEFAULT TRUE;
GRANT UPDATE ("share_stats") ON "public"."rider" TO "authenticated";   -- own row only, via p_rider_update_own
GRANT UPDATE ("share_stats") ON "public"."org"   TO "authenticated";   -- org admins only, via p_org_update

-- One-call toggles for the settings screens.
CREATE OR REPLACE FUNCTION "public"."fn_set_my_stats_sharing"
(
    p_share BOOLEAN
)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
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
SET search_path = public
AS $$
BEGIN
    IF NOT "fn_is_org_admin"(p_org, "fn_require_me"()) THEN
        RAISE EXCEPTION 'Only org admins can change this' USING ERRCODE = '42501';
    END IF;
    UPDATE "org"
    SET "share_stats" = p_share
    WHERE "org_id" = p_org;
END $$;

-- Permission status without the caller-visibility check (stats use only).
CREATE OR REPLACE FUNCTION "public"."fn_permission_status_internal"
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
REVOKE EXECUTE ON FUNCTION "public"."fn_permission_status_internal"(UUID) FROM PUBLIC, "anon", "authenticated";

-- The events that count: reported, and the host hasn't opted out.
CREATE VIEW "public"."vw_stats_events" AS
SELECT
    "event"."event_id"
    , LOWER(BTRIM("event"."general_area")) "area"
    , CAST ( DATE_TRUNC('month', "event"."starts_at" AT TIME ZONE 'America/Detroit') AS DATE ) "month"
    , "event_type"."code" "event_type_code"
    , "event_type"."is_moving"
    , "event_report"."attendance_estimate"
    ,
    (
        SELECT COUNT(*)
        FROM "public"."event_checkin"
        WHERE "event_checkin"."event_id" = "event"."event_id"
    ) "checkins"
    , "public"."fn_permission_status_internal"("event"."event_id") "permission_status"
    , EXISTS
    (
        SELECT 1
        FROM "public"."event_coordination"
        WHERE "event_coordination"."event_id" = "event"."event_id"
    ) "coordinated"
    , "event_report"."lot_left_clean"
    , "event_report"."incident_count"
    , "event_report"."police_contact"
FROM
    "public"."event"
    INNER JOIN "public"."event_type" ON "event_type"."event_type_id" = "event"."event_type_id"
    INNER JOIN "public"."event_report" ON "event_report"."event_id" = "event"."event_id"
    LEFT JOIN "public"."rider" "HostRider" ON "HostRider"."rider_id" = "event"."host_rider_id"
    LEFT JOIN "public"."org" "HostOrg" ON "HostOrg"."org_id" = "event"."host_org_id"
WHERE
    "event"."status" = 'completed'
    AND COALESCE ( "HostRider"."share_stats", "HostOrg"."share_stats", FALSE );
REVOKE ALL ON "public"."vw_stats_events" FROM PUBLIC, "anon", "authenticated";

-- Public numbers by area and month. Anyone can call it (no login) — the output
-- is aggregate-only and small cells are suppressed.
CREATE OR REPLACE FUNCTION "public"."fn_public_stats"
(
    p_area TEXT DEFAULT NULL                      -- 'Portage, MI'; NULL = all areas
    , p_from DATE DEFAULT CAST ( NOW() - INTERVAL '12 months' AS DATE )
    , p_to DATE DEFAULT CAST ( NOW() AS DATE )
)
RETURNS TABLE
(
    "area"                          TEXT
    , "month"                       DATE
    , "events"                      BIGINT
    , "headcount"                   BIGINT      -- host's estimate (includes people not on the app)
    , "checked_in_on_app"           BIGINT
    , "fixed_spot_events"           BIGINT
    , "permission_confirmed_pct"    NUMERIC     -- of fixed-spot events (lot days, shows ...)
    , "ride_outs"                   BIGINT
    , "officials_coordinated_pct"   NUMERIC     -- of ride outs
    , "left_clean_pct"              NUMERIC     -- of fixed-spot events that answered
    , "incident_free_events"        BIGINT
    , "incidents"                   BIGINT
    , "police_contacts"             JSONB       -- {"friendly_check": 2, "warning": 1, ...}; 'none' omitted
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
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
GRANT EXECUTE ON FUNCTION "public"."fn_public_stats"(TEXT, DATE, DATE) TO "anon", "authenticated";

-- A host's or org's track record (signed-in riders). Built on the same opt-out.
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
SET search_path = public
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
