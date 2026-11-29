-- =============================================================================
-- 015_people.sql — friends, circles, and who can see whom.
--
-- Decisions (docs/connections.md, answered 2026-11-29):
--   * Three circles: friends / rode with / everyone. "Rode with" = share an active crew, or both
--     went to the same event that has already happened (last 12 months).
--   * Defaults: profile details + home city + DMs → rode with; search → off (opt in);
--     guest lists → friends (+ the host); crew rosters → members only.
--   * Scanning a rider's QR code = instant friends (you chose to show it).
--   * Fix: any signed-in rider could read the whole rider and bike tables. Now a rider row is
--     visible only to people with a reason to see it, and the personal columns (bio, home city,
--     Instagram…) are only readable through views that apply the owner's circles.
-- =============================================================================

-- Helpers live in `private` (013); policies below refer to them by name.
SET search_path = public, private, extensions;

CREATE TYPE "public"."privacy_circle"        AS ENUM ('everyone', 'rode_with', 'friends');
CREATE TYPE "public"."guest_list_visibility" AS ENUM ('everyone', 'friends', 'host');

-- -----------------------------------------------------------------------------
-- 1. Privacy settings: one row per rider, created with the profile.
-- -----------------------------------------------------------------------------
CREATE TABLE "public"."rider_privacy"
(
    "rider_id"          UUID PRIMARY KEY REFERENCES "public"."rider" ON DELETE CASCADE
    , "findable"        BOOLEAN NOT NULL DEFAULT FALSE                                  -- shows up in rider search
    , "profile_circle"  "public"."privacy_circle" NOT NULL DEFAULT 'rode_with'          -- bio, garage, riding styles, Instagram
    , "home_circle"     "public"."privacy_circle" NOT NULL DEFAULT 'rode_with'          -- home city
    , "dm_circle"       "public"."privacy_circle" NOT NULL DEFAULT 'rode_with'          -- who can start a DM (non-friends = request)
    , "guest_list"      "public"."guest_list_visibility" NOT NULL DEFAULT 'friends'     -- who sees me on "who's going"
    , "updated_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
COMMENT ON COLUMN "public"."rider"."is_discoverable" IS 'Superseded by rider_privacy.findable (015). Not used.';
CREATE TRIGGER "tr_rider_privacy_touch" BEFORE UPDATE ON "public"."rider_privacy"
    FOR EACH ROW EXECUTE FUNCTION "private"."fn_touch_updated_at"();
CREATE TRIGGER "tr_rider_privacy_audit" AFTER INSERT OR UPDATE OR DELETE ON "public"."rider_privacy"
    FOR EACH ROW EXECUTE FUNCTION "private"."fn_audit_row"('rider_id');

INSERT INTO "public"."rider_privacy"
(
    "rider_id"
)
SELECT "rider_id"
FROM "public"."rider"
ON CONFLICT DO NOTHING;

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
CREATE TRIGGER "tr_rider_privacy_row" AFTER INSERT ON "public"."rider"
    FOR EACH ROW EXECUTE FUNCTION "private"."fn_tr_rider_privacy_row"();

ALTER TABLE "public"."rider_privacy" ENABLE ROW LEVEL SECURITY;
CREATE POLICY "p_rider_privacy_own" ON "public"."rider_privacy"
FOR ALL
TO "authenticated"
USING ("rider_id" = "private"."fn_me"())
WITH CHECK ("rider_id" = "private"."fn_me"());
GRANT SELECT ON "public"."rider_privacy" TO "authenticated";
GRANT UPDATE
(
    "findable"
    , "profile_circle"
    , "home_circle"
    , "dm_circle"
    , "guest_list"
)
ON "public"."rider_privacy" TO "authenticated";

-- -----------------------------------------------------------------------------
-- 2. The circle rules (private helpers, used by policies, views and functions).
-- -----------------------------------------------------------------------------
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

-- Rode with: an active crew in common, or both went to the same finished event in the last year.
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

-- Does the owner's circle let the viewer in?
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

-- Is this RSVP on the viewer's "who's going" list? Hosts always see their guests; guests choose the rest.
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

ALTER TABLE "public"."org" ADD COLUMN "roster_public" BOOLEAN NOT NULL DEFAULT FALSE;
GRANT UPDATE ("roster_public") ON "public"."org" TO "authenticated";      -- admins only, via p_org_update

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

-- -----------------------------------------------------------------------------
-- 3. Crew rosters: members only, unless the crew opts in.
-- -----------------------------------------------------------------------------

DROP POLICY "p_org_member_read" ON "public"."org_member";
CREATE POLICY "p_org_member_read" ON "public"."org_member"
FOR SELECT
TO "authenticated"
USING
(
    "rider_id" = "private"."fn_me"()
    OR "private"."fn_is_org_admin"("org_id", "private"."fn_me"())
    OR
    (
        "status" = 'active'
        AND NOT "private"."fn_is_blocked"("rider_id", "private"."fn_me"())
        AND
        (
            "private"."fn_org_role"("org_id", "private"."fn_me"()) IS NOT NULL
            OR "private"."fn_org_roster_public"("org_id")
        )
    )
);

-- -----------------------------------------------------------------------------
-- 4. Who can see a rider at all (handle + avatar). Everything personal is masked separately.
-- -----------------------------------------------------------------------------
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

REVOKE EXECUTE ON FUNCTION
    "private"."fn_privacy"(UUID)
    , "private"."fn_rode_with"(UUID, UUID)
    , "private"."fn_circle_ok"(UUID, UUID, "public"."privacy_circle")
    , "private"."fn_rsvp_visible"(UUID, UUID, UUID)
    , "private"."fn_org_roster_public"(UUID)
    , "private"."fn_can_see_rider"(UUID, UUID)
    , "private"."fn_tr_rider_privacy_row"()
FROM PUBLIC, "anon";
GRANT EXECUTE ON FUNCTION
    "private"."fn_privacy"(UUID)
    , "private"."fn_rode_with"(UUID, UUID)
    , "private"."fn_circle_ok"(UUID, UUID, "public"."privacy_circle")
    , "private"."fn_rsvp_visible"(UUID, UUID, UUID)
    , "private"."fn_org_roster_public"(UUID)
    , "private"."fn_can_see_rider"(UUID, UUID)
TO "authenticated";

-- Rider rows: only people with a reason. Columns: only the public card.
DROP POLICY "p_rider_read" ON "public"."rider";
CREATE POLICY "p_rider_read" ON "public"."rider"
FOR SELECT
TO "authenticated"
USING
(
    "auth_subject" = "auth"."uid"()
    OR
    (
        "status" = 'active'
        AND "private"."fn_can_see_rider"("rider_id", "private"."fn_me"())
    )
);
REVOKE SELECT ON "public"."rider" FROM "authenticated";
GRANT SELECT
(
    "rider_id"
    , "handle"
    , "display_name"
    , "avatar_url"
    , "status"
)
ON "public"."rider" TO "authenticated";

-- Garage follows the profile circle.
DROP POLICY "p_bike_read" ON "public"."bike";
CREATE POLICY "p_bike_read" ON "public"."bike"
FOR SELECT
TO "authenticated"
USING
(
    "rider_id" = "private"."fn_me"()
    OR "private"."fn_circle_ok"("private"."fn_me"(), "rider_id", ("private"."fn_privacy"("rider_id"))."profile_circle")
);

-- Guest lists follow each guest's choice. (Counts still include everyone — see fn_event_counts.)
DROP POLICY "p_event_rsvp_read" ON "public"."event_rsvp";
CREATE POLICY "p_event_rsvp_read" ON "public"."event_rsvp"
FOR SELECT
TO "authenticated"
USING ("private"."fn_rsvp_visible"("event_id", "rider_id", "private"."fn_me"()));
DROP POLICY "p_event_checkin_read" ON "public"."event_checkin";
CREATE POLICY "p_event_checkin_read" ON "public"."event_checkin"
FOR SELECT
TO "authenticated"
USING ("private"."fn_rsvp_visible"("event_id", "rider_id", "private"."fn_me"()));

-- Headcounts don't reveal who, so they count every RSVP.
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
REVOKE EXECUTE ON FUNCTION "private"."fn_event_counts"(UUID) FROM PUBLIC, "anon";
GRANT EXECUTE ON FUNCTION "private"."fn_event_counts"(UUID) TO "authenticated";

CREATE OR REPLACE VIEW "public"."vw_event_card" WITH (security_invoker = TRUE) AS
SELECT
    "event"."event_id"
    , "event_type"."code" "event_type_code"
    , "event_type"."name" "event_type"
    , "event"."title"
    , "event"."description"
    , "event"."house_rules"
    , "event"."general_area"
    , "event"."starts_at"
    , "event"."ends_at"
    , "event"."status"
    , "event"."visibility"
    , "event"."capacity"
    , "event"."cover_url"
    , "event"."host_rider_id"
    , "Host"."handle" "host_handle"
    , "event"."host_org_id"
    , "HostOrg"."name" "host_org_name"
    , "event"."location_reveal_at"
    , ("event_location"."event_id" IS NOT NULL) "location_visible"
    , "event_location"."place_name"
    , "event_location"."address"
    , "event_location"."latitude"
    , "event_location"."longitude"
    , "event_location"."meet_notes"
    , "event_location"."route_url"
    , COALESCE ( "Counts"."going", 0 ) "going_count"
    , COALESCE ( "Counts"."maybe", 0 ) "maybe_count"
    , COALESCE ( "Counts"."waitlist", 0 ) "waitlist_count"
    , "Mine"."response" "my_response"
    , "private"."fn_can_manage_event"("event"."event_id", "private"."fn_me"()) "i_can_manage"
FROM
    "public"."event"
    INNER JOIN "public"."event_type" ON "event_type"."event_type_id" = "event"."event_type_id"
    LEFT JOIN "public"."rider" "Host" ON "Host"."rider_id" = "event"."host_rider_id"
    LEFT JOIN "public"."org" "HostOrg" ON "HostOrg"."org_id" = "event"."host_org_id"
    LEFT JOIN "public"."event_location" ON "event_location"."event_id" = "event"."event_id"
    LEFT JOIN LATERAL "private"."fn_event_counts"("event"."event_id") "Counts" ON TRUE
    LEFT JOIN "public"."event_rsvp" "Mine" ON "Mine"."event_id" = "event"."event_id"
        AND "Mine"."rider_id" = "private"."fn_me"();

-- -----------------------------------------------------------------------------
-- 5. Views that show personal columns. These run with the owner's rights (not the caller's),
--    so each one filters explicitly and masks by circle. Never add a definer view without both.
-- -----------------------------------------------------------------------------

-- Me, all columns, plus my privacy settings.
CREATE VIEW "public"."vw_me" AS
SELECT
    "rider"."rider_id"
    , "rider"."handle"
    , "rider"."display_name"
    , "rider"."bio"
    , "rider"."avatar_url"
    , "rider"."home_area"
    , "rider"."home_place_id"
    , "rider"."instagram"
    , "rider"."share_stats"
    , "rider"."status"
    , "rider"."created_at"
    , "rider"."age_attested_at"
    , "rider"."terms_version"
    , "rider_privacy"."findable"
    , "rider_privacy"."profile_circle"
    , "rider_privacy"."home_circle"
    , "rider_privacy"."dm_circle"
    , "rider_privacy"."guest_list"
FROM
    "public"."rider"
    LEFT JOIN "public"."rider_privacy" ON "rider_privacy"."rider_id" = "rider"."rider_id"
WHERE "rider"."auth_subject" = "auth"."uid"();

-- Someone's profile, as I'm allowed to see it.
DROP VIEW "public"."vw_rider_profile";
CREATE VIEW "public"."vw_rider_profile" AS
SELECT
    "rider"."rider_id"
    , "rider"."handle"
    , "rider"."display_name"
    , "rider"."avatar_url"
    , CASE
        WHEN "show_profile" THEN "rider"."bio"
      END "bio"
    , CASE
        WHEN "show_home" THEN "rider"."home_area"
      END "home_area"
    , CASE
        WHEN "show_profile" THEN "rider"."instagram"
      END "instagram"
    , CASE
        WHEN "show_profile" THEN
        (
            SELECT ARRAY_AGG("riding_style"."name" ORDER BY "riding_style"."name")
            FROM
                "public"."rider_riding_style"
                INNER JOIN "public"."riding_style" USING ("riding_style_id")
            WHERE "rider_riding_style"."rider_id" = "rider"."rider_id"
        )
      END "riding_styles"
    , CASE
        WHEN "show_profile" THEN
        (
            SELECT JSONB_AGG(
                JSONB_BUILD_OBJECT(
                    'bike_id', "bike"."bike_id"
                    , 'make', "bike"."make"
                    , 'model', "bike"."model"
                    , 'year', "bike"."model_year"
                    , 'nickname', "bike"."nickname"
                    , 'photo_url', "bike"."photo_url"
                    , 'is_primary', "bike"."is_primary"
                )
                ORDER BY "bike"."is_primary" DESC, "bike"."created_at"
            )
            FROM "public"."bike"
            WHERE "bike"."rider_id" = "rider"."rider_id"
        )
      END "garage"
    , "private"."fn_are_friends"("rider"."rider_id", "private"."fn_me"()) "is_friend"
    , "private"."fn_rode_with"("rider"."rider_id", "private"."fn_me"()) "rode_with"
FROM
    "public"."rider"
    CROSS JOIN LATERAL
    (
        SELECT
            "private"."fn_circle_ok"("private"."fn_me"(), "rider"."rider_id", ("private"."fn_privacy"("rider"."rider_id"))."profile_circle") "show_profile"
            , "private"."fn_circle_ok"("private"."fn_me"(), "rider"."rider_id", ("private"."fn_privacy"("rider"."rider_id"))."home_circle") "show_home"
    ) "Show"
WHERE
    "rider"."status" = 'active'
    AND "private"."fn_can_see_rider"("rider"."rider_id", "private"."fn_me"());

-- My people: friends, requests both ways, and riders I blocked.
DROP VIEW "public"."vw_my_connections";
CREATE VIEW "public"."vw_my_connections" AS
SELECT
    "Other"."rider_id"
    , "Other"."handle"
    , "Other"."display_name"
    , "Other"."avatar_url"
    , CASE
        WHEN "connection"."status" = 'accepted'
            AND "private"."fn_circle_ok"("private"."fn_me"(), "Other"."rider_id", ("private"."fn_privacy"("Other"."rider_id"))."home_circle")
            THEN "Other"."home_area"
      END "home_area"
    , "connection"."status"
    , CASE
        WHEN "connection"."status" = 'pending' AND "connection"."requested_by" = "private"."fn_me"() THEN 'outgoing'
        WHEN "connection"."status" = 'pending' THEN 'incoming'
        ELSE CAST ( "connection"."status" AS TEXT )
      END "relation"
    , "connection"."requested_at"
    , "connection"."responded_at"
FROM
    "public"."connection"
    INNER JOIN "public"."rider" "Other" ON "Other"."rider_id" =
        CASE
            WHEN "connection"."rider_low_id" = "private"."fn_me"() THEN "connection"."rider_high_id"
            ELSE "connection"."rider_low_id"
        END
WHERE
    "private"."fn_me"() IN ("connection"."rider_low_id", "connection"."rider_high_id")
    AND
    (
        "connection"."status" IN ('pending', 'accepted')
        OR
        (
            "connection"."status" = 'blocked'
            AND "connection"."blocked_by" = "private"."fn_me"()   -- you see who YOU blocked, not who blocked you
        )
    );

GRANT SELECT ON
    "public"."vw_me"
    , "public"."vw_rider_profile"
    , "public"."vw_my_connections"
TO "authenticated";

-- -----------------------------------------------------------------------------
-- 6. Finding people.
-- -----------------------------------------------------------------------------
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

-- Exact handle: always works (you already know who you're looking for). One row or none.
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

-- Search: only riders who opted in (findable). Prefix matches first, then fuzzy.
CREATE OR REPLACE FUNCTION "public"."fn_search_riders"
(
    p_query TEXT
    , p_limit INT DEFAULT 20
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

-- "You rode with…": people from your recent finished events you're not connected to yet.
-- Riders who chose "host only" for guest lists are left out.
CREATE OR REPLACE FUNCTION "public"."fn_rode_with_suggestions"
(
    p_days INT DEFAULT 30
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

-- -----------------------------------------------------------------------------
-- 7. QR rider codes: show yours, they scan it, you're friends. Codes last 3 minutes,
--    so a screenshot can't be passed around. Many people can scan the same code.
-- -----------------------------------------------------------------------------
CREATE TABLE "public"."rider_code"
(
    "code"          TEXT PRIMARY KEY
    , "rider_id"    UUID NOT NULL REFERENCES "public"."rider" ON DELETE CASCADE
    , "expires_at"  TIMESTAMPTZ NOT NULL
    , "created_at"  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX "ix_rider_code_rider" ON "public"."rider_code" ("rider_id");
ALTER TABLE "public"."rider_code" ENABLE ROW LEVEL SECURITY;      -- no policies: only the functions below touch it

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

-- Who is this code? (Shown before you tap Add.)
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

-- -----------------------------------------------------------------------------
-- 8. DMs respect the circle. Friends always; otherwise the rider's dm_circle decides who may
--    send a request at all.
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- Grants for the new API functions.
-- -----------------------------------------------------------------------------
REVOKE EXECUTE ON FUNCTION
    "private"."fn_relation"(UUID, UUID)
    , "private"."fn_event_counts"(UUID)
FROM PUBLIC, "anon";
GRANT EXECUTE ON FUNCTION "private"."fn_relation"(UUID, UUID) TO "authenticated";
REVOKE EXECUTE ON FUNCTION
    "public"."fn_find_rider"(TEXT)
    , "public"."fn_search_riders"(TEXT, INT)
    , "public"."fn_rode_with_suggestions"(INT)
    , "public"."fn_my_rider_code"()
    , "public"."fn_peek_rider_code"(TEXT)
    , "public"."fn_redeem_rider_code"(TEXT)
FROM PUBLIC, "anon";
GRANT EXECUTE ON FUNCTION
    "public"."fn_find_rider"(TEXT)
    , "public"."fn_search_riders"(TEXT, INT)
    , "public"."fn_rode_with_suggestions"(INT)
    , "public"."fn_my_rider_code"()
    , "public"."fn_peek_rider_code"(TEXT)
    , "public"."fn_redeem_rider_code"(TEXT)
TO "authenticated";

-- Near-home reads my home city through vw_me now (rider.home_place_id isn't readable directly).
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
