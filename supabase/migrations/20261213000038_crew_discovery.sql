-- =============================================================================
-- 038_crew_discovery.sql — find crews, clubs, shops, orgs and promoters, and ask to join.
--
-- fn_search_orgs(query, type): listed, active crews (plus any you're already part of) whose name, @slug,
--   home area or bio match — or, with no query, the ones around your home area first, then the biggest.
--   Each comes with how you stand with it (member / requested / invited), its join rule, its size, and how
--   many of your friends ride with it. That count only includes friends who chose to show the crew on their
--   profile (org_member.show_on_profile), so it never reveals a membership someone kept to themselves.
--   Crews that banned you don't show up.
-- Alerts (Me page), by a trigger on org_member so every way in is covered:
--   org_join_request   to the crew's owners and admins when someone asks to join (cleared once it's handled)
--   org_join_approved  to the rider when their request is approved
--   org_invite         to the rider when a crew invites them (cleared when they join or decline)
-- =============================================================================
SET search_path = public, private, extensions;

CREATE OR REPLACE FUNCTION public.fn_search_orgs
(
    p_query TEXT DEFAULT ''
    , p_type TEXT DEFAULT NULL
    , p_limit INT DEFAULT 30
)
RETURNS TABLE
(
    org_id UUID
    , name TEXT
    , slug TEXT
    , org_type TEXT
    , bio TEXT
    , home_area TEXT
    , avatar_url TEXT
    , join_policy TEXT
    , member_count INT
    , friends_in INT
    , my_status TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private, extensions
AS $$
    WITH me AS
    (
        SELECT
            fn_require_me() AS rider_id
            , LOWER(COALESCE ( (SELECT rider.home_area FROM rider WHERE rider.rider_id = fn_require_me()), '' )) AS home
    )
    , query AS
    (
        SELECT
            LOWER(BTRIM(LTRIM(BTRIM(COALESCE ( p_query, '' )), '@'))) AS typed
            , REPLACE(REPLACE(REPLACE(LOWER(BTRIM(LTRIM(BTRIM(COALESCE ( p_query, '' )), '@'))), '\', '\\'), '%', '\%'), '_', '\_') AS pattern
    )
    , found AS
    (
        SELECT
            org.org_id
            , org.name
            , CAST ( org.slug AS TEXT ) AS slug
            , org.org_type
            , org.bio
            , org.home_area
            , org.avatar_url
            , CAST ( org.join_policy AS TEXT ) AS join_policy
            , CAST ( my_membership.status AS TEXT ) AS my_status
            , CASE
                WHEN query.typed = '' THEN 0
                WHEN LOWER(org.name) = query.typed OR LOWER(CAST ( org.slug AS TEXT )) = query.typed THEN 0
                WHEN LOWER(org.name) LIKE query.pattern || '%' THEN 1
                WHEN LOWER(org.name) LIKE '%' || query.pattern || '%' OR LOWER(CAST ( org.slug AS TEXT )) LIKE '%' || query.pattern || '%' THEN 2
                WHEN LOWER(COALESCE ( org.home_area, '' )) LIKE '%' || query.pattern || '%' THEN 3
                ELSE 4
              END AS match_rank
            , me.home <> ''
                AND LOWER(COALESCE ( org.home_area, '' )) = me.home AS near_me
        FROM
            org
            CROSS JOIN me
            CROSS JOIN query
            LEFT JOIN org_member my_membership ON my_membership.org_id = org.org_id
                AND my_membership.rider_id = me.rider_id
        WHERE
            org.status = 'active'
            AND
            (
                org.is_listed
                OR my_membership.status IN ('active', 'invited', 'requested')
            )
            AND my_membership.status IS DISTINCT FROM 'banned'
            AND
            (
                p_type IS NULL
                OR org.org_type = p_type
            )
            AND
            (
                query.typed = ''
                OR
                (
                    LENGTH(query.typed) >= 2
                    AND
                    (
                        org.name ILIKE '%' || query.pattern || '%'
                        OR LOWER(CAST ( org.slug AS TEXT )) LIKE '%' || query.pattern || '%'
                        OR LOWER(COALESCE ( org.home_area, '' )) LIKE '%' || query.pattern || '%'
                        OR LOWER(COALESCE ( org.bio, '' )) LIKE '%' || query.pattern || '%'
                        OR SIMILARITY(LOWER(org.name), query.typed) > 0.3
                    )
                )
            )
    )
    SELECT
        found.org_id
        , found.name
        , found.slug
        , found.org_type
        , found.bio
        , found.home_area
        , found.avatar_url
        , found.join_policy
        , CAST ( fn_org_member_count(found.org_id) AS INT ) AS member_count
        ,
        (
            SELECT CAST ( COUNT(*) AS INT )
            FROM org_member friend_membership
            WHERE
                friend_membership.org_id = found.org_id
                AND friend_membership.status = 'active'
                AND friend_membership.show_on_profile
                AND fn_are_friends((SELECT me.rider_id FROM me), friend_membership.rider_id)
        ) AS friends_in
        , found.my_status
    FROM found
    ORDER BY
        found.match_rank
        , found.near_me DESC
        , fn_org_member_count(found.org_id) DESC
        , found.name
    LIMIT LEAST(GREATEST(COALESCE ( p_limit, 30 ), 1), 50);
$$;

REVOKE EXECUTE ON FUNCTION public.fn_search_orgs(TEXT, TEXT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_search_orgs(TEXT, TEXT, INT) TO authenticated;

-- -----------------------------------------------------------------------------
-- Alerts for joining
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.fn_tr_org_member_alerts()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_org      org;
    v_handle   TEXT;
    v_old      member_status := CASE WHEN TG_OP = 'UPDATE' THEN OLD.status END;
BEGIN
    IF v_old IS NOT DISTINCT FROM NEW.status THEN
        RETURN NULL;
    END IF;
    SELECT *
    INTO v_org
    FROM org
    WHERE org.org_id = NEW.org_id;
    SELECT CAST ( rider.handle AS TEXT )
    INTO v_handle
    FROM rider
    WHERE rider.rider_id = NEW.rider_id;

    -- A request or an invite that's been dealt with (any way) clears its alert.
    IF v_old = 'requested' THEN
        DELETE FROM notification
        WHERE
            notification.kind = 'org_join_request'
            AND notification.payload ->> 'org_id' = CAST ( NEW.org_id AS TEXT )
            AND notification.payload ->> 'rider_id' = CAST ( NEW.rider_id AS TEXT );
    END IF;
    IF v_old = 'invited' THEN
        DELETE FROM notification
        WHERE
            notification.kind = 'org_invite'
            AND notification.rider_id = NEW.rider_id
            AND notification.payload ->> 'org_id' = CAST ( NEW.org_id AS TEXT );
    END IF;

    IF NEW.status = 'requested' THEN
        INSERT INTO notification
        (
            rider_id
            , kind
            , payload
        )
        SELECT
            admin_membership.rider_id
            , 'org_join_request'
            , JSONB_BUILD_OBJECT('org_id', v_org.org_id, 'slug', v_org.slug, 'name', v_org.name, 'rider_id', NEW.rider_id, 'handle', v_handle)
        FROM org_member admin_membership
        WHERE
            admin_membership.org_id = NEW.org_id
            AND admin_membership.status = 'active'
            AND admin_membership.role IN ('owner', 'admin');
    ELSIF NEW.status = 'active'
        AND v_old = 'requested'
    THEN
        INSERT INTO notification
        (
            rider_id
            , kind
            , payload
        )
        VALUES
        (
            NEW.rider_id
            , 'org_join_approved'
            , JSONB_BUILD_OBJECT('org_id', v_org.org_id, 'slug', v_org.slug, 'name', v_org.name)
        );
    ELSIF NEW.status = 'invited' THEN
        INSERT INTO notification
        (
            rider_id
            , kind
            , payload
        )
        VALUES
        (
            NEW.rider_id
            , 'org_invite'
            , JSONB_BUILD_OBJECT('org_id', v_org.org_id, 'slug', v_org.slug, 'name', v_org.name)
        );
    END IF;
    RETURN NULL;
END $$;

CREATE TRIGGER tr_org_member_alerts
AFTER INSERT OR UPDATE OF status ON public.org_member
FOR EACH ROW
EXECUTE FUNCTION private.fn_tr_org_member_alerts();

REVOKE EXECUTE ON FUNCTION private.fn_tr_org_member_alerts() FROM PUBLIC, anon, authenticated;
