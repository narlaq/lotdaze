-- =============================================================================
-- 034_admin_panel.sql — the platform admin panel: act on reports in the app, look riders up, manage
-- platform staff, and a data editor for the lists and settings that used to need the SQL Editor.
--
-- Moderators (and app admins):
--   * fn_moderate(action, target kind, target id, reason, report?) — the actions behind a report:
--       warn            rider: an alert with the moderator's note
--       suspend         rider: locked out of everything (status 'suspended'); not staff, not yourself
--       unsuspend       rider
--       remove_message  message: gone for everyone
--       take_down_event event: canceled (guests get a note) and hidden for everyone (033's delete)
--       restore_event   event: visible again (stays canceled)
--       hide_crew       crew: hidden everywhere (status 'suspended')
--       restore_crew    crew
--     Every action needs a reason, is written to staff_action, and — given a report — closes it as
--     "actioned" with the action and reason as the resolution the reporter sees.
--   * fn_reports() also returns who's behind the reported thing (author) and where it stands now.
--   * fn_admin_rider_search / fn_admin_rider — find any rider by handle; their status, reports about
--     them and by them, staff roles, and what staff did about them.
--   * fn_staff_actions — the action log.
-- Suspended riders: fn_my_status tells the app why it can't load the profile (instead of "create one").
-- App admins:
--   * fn_platform_staff_list / fn_set_platform_role — moderators and app admins, by handle (you can't
--     remove your own app_admin role).
--   * Data editor (fn_admin_spec / _list / _record / _edit / _create / _delete), like Rec'd It's: a
--     server-owned spec names the editable things and their fields — kinds of event and their detail
--     fields, riding styles, app settings, and the wording on crews, events and riders. Tables and
--     columns come only from the spec, never from the client; every change is logged in staff_action
--     with before and after.
-- =============================================================================
SET search_path = public, private, extensions;

-- -----------------------------------------------------------------------------
-- The log: every staff action and data edit, with before / after.
-- -----------------------------------------------------------------------------
CREATE TABLE public.staff_action
(
    staff_action_id UUID PRIMARY KEY DEFAULT gen_random_uuid()
    , action TEXT NOT NULL CHECK (action IN ('warn', 'suspend', 'unsuspend', 'remove_message', 'take_down_event', 'restore_event'
        , 'hide_crew', 'restore_crew', 'grant_role', 'revoke_role', 'edit', 'create', 'delete'))
    , target_kind TEXT NOT NULL CHECK (LENGTH(target_kind) BETWEEN 1 AND 40)
    , target_id TEXT NOT NULL CHECK (LENGTH(target_id) BETWEEN 1 AND 200)
    , target_label TEXT CHECK (LENGTH(target_label) <= 200)
    , report_id UUID REFERENCES public.report (report_id) ON DELETE SET NULL
    , reason TEXT CHECK (LENGTH(reason) <= 1000)
    , before_row JSONB
    , after_row JSONB
    , acted_by UUID REFERENCES public.rider (rider_id) ON DELETE SET NULL
    , acted_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX ix_staff_action_target ON public.staff_action (target_kind, target_id, acted_at DESC);
CREATE INDEX ix_staff_action_when ON public.staff_action (acted_at DESC);
ALTER TABLE public.staff_action ENABLE ROW LEVEL SECURITY;      -- no policies: read through fn_staff_actions

-- -----------------------------------------------------------------------------
-- A suspended rider's app needs to know why it can't load their profile.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_my_status()
RETURNS TABLE
(
    status TEXT
    , reason TEXT
    , since TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        CAST ( rider.status AS TEXT ) AS status
        , CASE
            WHEN rider.status = 'suspended' THEN last_suspension.reason
          END AS reason
        , CASE
            WHEN rider.status = 'suspended' THEN last_suspension.acted_at
          END AS since
    FROM
        rider
        LEFT JOIN LATERAL
        (
            SELECT
                staff_action.reason
                , staff_action.acted_at
            FROM staff_action
            WHERE
                staff_action.target_kind = 'rider'
                AND staff_action.target_id = CAST ( rider.rider_id AS TEXT )
                AND staff_action.action = 'suspend'
            ORDER BY
                staff_action.acted_at DESC
            LIMIT 1
        ) last_suspension ON TRUE
    WHERE rider.auth_subject = auth.uid();
$$;

-- -----------------------------------------------------------------------------
-- Acting on a report (or on anything, with a reason).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_moderate
(
    p_action TEXT
    , p_target_kind TEXT
    , p_target_id UUID
    , p_reason TEXT
    , p_report UUID DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_me     UUID := fn_require_me();
    v_reason TEXT := NULLIF ( BTRIM(p_reason), '' );
    v_label  TEXT;
    v_before JSONB;
    v_after  JSONB;
    v_rider  rider;
    v_event  event;
    v_org    org;
    v_kinds  TEXT;
BEGIN
    IF NOT fn_is_staff(v_me, 'moderator') THEN
        RAISE EXCEPTION 'Moderators only' USING ERRCODE = '42501';
    END IF;
    IF v_reason IS NULL
        OR LENGTH(v_reason) < 3
    THEN
        RAISE EXCEPTION 'Say why — the log keeps it';
    END IF;
    v_kinds :=
        CASE p_action
            WHEN 'warn' THEN 'rider'
            WHEN 'suspend' THEN 'rider'
            WHEN 'unsuspend' THEN 'rider'
            WHEN 'remove_message' THEN 'message'
            WHEN 'take_down_event' THEN 'event'
            WHEN 'restore_event' THEN 'event'
            WHEN 'hide_crew' THEN 'org'
            WHEN 'restore_crew' THEN 'org'
        END;
    IF v_kinds IS NULL THEN
        RAISE EXCEPTION 'Unknown action %', p_action;
    END IF;
    IF v_kinds <> p_target_kind THEN
        RAISE EXCEPTION '% is for a %, not a %', p_action, v_kinds, p_target_kind;
    END IF;

    IF p_target_kind = 'rider' THEN
        SELECT *
        INTO v_rider
        FROM rider
        WHERE rider.rider_id = p_target_id;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Rider not found';
        END IF;
        v_label := '@' || CAST ( v_rider.handle AS TEXT );
        v_before := JSONB_BUILD_OBJECT('status', v_rider.status);
        IF p_action = 'suspend' THEN
            IF v_rider.rider_id = v_me THEN
                RAISE EXCEPTION 'You can''t suspend yourself';
            END IF;
            IF EXISTS
            (
                SELECT 1
                FROM platform_staff
                WHERE platform_staff.rider_id = v_rider.rider_id
            )
            THEN
                RAISE EXCEPTION 'Staff can''t be suspended — remove their staff role first';
            END IF;
            IF v_rider.status <> 'active' THEN
                RAISE EXCEPTION 'They''re already %', v_rider.status;
            END IF;
            UPDATE rider
            SET status = 'suspended'
            WHERE rider.rider_id = v_rider.rider_id;
        ELSIF p_action = 'unsuspend' THEN
            IF v_rider.status <> 'suspended' THEN
                RAISE EXCEPTION 'They aren''t suspended';
            END IF;
            UPDATE rider
            SET status = 'active'
            WHERE rider.rider_id = v_rider.rider_id;
        ELSE
            INSERT INTO notification
            (
                rider_id
                , kind
                , payload
            )
            VALUES
            (
                v_rider.rider_id
                , 'moderator_note'
                , JSONB_BUILD_OBJECT('note', v_reason)
            );
        END IF;
        SELECT JSONB_BUILD_OBJECT('status', rider.status)
        INTO v_after
        FROM rider
        WHERE rider.rider_id = v_rider.rider_id;

    ELSIF p_target_kind = 'message' THEN
        SELECT
            JSONB_BUILD_OBJECT('deleted_at', message.deleted_at)
            , 'Message from @' || COALESCE ( CAST ( sender.handle AS TEXT ), 'deleted' )
        INTO
            v_before
            , v_label
        FROM
            message
            LEFT JOIN rider sender ON sender.rider_id = message.sender_id
        WHERE message.message_id = p_target_id;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Message not found';
        END IF;
        UPDATE message
        SET deleted_at = COALESCE ( message.deleted_at, NOW() )
        WHERE message.message_id = p_target_id;
        v_after := JSONB_BUILD_OBJECT('deleted_at', NOW());

    ELSIF p_target_kind = 'event' THEN
        SELECT *
        INTO v_event
        FROM event
        WHERE event.event_id = p_target_id;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Event not found';
        END IF;
        v_label := v_event.title;
        v_before := JSONB_BUILD_OBJECT('status', v_event.status, 'deleted_at', v_event.deleted_at);
        IF p_action = 'take_down_event' THEN
            IF v_event.deleted_at IS NOT NULL THEN
                RAISE EXCEPTION 'It''s already down';
            END IF;
            IF v_event.status <> 'canceled' THEN
                UPDATE event
                SET status = 'canceled'
                WHERE event.event_id = p_target_id;
                INSERT INTO event_update
                (
                    event_id
                    , posted_by
                    , update_kind
                    , body
                )
                VALUES
                (
                    p_target_id
                    , v_me
                    , 'canceled'
                    , 'Canceled by LotDaze moderators.'
                );
            END IF;
            UPDATE event
            SET
                deleted_at = NOW()
                , deleted_by = v_me
                , delete_reason = v_reason
            WHERE event.event_id = p_target_id;
            UPDATE conversation
            SET
                locked_at = LEAST(COALESCE ( conversation.locked_at, NOW() ), NOW())
                , hidden_at = LEAST(COALESCE ( conversation.hidden_at, NOW() ), NOW())
            WHERE
                conversation.event_id = p_target_id
                AND conversation.purged_at IS NULL;
            DELETE FROM notification
            WHERE notification.payload ->> 'event_id' = CAST ( p_target_id AS TEXT );
        ELSE
            IF v_event.deleted_at IS NULL THEN
                RAISE EXCEPTION 'It isn''t taken down';
            END IF;
            UPDATE event
            SET
                deleted_at = NULL
                , deleted_by = NULL
                , delete_reason = NULL
            WHERE event.event_id = p_target_id;
        END IF;
        SELECT JSONB_BUILD_OBJECT('status', event.status, 'deleted_at', event.deleted_at)
        INTO v_after
        FROM event
        WHERE event.event_id = p_target_id;

    ELSE
        SELECT *
        INTO v_org
        FROM org
        WHERE org.org_id = p_target_id;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Crew not found';
        END IF;
        v_label := v_org.name;
        v_before := JSONB_BUILD_OBJECT('status', v_org.status);
        IF p_action = 'hide_crew' THEN
            IF v_org.status <> 'active' THEN
                RAISE EXCEPTION 'It''s already %', v_org.status;
            END IF;
            UPDATE org
            SET status = 'suspended'
            WHERE org.org_id = p_target_id;
        ELSE
            IF v_org.status <> 'suspended' THEN
                RAISE EXCEPTION 'It isn''t hidden';
            END IF;
            UPDATE org
            SET status = 'active'
            WHERE org.org_id = p_target_id;
        END IF;
        SELECT JSONB_BUILD_OBJECT('status', org.status)
        INTO v_after
        FROM org
        WHERE org.org_id = p_target_id;
    END IF;

    INSERT INTO staff_action
    (
        action
        , target_kind
        , target_id
        , target_label
        , report_id
        , reason
        , before_row
        , after_row
        , acted_by
    )
    VALUES
    (
        p_action
        , p_target_kind
        , CAST ( p_target_id AS TEXT )
        , LEFT(v_label, 200)
        , p_report
        , v_reason
        , v_before
        , v_after
        , v_me
    );

    -- Acting on a report closes it, with what was done as its resolution.
    IF p_report IS NOT NULL THEN
        UPDATE report
        SET
            status = 'actioned'
            , resolution = LEFT
              (
                  CASE p_action
                      WHEN 'warn' THEN 'Warned'
                      WHEN 'suspend' THEN 'Account suspended'
                      WHEN 'unsuspend' THEN 'Suspension lifted'
                      WHEN 'remove_message' THEN 'Message removed'
                      WHEN 'take_down_event' THEN 'Event taken down'
                      WHEN 'restore_event' THEN 'Event restored'
                      WHEN 'hide_crew' THEN 'Crew hidden'
                      WHEN 'restore_crew' THEN 'Crew restored'
                  END || ': ' || v_reason
                  , 2000
              )
            , reviewed_by = v_me
            , reviewed_at = NOW()
        WHERE
            report.report_id = p_report
            AND report.status = 'open';
    END IF;
END $$;

-- -----------------------------------------------------------------------------
-- Looking riders up.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_admin_rider_search
(
    p_search TEXT
)
RETURNS TABLE
(
    rider_id UUID
    , handle TEXT
    , display_name TEXT
    , status TEXT
    , created_at TIMESTAMPTZ
    , open_reports BIGINT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_q TEXT := LOWER(BTRIM(LTRIM(BTRIM(p_search), '@')));
BEGIN
    IF NOT fn_is_staff(fn_require_me(), 'moderator') THEN
        RAISE EXCEPTION 'Moderators only' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT
        rider.rider_id
        , CAST ( rider.handle AS TEXT ) AS handle
        , rider.display_name
        , CAST ( rider.status AS TEXT ) AS status
        , rider.created_at
        ,
        (
            SELECT COUNT(*)
            FROM report
            WHERE
                report.target_kind = 'rider'
                AND report.target_id = rider.rider_id
                AND report.status = 'open'
        ) AS open_reports
    FROM rider
    WHERE
        v_q = ''
        OR LOWER(CAST ( rider.handle AS TEXT )) LIKE '%' || v_q || '%'
        OR LOWER(COALESCE ( rider.display_name, '' )) LIKE '%' || v_q || '%'
    ORDER BY
        CASE
            WHEN LOWER(CAST ( rider.handle AS TEXT )) = v_q THEN 0
            WHEN rider.status = 'suspended' THEN 1
            ELSE 2
        END
        , rider.handle
    LIMIT 50;
END $$;

CREATE OR REPLACE FUNCTION public.fn_admin_rider
(
    p_rider UUID
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_out JSONB;
BEGIN
    IF NOT fn_is_staff(fn_require_me(), 'moderator') THEN
        RAISE EXCEPTION 'Moderators only' USING ERRCODE = '42501';
    END IF;
    SELECT JSONB_BUILD_OBJECT
    (
        'rider_id', rider.rider_id
        , 'handle', rider.handle
        , 'display_name', rider.display_name
        , 'status', rider.status
        , 'home_area', rider.home_area
        , 'created_at', rider.created_at
        , 'staff', COALESCE
          (
              (
                  SELECT JSONB_AGG(CAST ( platform_staff.role AS TEXT ))
                  FROM platform_staff
                  WHERE platform_staff.rider_id = rider.rider_id
              )
              , CAST ( '[]' AS JSONB )
          )
        , 'events_hosted'
        ,
        (
            SELECT COUNT(*)
            FROM event
            WHERE event.host_rider_id = rider.rider_id
        )
        , 'reports_filed'
        ,
        (
            SELECT COUNT(*)
            FROM report
            WHERE report.reporter_id = rider.rider_id
        )
        , 'reports_about'
        , COALESCE
          (
              (
                  SELECT JSONB_AGG
                  (
                      JSONB_BUILD_OBJECT
                      (
                          'report_id', about.report_id
                          , 'target_kind', about.target_kind
                          , 'reason', about.reason
                          , 'details', about.details
                          , 'status', about.status
                          , 'resolution', about.resolution
                          , 'created_at', about.created_at
                      )
                      ORDER BY about.created_at DESC
                  )
                  FROM
                  (
                      SELECT
                          report.report_id
                          , report.target_kind
                          , report.reason
                          , report.details
                          , report.status
                          , report.resolution
                          , report.created_at
                      FROM
                          report
                          LEFT JOIN message ON report.target_kind = 'message'
                              AND message.message_id = report.target_id
                          LEFT JOIN event ON report.target_kind = 'event'
                              AND event.event_id = report.target_id
                          LEFT JOIN org ON report.target_kind = 'org'
                              AND org.org_id = report.target_id
                      WHERE
                          (
                              report.target_kind = 'rider'
                              AND report.target_id = rider.rider_id
                          )
                          OR message.sender_id = rider.rider_id
                          OR event.host_rider_id = rider.rider_id
                          OR org.created_by = rider.rider_id
                      ORDER BY
                          report.created_at DESC
                      LIMIT 50
                  ) about
              )
              , CAST ( '[]' AS JSONB )
          )
        , 'actions'
        , COALESCE
          (
              (
                  SELECT JSONB_AGG
                  (
                      JSONB_BUILD_OBJECT
                      (
                          'action', staff_action.action
                          , 'reason', staff_action.reason
                          , 'by', acted_by.handle
                          , 'at', staff_action.acted_at
                      )
                      ORDER BY staff_action.acted_at DESC
                  )
                  FROM
                      staff_action
                      LEFT JOIN rider acted_by ON acted_by.rider_id = staff_action.acted_by
                  WHERE
                      staff_action.target_kind = 'rider'
                      AND staff_action.target_id IN
                      (
                          CAST ( rider.rider_id AS TEXT )
                          , CAST ( JSONB_BUILD_OBJECT('rider_id', rider.rider_id) AS TEXT )
                      )
              )
              , CAST ( '[]' AS JSONB )
          )
    )
    INTO v_out
    FROM rider
    WHERE rider.rider_id = p_rider;
    RETURN v_out;
END $$;

CREATE OR REPLACE FUNCTION public.fn_staff_actions
(
    p_target_kind TEXT DEFAULT NULL
    , p_target_id TEXT DEFAULT NULL
)
RETURNS TABLE
(
    staff_action_id UUID
    , action TEXT
    , target_kind TEXT
    , target_id TEXT
    , target_label TEXT
    , report_id UUID
    , reason TEXT
    , before_row JSONB
    , after_row JSONB
    , acted_by_handle TEXT
    , acted_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
BEGIN
    IF NOT fn_is_staff(fn_require_me(), 'moderator') THEN
        RAISE EXCEPTION 'Moderators only' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT
        staff_action.staff_action_id
        , staff_action.action
        , staff_action.target_kind
        , staff_action.target_id
        , staff_action.target_label
        , staff_action.report_id
        , staff_action.reason
        , staff_action.before_row
        , staff_action.after_row
        , CAST ( acted_by.handle AS TEXT ) AS acted_by_handle
        , staff_action.acted_at
    FROM
        staff_action
        LEFT JOIN rider acted_by ON acted_by.rider_id = staff_action.acted_by
    WHERE
        (
            p_target_kind IS NULL
            OR staff_action.target_kind = p_target_kind
        )
        AND
        (
            p_target_id IS NULL
            OR staff_action.target_id = p_target_id
        )
    ORDER BY
        staff_action.acted_at DESC
    LIMIT 300;
END $$;

-- -----------------------------------------------------------------------------
-- Platform staff, by handle (app admins).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_platform_staff_list()
RETURNS TABLE
(
    rider_id UUID
    , handle TEXT
    , role TEXT
    , granted_at TIMESTAMPTZ
    , granted_by_handle TEXT
    , is_me BOOLEAN
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_me UUID := fn_require_me();
BEGIN
    IF NOT fn_is_staff(v_me, 'app_admin') THEN
        RAISE EXCEPTION 'App admins only' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT
        platform_staff.rider_id
        , CAST ( staff_rider.handle AS TEXT ) AS handle
        , CAST ( platform_staff.role AS TEXT ) AS role
        , platform_staff.granted_at
        , CAST ( granted_by.handle AS TEXT ) AS granted_by_handle
        , platform_staff.rider_id = v_me AS is_me
    FROM
        platform_staff
        INNER JOIN rider staff_rider ON staff_rider.rider_id = platform_staff.rider_id
        LEFT JOIN rider granted_by ON granted_by.rider_id = platform_staff.granted_by
    ORDER BY
        platform_staff.role
        , staff_rider.handle;
END $$;

CREATE OR REPLACE FUNCTION public.fn_set_platform_role
(
    p_handle TEXT
    , p_role TEXT
    , p_grant BOOLEAN DEFAULT TRUE
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_me    UUID := fn_require_me();
    v_rider rider;
BEGIN
    IF NOT fn_is_staff(v_me, 'app_admin') THEN
        RAISE EXCEPTION 'App admins only' USING ERRCODE = '42501';
    END IF;
    IF p_role NOT IN ('moderator', 'app_admin') THEN
        RAISE EXCEPTION 'Role is moderator or app_admin';
    END IF;
    SELECT *
    INTO v_rider
    FROM rider
    WHERE
        LOWER(CAST ( rider.handle AS TEXT )) = LOWER(BTRIM(LTRIM(BTRIM(p_handle), '@')))
        AND rider.status = 'active';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No active rider with that handle';
    END IF;
    IF v_rider.rider_id = v_me
        AND p_role = 'app_admin'
        AND NOT p_grant
    THEN
        RAISE EXCEPTION 'You can''t remove your own app admin role; ask another app admin';
    END IF;
    IF p_grant THEN
        INSERT INTO platform_staff
        (
            rider_id
            , role
            , granted_by
        )
        VALUES
        (
            v_rider.rider_id
            , CAST ( p_role AS staff_role )
            , v_me
        )
        ON CONFLICT DO NOTHING;
    ELSE
        DELETE FROM platform_staff
        WHERE
            platform_staff.rider_id = v_rider.rider_id
            AND platform_staff.role = CAST ( p_role AS staff_role );
    END IF;
    INSERT INTO staff_action
    (
        action
        , target_kind
        , target_id
        , target_label
        , reason
        , acted_by
    )
    VALUES
    (
        CASE
            WHEN p_grant THEN 'grant_role'
            ELSE 'revoke_role'
        END
        , 'rider'
        , CAST ( v_rider.rider_id AS TEXT )
        , '@' || CAST ( v_rider.handle AS TEXT )
        , p_role
        , v_me
    );
END $$;

-- -----------------------------------------------------------------------------
-- The report queue, now with who's behind each reported thing and where it stands.
-- (New columns change the return type, so it's dropped and made again.)
-- -----------------------------------------------------------------------------
DROP FUNCTION public.fn_reports(BOOLEAN);
CREATE OR REPLACE FUNCTION public.fn_reports
(
    p_open_only BOOLEAN DEFAULT TRUE
)
RETURNS TABLE
(
    report_id UUID
    , target_kind TEXT
    , target_id UUID
    , target_label TEXT
    , target_path TEXT
    , conversation_id UUID
    , reports_on_target BIGINT
    , reason TEXT
    , details TEXT
    , status TEXT
    , resolution TEXT
    , reporter_handle TEXT
    , reviewed_by_handle TEXT
    , reviewed_at TIMESTAMPTZ
    , created_at TIMESTAMPTZ
    , author_id UUID
    , author_handle TEXT
    , author_status TEXT
    , target_state TEXT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
BEGIN
    IF NOT fn_is_staff(fn_require_me(), 'moderator') THEN
        RAISE EXCEPTION 'Moderators only' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT
        report.report_id
        , report.target_kind
        , report.target_id
        , CASE report.target_kind
            WHEN 'rider' THEN '@' || CAST ( target_rider.handle AS TEXT )
            WHEN 'event' THEN target_event.title
            WHEN 'org' THEN target_org.name
            WHEN 'message' THEN 'Message from @' || COALESCE ( CAST ( sender.handle AS TEXT ), 'deleted' )
                || ' in ' || CAST ( message_conversation.kind AS TEXT ) || ' chat'
            WHEN 'conversation' THEN INITCAP(CAST ( target_conversation.kind AS TEXT )) || ' chat'
          END AS target_label
        , CASE report.target_kind
            WHEN 'rider' THEN '/r/' || CAST ( target_rider.handle AS TEXT )
            WHEN 'event' THEN '/e/' || CAST ( target_event.event_id AS TEXT )
            WHEN 'org' THEN '/c/' || target_org.slug
          END AS target_path
        , COALESCE ( message.conversation_id, target_conversation.conversation_id ) AS conversation_id
        ,
        (
            SELECT COUNT(*)
            FROM report same_target
            WHERE
                same_target.target_kind = report.target_kind
                AND same_target.target_id = report.target_id
        ) AS reports_on_target
        , report.reason
        , report.details
        , report.status
        , report.resolution
        , CAST ( reporter.handle AS TEXT ) AS reporter_handle
        , CAST ( reviewer.handle AS TEXT ) AS reviewed_by_handle
        , report.reviewed_at
        , report.created_at
        -- Who's behind the reported thing (the rider to warn or suspend), and where the thing stands now.
        , author.rider_id AS author_id
        , CAST ( author.handle AS TEXT ) AS author_handle
        , CAST ( author.status AS TEXT ) AS author_status
        , CASE report.target_kind
            WHEN 'rider' THEN CAST ( target_rider.status AS TEXT )
            WHEN 'event' THEN
                CASE
                    WHEN target_event.deleted_at IS NOT NULL THEN 'taken down'
                    ELSE CAST ( target_event.status AS TEXT )
                END
            WHEN 'org' THEN CAST ( target_org.status AS TEXT )
            WHEN 'message' THEN
                CASE
                    WHEN message.deleted_at IS NOT NULL THEN 'removed'
                    ELSE 'visible'
                END
          END AS target_state
    FROM
        report
        INNER JOIN rider reporter ON reporter.rider_id = report.reporter_id
        LEFT JOIN rider reviewer ON reviewer.rider_id = report.reviewed_by
        LEFT JOIN rider target_rider ON report.target_kind = 'rider'
            AND target_rider.rider_id = report.target_id
        LEFT JOIN event target_event ON report.target_kind = 'event'
            AND target_event.event_id = report.target_id
        LEFT JOIN org target_org ON report.target_kind = 'org'
            AND target_org.org_id = report.target_id
        LEFT JOIN message ON report.target_kind = 'message'
            AND message.message_id = report.target_id
        LEFT JOIN rider sender ON sender.rider_id = message.sender_id
        LEFT JOIN conversation message_conversation ON message_conversation.conversation_id = message.conversation_id
        LEFT JOIN conversation target_conversation ON report.target_kind = 'conversation'
            AND target_conversation.conversation_id = report.target_id
        LEFT JOIN rider author ON author.rider_id =
            CASE report.target_kind
                WHEN 'rider' THEN target_rider.rider_id
                WHEN 'message' THEN message.sender_id
                WHEN 'event' THEN target_event.host_rider_id
                WHEN 'org' THEN target_org.created_by
            END
    WHERE
        NOT p_open_only
        OR report.status = 'open'
    ORDER BY
        CASE
            WHEN report.status = 'open' THEN 0
            ELSE 1
        END
        , report.created_at DESC
    LIMIT 200;
END $$;

-- -----------------------------------------------------------------------------
-- Data editor (app admins). The spec is the whitelist: only these tables and these columns can be
-- read or changed through it. Expressions use the alias entity_row. Field types:
--   text / textarea (max = length limit), number, boolean, json,
--   choice (options: [value, label] pairs), multi (several of options), ref (an id from another entity).
-- create_only fields are set when a row is made and can't change after (keys other things point at).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_admin_spec()
RETURNS JSONB
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT CAST ( $spec$
[
  {
    "entity": "event_type", "group": "Events", "singular": "Kind of event", "plural": "Kinds of event",
    "pk": ["event_type_id"],
    "label": "entity_row.name", "sub": "entity_row.blurb", "order": "entity_row.sort_order, entity_row.name",
    "search": ["name", "code", "blurb"],
    "can_create": false, "can_delete": false,
    "note": "What each kind of event asks for when someone hosts one. New kinds need an app change, so they're added in a migration.",
    "fields": [
      {"name": "name", "label": "Name", "type": "text", "max": 40},
      {"name": "blurb", "label": "One-line description", "type": "text", "max": 120},
      {"name": "start_label", "label": "Start time label", "type": "text", "max": 30, "hint": "e.g. Kickstands up"},
      {"name": "end_label", "label": "End time label", "type": "text", "max": 30},
      {"name": "place_label", "label": "Place label", "type": "text", "max": 30, "hint": "e.g. Meet-up spot"},
      {"name": "place_hint", "label": "Place hint", "type": "text", "max": 60},
      {"name": "spot_rules", "label": "Exact spot", "type": "choice",
       "options": [["hidden", "Hidden until the host reveals it"], ["open", "Shown to everyone"], ["none", "No exact spot"]]},
      {"name": "is_moving", "label": "Moves (a ride, not a meet)", "type": "boolean"},
      {"name": "uses_route", "label": "Has a route", "type": "boolean"},
      {"name": "uses_capacity", "label": "Can set a cap on riders", "type": "boolean"},
      {"name": "uses_lot_permission", "label": "Tracks lot permission", "type": "boolean"},
      {"name": "officials", "label": "Officials (police, parks) card", "type": "choice",
       "options": [["off", "Off"], ["optional", "Host can turn it on"], ["shown", "Always shown"]]},
      {"name": "jobs", "label": "Jobs riders can take", "type": "multi",
       "options": [["road_captain", "Road captain"], ["sweep", "Sweep"], ["corker", "Corker"], ["marshal", "Marshal"],
                   ["lot_lead", "Lot lead"], ["medic", "Medic"], ["photographer", "Photographer"]]},
      {"name": "default_house_rules", "label": "Default house rules", "type": "textarea", "max": 2000},
      {"name": "sort_order", "label": "Order in lists", "type": "number"}
    ]
  },
  {
    "entity": "event_type_detail", "group": "Events", "singular": "Extra event field", "plural": "Extra event fields",
    "pk": ["event_type_id", "key"],
    "label": "entity_row.label",
    "sub": "(SELECT event_type.name FROM public.event_type WHERE event_type.event_type_id = entity_row.event_type_id)",
    "order": "entity_row.event_type_id, entity_row.sort_order, entity_row.label",
    "search": ["label", "key", "hint"],
    "can_create": true, "can_delete": true,
    "note": "The extra boxes a host fills in for one kind of event (e.g. a charity ride's donation link). Deleting one hides what hosts already entered in it.",
    "fields": [
      {"name": "event_type_id", "label": "Kind of event", "type": "ref", "ref": "event_type", "create_only": true, "required": true},
      {"name": "key", "label": "Key (lowercase_with_underscores)", "type": "text", "max": 31, "create_only": true, "required": true},
      {"name": "label", "label": "Label", "type": "text", "max": 40, "required": true},
      {"name": "kind", "label": "Kind of answer", "type": "choice", "required": true,
       "options": [["text", "Text"], ["url", "Link"], ["money", "Money amount"]]},
      {"name": "hint", "label": "Hint", "type": "text", "max": 120},
      {"name": "is_required", "label": "Host must fill it in", "type": "boolean"},
      {"name": "follows_spot", "label": "Hidden until the spot is revealed", "type": "boolean"},
      {"name": "sort_order", "label": "Order on the form", "type": "number"}
    ]
  },
  {
    "entity": "riding_style", "group": "Riders", "singular": "Riding style", "plural": "Riding styles",
    "pk": ["riding_style_id"],
    "label": "entity_row.name", "sub": "entity_row.code", "order": "entity_row.name",
    "search": ["name", "code"],
    "can_create": true, "can_delete": true,
    "note": "The styles riders pick on their profile. A style riders have picked can't be deleted; rename it instead.",
    "fields": [
      {"name": "code", "label": "Code (lowercase_with_underscores)", "type": "text", "max": 40, "create_only": true, "required": true},
      {"name": "name", "label": "Name", "type": "text", "max": 40, "required": true}
    ]
  },
  {
    "entity": "rider", "group": "Riders", "singular": "Rider profile", "plural": "Rider profiles",
    "pk": ["rider_id"],
    "label": "'@' || CAST ( entity_row.handle AS TEXT )", "sub": "entity_row.display_name", "order": "entity_row.handle",
    "search": ["handle", "display_name"],
    "can_create": false, "can_delete": false,
    "note": "Fix the wording on a profile (an offensive bio, say). Suspending is on the Riders page.",
    "fields": [
      {"name": "display_name", "label": "Display name", "type": "text", "max": 60},
      {"name": "bio", "label": "Bio", "type": "textarea", "max": 500},
      {"name": "home_area", "label": "Home area", "type": "text", "max": 80}
    ]
  },
  {
    "entity": "org", "group": "Crews", "singular": "Crew", "plural": "Crews",
    "pk": ["org_id"],
    "label": "entity_row.name", "sub": "CAST ( entity_row.slug AS TEXT ) || ' · ' || CAST ( entity_row.status AS TEXT )",
    "order": "entity_row.name",
    "search": ["name", "slug"],
    "can_create": false, "can_delete": false,
    "note": "Fix a crew's wording or take it off the public list. Hiding a crew entirely is on the Reports page.",
    "fields": [
      {"name": "name", "label": "Name", "type": "text", "max": 80},
      {"name": "bio", "label": "Bio", "type": "textarea", "max": 1000},
      {"name": "home_area", "label": "Home area", "type": "text", "max": 80},
      {"name": "is_listed", "label": "Listed in crew search", "type": "boolean"}
    ]
  },
  {
    "entity": "event", "group": "Events", "singular": "Event", "plural": "Events",
    "pk": ["event_id"],
    "label": "entity_row.title",
    "sub": "TO_CHAR(entity_row.starts_at, 'YYYY-MM-DD') || ' · ' || CAST ( entity_row.status AS TEXT ) || CASE WHEN entity_row.deleted_at IS NOT NULL THEN ' · taken down' ELSE '' END",
    "order": "entity_row.starts_at DESC",
    "search": ["title", "general_area"],
    "can_create": false, "can_delete": false,
    "note": "Fix an event's wording. Taking an event down is on the Reports page.",
    "fields": [
      {"name": "title", "label": "Title", "type": "text", "max": 120},
      {"name": "description", "label": "Description", "type": "textarea", "max": 4000},
      {"name": "house_rules", "label": "House rules", "type": "textarea", "max": 2000},
      {"name": "general_area", "label": "General area", "type": "text", "max": 120}
    ]
  },
  {
    "entity": "app_setting", "group": "Settings", "singular": "App setting", "plural": "App settings",
    "pk": ["key"],
    "label": "entity_row.key", "sub": "entity_row.description", "order": "entity_row.key",
    "search": ["key", "description"],
    "can_create": false, "can_delete": false,
    "note": "Numbers and switches the app reads. Values are JSON: a number is 3, a list is [14, 3], text is \"in quotes\".",
    "fields": [
      {"name": "value", "label": "Value (JSON)", "type": "json", "required": true},
      {"name": "description", "label": "What it does", "type": "textarea", "max": 500}
    ]
  }
]
$spec$ AS JSONB );
$$;

-- One entity's spec; app admins only.
CREATE OR REPLACE FUNCTION private.fn_admin_entity
(
    p_entity TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_entity JSONB;
BEGIN
    IF NOT fn_is_staff(fn_require_me(), 'app_admin') THEN
        RAISE EXCEPTION 'App admins only' USING ERRCODE = '42501';
    END IF;
    SELECT spec_entity.value
    INTO v_entity
    FROM JSONB_ARRAY_ELEMENTS(public.fn_admin_spec()) spec_entity
    WHERE spec_entity.value ->> 'entity' = p_entity;
    IF v_entity IS NULL THEN
        RAISE EXCEPTION 'Unknown entity %', p_entity;
    END IF;
    RETURN v_entity;
END $$;

-- "entity_row.a = (JSONB_POPULATE_RECORD(NULL::public.t, $1)).a AND …" for the entity's key columns.
CREATE OR REPLACE FUNCTION private.fn_admin_key_match
(
    p_entity JSONB
    , p_param TEXT
)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT STRING_AGG
    (
        FORMAT
        (
            'entity_row.%I = (JSONB_POPULATE_RECORD(NULL::public.%I, %s)).%I'
            , key_column.value
            , p_entity ->> 'entity'
            , p_param
            , key_column.value
        )
        , ' AND '
    )
    FROM JSONB_ARRAY_ELEMENTS_TEXT(p_entity -> 'pk') key_column;
$$;

-- A row cut down to its key columns and spec fields (what the editor shows and the log keeps).
CREATE OR REPLACE FUNCTION private.fn_admin_pick
(
    p_entity JSONB
    , p_row JSONB
    , p_key_only BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT JSONB_OBJECT_AGG(row_column.key, row_column.value)
    FROM JSONB_EACH(p_row) row_column
    WHERE
        p_entity -> 'pk' ? row_column.key
        OR
        (
            NOT p_key_only
            AND EXISTS
            (
                SELECT 1
                FROM JSONB_ARRAY_ELEMENTS(p_entity -> 'fields') spec_field
                WHERE spec_field.value ->> 'name' = row_column.key
            )
        );
$$;

CREATE OR REPLACE FUNCTION public.fn_admin_list
(
    p_entity TEXT
    , p_search TEXT DEFAULT ''
)
RETURNS TABLE
(
    id JSONB
    , label TEXT
    , sub TEXT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_entity JSONB := private.fn_admin_entity(p_entity);
    v_key    TEXT;
    v_where  TEXT := '';
BEGIN
    SELECT STRING_AGG(FORMAT('%L, entity_row.%I', key_column.value, key_column.value), ', ')
    INTO v_key
    FROM JSONB_ARRAY_ELEMENTS_TEXT(v_entity -> 'pk') key_column;
    IF COALESCE ( BTRIM(p_search), '' ) <> '' THEN
        SELECT 'WHERE ' || STRING_AGG
        (
            FORMAT('CAST ( entity_row.%I AS TEXT ) ILIKE ''%%'' || $1 || ''%%''', search_column.value)
            , ' OR '
        )
        INTO v_where
        FROM JSONB_ARRAY_ELEMENTS_TEXT(v_entity -> 'search') search_column;
    END IF;
    RETURN QUERY EXECUTE FORMAT
    (
        'SELECT JSONB_BUILD_OBJECT(%s), CAST ( (%s) AS TEXT ), CAST ( (%s) AS TEXT ) FROM public.%I entity_row %s ORDER BY %s LIMIT 200'
        , v_key
        , v_entity ->> 'label'
        , v_entity ->> 'sub'
        , p_entity
        , v_where
        , v_entity ->> 'order'
    )
    USING BTRIM(COALESCE ( p_search, '' ));
END $$;

CREATE OR REPLACE FUNCTION public.fn_admin_record
(
    p_entity TEXT
    , p_id JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_entity JSONB := private.fn_admin_entity(p_entity);
    v_row    JSONB;
    v_label  TEXT;
    v_key    JSONB;
BEGIN
    EXECUTE FORMAT
    (
        'SELECT TO_JSONB(entity_row), CAST ( (%s) AS TEXT ) FROM public.%I entity_row WHERE %s'
        , v_entity ->> 'label'
        , p_entity
        , private.fn_admin_key_match(v_entity, '$1')
    )
    INTO
        v_row
        , v_label
    USING p_id;
    IF v_row IS NULL THEN
        RAISE EXCEPTION 'Not found';
    END IF;
    v_key := private.fn_admin_pick(v_entity, v_row, TRUE);
    RETURN JSONB_BUILD_OBJECT
    (
        'id', v_key
        , 'label', v_label
        , 'values', private.fn_admin_pick(v_entity, v_row)
        , 'history', COALESCE
          (
              (
                  SELECT JSONB_AGG
                  (
                      JSONB_BUILD_OBJECT
                      (
                          'action', staff_action.action
                          , 'by', acted_by.handle
                          , 'at', staff_action.acted_at
                          , 'reason', staff_action.reason
                          , 'before', staff_action.before_row
                          , 'after', staff_action.after_row
                      )
                      ORDER BY staff_action.acted_at DESC
                  )
                  FROM
                      staff_action
                      LEFT JOIN rider acted_by ON acted_by.rider_id = staff_action.acted_by
                  WHERE
                      staff_action.target_kind = p_entity
                      AND staff_action.target_id = CAST ( v_key AS TEXT )
              )
              , CAST ( '[]' AS JSONB )
          )
    );
END $$;

CREATE OR REPLACE FUNCTION public.fn_admin_edit
(
    p_entity TEXT
    , p_id JSONB
    , p_patch JSONB
    , p_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_entity JSONB := private.fn_admin_entity(p_entity);
    v_patch  JSONB;
    v_set    TEXT;
    v_before JSONB;
    v_after  JSONB;
    v_label  TEXT;
BEGIN
    -- Only spec fields that may change after creation.
    SELECT JSONB_OBJECT_AGG(patch_field.key, patch_field.value)
    INTO v_patch
    FROM JSONB_EACH(COALESCE ( p_patch, CAST ( '{}' AS JSONB ) )) patch_field
    WHERE EXISTS
    (
        SELECT 1
        FROM JSONB_ARRAY_ELEMENTS(v_entity -> 'fields') spec_field
        WHERE
            spec_field.value ->> 'name' = patch_field.key
            AND COALESCE ( CAST ( spec_field.value ->> 'create_only' AS BOOLEAN ), FALSE ) = FALSE
    );
    IF v_patch IS NULL THEN
        RAISE EXCEPTION 'Nothing that can be changed here';
    END IF;

    EXECUTE FORMAT
    (
        'SELECT TO_JSONB(entity_row) FROM public.%I entity_row WHERE %s FOR UPDATE'
        , p_entity
        , private.fn_admin_key_match(v_entity, '$1')
    )
    INTO v_before
    USING p_id;
    IF v_before IS NULL THEN
        RAISE EXCEPTION 'Not found';
    END IF;

    SELECT STRING_AGG
    (
        FORMAT('%I = (JSONB_POPULATE_RECORD(NULL::public.%I, $1)).%I', patch_column, p_entity, patch_column)
        , ', '
    )
    INTO v_set
    FROM JSONB_OBJECT_KEYS(v_patch) patch_column;

    EXECUTE FORMAT
    (
        'UPDATE public.%I entity_row SET %s WHERE %s RETURNING TO_JSONB(entity_row), CAST ( (%s) AS TEXT )'
        , p_entity
        , v_set
        , private.fn_admin_key_match(v_entity, '$2')
        , v_entity ->> 'label'
    )
    INTO
        v_after
        , v_label
    USING
        v_patch
        , p_id;

    INSERT INTO staff_action
    (
        action
        , target_kind
        , target_id
        , target_label
        , reason
        , before_row
        , after_row
        , acted_by
    )
    VALUES
    (
        'edit'
        , p_entity
        , CAST ( private.fn_admin_pick(v_entity, v_after, TRUE) AS TEXT )
        , LEFT(v_label, 200)
        , NULLIF ( BTRIM(p_reason), '' )
        , private.fn_admin_pick(v_entity, v_before)
        , private.fn_admin_pick(v_entity, v_after)
        , fn_require_me()
    );
    RETURN private.fn_admin_pick(v_entity, v_after);
END $$;

CREATE OR REPLACE FUNCTION public.fn_admin_create
(
    p_entity TEXT
    , p_values JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_entity  JSONB := private.fn_admin_entity(p_entity);
    v_values  JSONB;
    v_columns TEXT;
    v_select  TEXT;
    v_missing TEXT;
    v_after   JSONB;
    v_label   TEXT;
BEGIN
    IF NOT COALESCE ( CAST ( v_entity ->> 'can_create' AS BOOLEAN ), FALSE ) THEN
        RAISE EXCEPTION 'New % rows aren''t made here', v_entity ->> 'singular';
    END IF;
    SELECT JSONB_OBJECT_AGG(value_field.key, value_field.value)
    INTO v_values
    FROM JSONB_EACH(COALESCE ( p_values, CAST ( '{}' AS JSONB ) )) value_field
    WHERE
        value_field.value <> CAST ( 'null' AS JSONB )
        AND EXISTS
        (
            SELECT 1
            FROM JSONB_ARRAY_ELEMENTS(v_entity -> 'fields') spec_field
            WHERE spec_field.value ->> 'name' = value_field.key
        );
    SELECT STRING_AGG(spec_field.value ->> 'label', ', ')
    INTO v_missing
    FROM JSONB_ARRAY_ELEMENTS(v_entity -> 'fields') spec_field
    WHERE
        COALESCE ( CAST ( spec_field.value ->> 'required' AS BOOLEAN ), FALSE )
        AND
        (
            v_values IS NULL
            OR NOT v_values ? (spec_field.value ->> 'name')
            OR BTRIM(v_values ->> (spec_field.value ->> 'name')) = ''
        );
    IF v_missing IS NOT NULL THEN
        RAISE EXCEPTION 'Fill in: %', v_missing;
    END IF;

    SELECT
        STRING_AGG(FORMAT('%I', value_column), ', ')
        , STRING_AGG(FORMAT('new_row.%I', value_column), ', ')
    INTO
        v_columns
        , v_select
    FROM JSONB_OBJECT_KEYS(v_values) value_column;

    EXECUTE FORMAT
    (
        'INSERT INTO public.%I AS entity_row (%s) SELECT %s FROM JSONB_POPULATE_RECORD(NULL::public.%I, $1) new_row RETURNING TO_JSONB(entity_row), CAST ( (%s) AS TEXT )'
        , p_entity
        , v_columns
        , v_select
        , p_entity
        , v_entity ->> 'label'
    )
    INTO
        v_after
        , v_label
    USING v_values;

    INSERT INTO staff_action
    (
        action
        , target_kind
        , target_id
        , target_label
        , after_row
        , acted_by
    )
    VALUES
    (
        'create'
        , p_entity
        , CAST ( private.fn_admin_pick(v_entity, v_after, TRUE) AS TEXT )
        , LEFT(v_label, 200)
        , private.fn_admin_pick(v_entity, v_after)
        , fn_require_me()
    );
    RETURN JSONB_BUILD_OBJECT
    (
        'id', private.fn_admin_pick(v_entity, v_after, TRUE)
        , 'values', private.fn_admin_pick(v_entity, v_after)
    );
EXCEPTION
    WHEN unique_violation THEN
        RAISE EXCEPTION 'There''s already one with that key or code';
END $$;

CREATE OR REPLACE FUNCTION public.fn_admin_delete
(
    p_entity TEXT
    , p_id JSONB
    , p_reason TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_entity JSONB := private.fn_admin_entity(p_entity);
    v_before JSONB;
    v_label  TEXT;
BEGIN
    IF NOT COALESCE ( CAST ( v_entity ->> 'can_delete' AS BOOLEAN ), FALSE ) THEN
        RAISE EXCEPTION '% rows aren''t deleted here', v_entity ->> 'singular';
    END IF;
    IF LENGTH(COALESCE ( BTRIM(p_reason), '' )) < 3 THEN
        RAISE EXCEPTION 'Say why';
    END IF;
    EXECUTE FORMAT
    (
        'DELETE FROM public.%I entity_row WHERE %s RETURNING TO_JSONB(entity_row), CAST ( (%s) AS TEXT )'
        , p_entity
        , private.fn_admin_key_match(v_entity, '$1')
        , v_entity ->> 'label'
    )
    INTO
        v_before
        , v_label
    USING p_id;
    IF v_before IS NULL THEN
        RAISE EXCEPTION 'Not found';
    END IF;
    INSERT INTO staff_action
    (
        action
        , target_kind
        , target_id
        , target_label
        , reason
        , before_row
        , acted_by
    )
    VALUES
    (
        'delete'
        , p_entity
        , CAST ( private.fn_admin_pick(v_entity, v_before, TRUE) AS TEXT )
        , LEFT(v_label, 200)
        , BTRIM(p_reason)
        , private.fn_admin_pick(v_entity, v_before)
        , fn_require_me()
    );
EXCEPTION
    WHEN foreign_key_violation THEN
        RAISE EXCEPTION 'Still in use, so it can''t be deleted. Rename it instead.';
END $$;

-- -----------------------------------------------------------------------------
-- Grants.
-- -----------------------------------------------------------------------------
REVOKE EXECUTE ON FUNCTION public.fn_my_status() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_moderate(TEXT, TEXT, UUID, TEXT, UUID) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_reports(BOOLEAN) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_admin_rider_search(TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_admin_rider(UUID) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_staff_actions(TEXT, TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_platform_staff_list() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_set_platform_role(TEXT, TEXT, BOOLEAN) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_admin_spec() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_admin_list(TEXT, TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_admin_record(TEXT, JSONB) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_admin_edit(TEXT, JSONB, JSONB, TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_admin_create(TEXT, JSONB) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_admin_delete(TEXT, JSONB, TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION private.fn_admin_entity(TEXT) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION private.fn_admin_key_match(JSONB, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION private.fn_admin_pick(JSONB, JSONB, BOOLEAN) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_my_status() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_moderate(TEXT, TEXT, UUID, TEXT, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_reports(BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_admin_rider_search(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_admin_rider(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_staff_actions(TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_staff_list() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_set_platform_role(TEXT, TEXT, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_admin_spec() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_admin_list(TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_admin_record(TEXT, JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_admin_edit(TEXT, JSONB, JSONB, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_admin_create(TEXT, JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_admin_delete(TEXT, JSONB, TEXT) TO authenticated;
