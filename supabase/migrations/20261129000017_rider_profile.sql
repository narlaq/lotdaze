-- =============================================================================
-- 017_rider_profile.sql — a deliberately small rider profile (this isn't social media):
-- handle + picture, garage, and the crews the rider CHOSE to show. Everything still follows the
-- rider's profile circle (015); crews additionally need the rider's opt-in per membership and the
-- crew itself to be listed (an unlisted crew is never revealed through a member's profile).
-- =============================================================================
SET search_path = public, private, extensions;

ALTER TABLE "public"."org_member" ADD COLUMN "show_on_profile" BOOLEAN NOT NULL DEFAULT FALSE;

-- Show / hide one of my memberships on my profile.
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
REVOKE EXECUTE ON FUNCTION "public"."fn_show_crew_on_profile"(UUID, BOOLEAN) FROM PUBLIC, "anon";
GRANT EXECUTE ON FUNCTION "public"."fn_show_crew_on_profile"(UUID, BOOLEAN) TO "authenticated";

-- Profile view gains `crews` (only shown memberships of listed crews, inside the profile circle).
CREATE OR REPLACE VIEW "public"."vw_rider_profile" AS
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
    , CASE
        WHEN "show_profile" THEN
        (
            SELECT JSONB_AGG(
                JSONB_BUILD_OBJECT(
                    'org_id', "org"."org_id"
                    , 'name', "org"."name"
                    , 'slug', "org"."slug"
                    , 'org_type', "org"."org_type"
                    , 'role', "org_member"."role"
                )
                ORDER BY "org"."name"
            )
            FROM
                "public"."org_member"
                INNER JOIN "public"."org" ON "org"."org_id" = "org_member"."org_id"
            WHERE
                "org_member"."rider_id" = "rider"."rider_id"
                AND "org_member"."status" = 'active'
                AND "org_member"."show_on_profile"
                AND "org"."status" = 'active'
                AND "org"."is_listed"
        )
      END "crews"
    , "private"."fn_relation"("private"."fn_me"(), "rider"."rider_id") "relation"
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

-- My crews list shows whether each one is on my profile.
CREATE OR REPLACE VIEW "public"."vw_my_orgs" WITH (security_invoker = TRUE) AS
SELECT
    "org"."org_id"
    , "org"."name"
    , "org"."slug"
    , "org"."org_type"
    , "org"."avatar_url"
    , "org"."home_area"
    , "org"."parent_org_id"
    , "Parent"."name" "parent_org_name"
    , "org_member"."role"
    , "org_member"."status" "membership_status"
    , "org_member"."title"
    , "org_member"."joined_at"
    ,
    (
        SELECT COUNT(*)
        FROM "public"."org_member" "Roster"
        WHERE
            "Roster"."org_id" = "org"."org_id"
            AND "Roster"."status" = 'active'
    ) "member_count"
    , "org_member"."show_on_profile"
FROM
    "public"."org_member"
    INNER JOIN "public"."org" ON "org"."org_id" = "org_member"."org_id"
    LEFT JOIN "public"."org" "Parent" ON "Parent"."org_id" = "org"."parent_org_id"
WHERE
    "org_member"."rider_id" = "private"."fn_me"()
    AND "org_member"."status" IN ('active', 'invited', 'requested');
