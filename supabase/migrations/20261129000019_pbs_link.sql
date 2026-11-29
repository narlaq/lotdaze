-- =============================================================================
-- 019_pbs_link.sql — linking a Proper BoltStack profile to a LotDaze account, from the app.
--
-- How PBS "accounts" work (008): a PBS *holder* is an accomplishment profile, not a login.
-- Your LotDaze account is the key that controls it (one holder per account, one account per holder).
-- Three ways to link — all existed in 008, this adds what the screens need to read:
--   1. Start my stack            fn_pbs_create_my_holder        (new holder, linked to me)
--   2. Claim a lot-day card      fn_pbs_claim_holder            (staff made it; code on the card)
--   3. Move from another account fn_pbs_request_migration       (old account confirms, or admin review)
-- Holders with no account at all are fine: they're created by staff at lot days and can be
-- looked up publicly by their code (fn_pbs_holder_stack, no login needed).
-- =============================================================================
SET search_path = public, private, extensions;

-- Everything the "Proper BoltStack" screen needs about me, in one call.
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

-- Rename my holder (shows on the public stack and verification). Recorded in the ledger.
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

-- The person who asked can call off their own pending move.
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

REVOKE EXECUTE ON FUNCTION
    "public"."fn_pbs_me"()
    , "public"."fn_pbs_rename_my_holder"(TEXT)
    , "public"."fn_pbs_cancel_migration"(UUID)
FROM PUBLIC, "anon";
GRANT EXECUTE ON FUNCTION
    "public"."fn_pbs_me"()
    , "public"."fn_pbs_rename_my_holder"(TEXT)
    , "public"."fn_pbs_cancel_migration"(UUID)
TO "authenticated";
