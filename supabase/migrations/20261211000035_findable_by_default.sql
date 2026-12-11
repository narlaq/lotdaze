-- =============================================================================
-- 035_findable_by_default.sql — make riders easy to find and friend.
--   * "Let riders find me in search" (rider_privacy.findable) is now ON by default for new riders.
--   * Riders who never touched the setting are switched on and get an alert saying so (with the way
--     back: Me → Privacy). Riders who turned it off themselves — the audit log shows the change — stay off.
--   * Search matches anywhere in a handle or display name (not only the start), still only findable,
--     active, unblocked riders, and still at least 2 characters. Exact @handle lookup is unchanged.
-- What search shows is unchanged: handle, display name, picture, and how you're connected. Home city,
-- garage and the rest stay behind the profile circle.
-- =============================================================================
SET search_path = public, private, extensions;

ALTER TABLE public.rider_privacy
    ALTER COLUMN findable SET DEFAULT TRUE;

-- Switch on everyone who never chose, and tell them (one statement: the update and the alerts land together).
WITH switched_on AS
(
    UPDATE public.rider_privacy
    SET findable = TRUE
    FROM public.rider
    WHERE
        rider.rider_id = rider_privacy.rider_id
        AND rider.status = 'active'
        AND NOT rider_privacy.findable
        AND NOT EXISTS
        (
            SELECT 1
            FROM public.audit_log
            WHERE
                audit_log.table_name = 'rider_privacy'
                AND audit_log.operation = 'UPDATE'
                AND audit_log.row_pk = rider_privacy.rider_id
                AND audit_log.old_row -> 'findable' IS DISTINCT FROM audit_log.new_row -> 'findable'
        )
    RETURNING rider_privacy.rider_id
)
INSERT INTO public.notification
(
    rider_id
    , kind
    , payload
)
SELECT
    switched_on.rider_id
    , 'privacy_update'
    , JSONB_BUILD_OBJECT('setting', 'findable', 'now', TRUE)
FROM switched_on;

-- A trigram index on display names, for "anywhere in the name" search (handles already have one, 001).
CREATE INDEX ix_rider_display_name_trgm ON public.rider USING GIN ((LOWER(COALESCE ( display_name, '' ))) gin_trgm_ops);

-- Search: findable riders whose handle or name contains what you typed; closest matches first.
CREATE OR REPLACE FUNCTION public.fn_search_riders
(
    p_query TEXT
    , p_limit INT DEFAULT 20
)
RETURNS TABLE
(
    rider_id UUID
    , handle TEXT
    , display_name TEXT
    , avatar_url TEXT
    , relation TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private, extensions
AS $$
    WITH query AS
    (
        SELECT
            LOWER(BTRIM(LTRIM(BTRIM(p_query), '@'))) AS typed
            -- _ and % are ordinary characters in a handle, not LIKE wildcards
            , REPLACE(REPLACE(REPLACE(LOWER(BTRIM(LTRIM(BTRIM(p_query), '@'))), '\', '\\'), '%', '\%'), '_', '\_') AS pattern
    )
    SELECT
        rider.rider_id
        , CAST ( rider.handle AS TEXT ) AS handle
        , rider.display_name
        , rider.avatar_url
        , fn_relation(fn_require_me(), rider.rider_id) AS relation
    FROM
        rider
        INNER JOIN rider_privacy ON rider_privacy.rider_id = rider.rider_id
        CROSS JOIN query
    WHERE
        LENGTH(query.typed) >= 2
        AND rider_privacy.findable
        AND rider.status = 'active'
        AND rider.rider_id <> fn_require_me()
        AND NOT fn_is_blocked(rider.rider_id, fn_require_me())
        AND
        (
            LOWER(CAST ( rider.handle AS TEXT )) LIKE '%' || query.pattern || '%'
            OR LOWER(COALESCE ( rider.display_name, '' )) LIKE '%' || query.pattern || '%'
            OR SIMILARITY(CAST ( rider.handle AS TEXT ), query.typed) > 0.3
            OR SIMILARITY(LOWER(COALESCE ( rider.display_name, '' )), query.typed) > 0.3
        )
    ORDER BY
        CASE
            WHEN LOWER(CAST ( rider.handle AS TEXT )) = query.typed THEN 0
            WHEN LOWER(CAST ( rider.handle AS TEXT )) LIKE query.pattern || '%' THEN 1
            WHEN LOWER(COALESCE ( rider.display_name, '' )) LIKE query.pattern || '%' THEN 2
            WHEN LOWER(CAST ( rider.handle AS TEXT )) LIKE '%' || query.pattern || '%' THEN 3
            WHEN LOWER(COALESCE ( rider.display_name, '' )) LIKE '%' || query.pattern || '%' THEN 4
            ELSE 5
        END
        , GREATEST(SIMILARITY(CAST ( rider.handle AS TEXT ), query.typed), SIMILARITY(LOWER(COALESCE ( rider.display_name, '' )), query.typed)) DESC
        , rider.handle
    LIMIT LEAST(GREATEST(p_limit, 1), 50);
$$;
