-- =============================================================================
-- 018_crew_manage.sql — crew / club / org pages and management.
--   * Admins edit details (incl. type), join rules, listing, roster visibility.
--   * Rosters with handles for whoever may see them; admins also see requests + invites.
--   * The owner can close the crew (hidden everywhere; history kept).
-- Membership actions already exist (005): fn_join_org (join / request / accept an invite),
-- fn_invite_to_org, fn_review_join_request, fn_set_member_role (owner), fn_remove_member,
-- fn_leave_org (also declines an invite / cancels a request).
-- =============================================================================
SET search_path = public, private, extensions;

GRANT UPDATE ("org_type") ON "public"."org" TO "authenticated";         -- admins only, via p_org_update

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
REVOKE EXECUTE ON FUNCTION "private"."fn_org_member_count"(UUID) FROM PUBLIC, "anon";
GRANT EXECUTE ON FUNCTION "private"."fn_org_member_count"(UUID) TO "authenticated";

-- One crew as I see it: details (org RLS decides if I can see it at all) + my place in it.
CREATE VIEW "public"."vw_org_card" WITH (security_invoker = TRUE) AS
SELECT
    "org"."org_id"
    , "org"."name"
    , "org"."slug"
    , "org"."org_type"
    , "org"."bio"
    , "org"."avatar_url"
    , "org"."home_area"
    , "org"."instagram"
    , "org"."join_policy"
    , "org"."is_listed"
    , "org"."roster_public"
    , "org"."parent_org_id"
    , "private"."fn_org_member_count"("org"."org_id") "member_count"
    , "private"."fn_org_role"("org"."org_id", "private"."fn_me"()) "my_role"            -- NULL unless active member
    , "private"."fn_member_status"("org"."org_id", "private"."fn_me"()) "my_status"     -- requested / invited / active / left …
    , "private"."fn_is_org_admin"("org"."org_id", "private"."fn_me"()) "i_am_admin"
    , "org"."created_at"
FROM "public"."org"
WHERE "org"."status" = 'active';

-- The roster, with handles. org_member RLS decides who's listed: members see active members,
-- admins also see requests and invites, outsiders only if the crew opened its roster.
CREATE VIEW "public"."vw_org_roster" WITH (security_invoker = TRUE) AS
SELECT
    "org_member"."org_id"
    , "org_member"."rider_id"
    , "rider"."handle"
    , "rider"."avatar_url"
    , "org_member"."role"
    , "org_member"."status"
    , "org_member"."title"
    , "org_member"."joined_at"
FROM
    "public"."org_member"
    INNER JOIN "public"."rider" ON "rider"."rider_id" = "org_member"."rider_id"
WHERE "org_member"."status" IN ('active', 'requested', 'invited');

GRANT SELECT ON
    "public"."vw_org_card"
    , "public"."vw_org_roster"
TO "authenticated";

-- Owner closes the crew. It disappears from search, pages and pickers; members, past events
-- and the audit trail stay in the database.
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
REVOKE EXECUTE ON FUNCTION "public"."fn_close_org"(UUID) FROM PUBLIC, "anon";
GRANT EXECUTE ON FUNCTION "public"."fn_close_org"(UUID) TO "authenticated";
