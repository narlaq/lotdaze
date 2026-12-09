-- =============================================================================
-- 029_reports_feedback.sql — reporting from the app, the moderators' queue, and tester feedback.
--
--   * fn_my_staff()          — which staff roles I hold (platform: app_admin / moderator; PBS:
--                              pbs_admin / stamper), so the app knows which staff screens to show.
--                              Only ever about the caller.
--   * fn_report(...)         — now checks the target exists, trims the details, and returns my open
--                              report instead of filing a duplicate for the same target.
--   * fn_reports(open_only)  — moderators: the queue, with who reported, what the target is (a handle,
--                              event title, crew name or chat) and how many reports that target has.
--                              Message text is NOT in the list: reading a chat goes through
--                              fn_admin_review_conversation (007), which logs every read with a reason.
--   * fn_moderator_read_chat — that same audited read, with each sender's handle (for the app).
--   * feedback               — testers send bugs, ideas and "this felt off" from Me. Each rider reads
--                              their own; app admins read all and set a status and a reply, which the
--                              rider sees (and gets an alert for). Up to 20 a day per rider.
-- =============================================================================
SET search_path = public, private, extensions;

-- -----------------------------------------------------------------------------
-- Which staff roles I hold.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_my_staff()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    WITH me AS
    (
        SELECT fn_require_me() AS rider_id
    )
    SELECT JSONB_BUILD_OBJECT
    (
        'platform'
        , COALESCE
          (
              (
                  SELECT JSONB_AGG(CAST ( platform_staff.role AS TEXT ) ORDER BY platform_staff.role)
                  FROM platform_staff
                  WHERE platform_staff.rider_id = me.rider_id
              )
              , CAST ( '[]' AS JSONB )
          )
        , 'pbs'
        , COALESCE
          (
              (
                  SELECT JSONB_AGG(CAST ( staff.role AS TEXT ) ORDER BY staff.role)
                  FROM pbs.staff
                  WHERE
                      staff.rider_id = me.rider_id
                      AND staff.revoked_at IS NULL
              )
              , CAST ( '[]' AS JSONB )
          )
    )
    FROM me;
$$;

-- -----------------------------------------------------------------------------
-- Filing a report.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_report
(
    p_target_kind TEXT
    , p_target_id UUID
    , p_reason TEXT
    , p_details TEXT DEFAULT NULL
)
RETURNS report
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_me     UUID := fn_require_me();
    v_report report;
    v_exists BOOLEAN;
BEGIN
    v_exists :=
        CASE p_target_kind
            WHEN 'rider' THEN EXISTS (SELECT 1 FROM rider WHERE rider.rider_id = p_target_id)
            WHEN 'event' THEN EXISTS (SELECT 1 FROM event WHERE event.event_id = p_target_id)
            WHEN 'org' THEN EXISTS (SELECT 1 FROM org WHERE org.org_id = p_target_id)
            WHEN 'message' THEN EXISTS (SELECT 1 FROM message WHERE message.message_id = p_target_id)
            WHEN 'conversation' THEN EXISTS (SELECT 1 FROM conversation WHERE conversation.conversation_id = p_target_id)
            ELSE FALSE
        END;
    IF NOT v_exists THEN
        RAISE EXCEPTION 'Nothing to report there';
    END IF;
    IF p_target_kind = 'rider'
        AND p_target_id = v_me
    THEN
        RAISE EXCEPTION 'You can''t report yourself';
    END IF;
    -- Already reported it and nobody has looked yet: hand back that report.
    SELECT *
    INTO v_report
    FROM report
    WHERE
        report.reporter_id = v_me
        AND report.target_kind = p_target_kind
        AND report.target_id = p_target_id
        AND report.status = 'open';
    IF FOUND THEN
        RETURN v_report;
    END IF;
    INSERT INTO report
    (
        reporter_id
        , target_kind
        , target_id
        , reason
        , details
    )
    VALUES
    (
        v_me
        , p_target_kind
        , p_target_id
        , p_reason
        , NULLIF ( BTRIM(p_details), '' )
    )
    RETURNING *
    INTO v_report;
    RETURN v_report;
END $$;

-- -----------------------------------------------------------------------------
-- The moderators' queue.
-- -----------------------------------------------------------------------------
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

-- The audited chat read (007) with handles, for the moderators' screen. Every call is logged.
CREATE OR REPLACE FUNCTION public.fn_moderator_read_chat
(
    p_conv UUID
    , p_reason TEXT
)
RETURNS TABLE
(
    message_id UUID
    , sender_handle TEXT
    , kind TEXT
    , body TEXT
    , created_at TIMESTAMPTZ
    , edited_at TIMESTAMPTZ
    , deleted_at TIMESTAMPTZ
)
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        chat.message_id
        , CAST ( sender.handle AS TEXT ) AS sender_handle
        , chat.kind
        , chat.body
        , chat.created_at
        , chat.edited_at
        , chat.deleted_at
    FROM
        fn_admin_review_conversation(p_conv, p_reason) chat
        LEFT JOIN rider sender ON sender.rider_id = chat.sender_id
    ORDER BY
        chat.created_at;
$$;

-- Closing a report needs a note saying what was done.
CREATE OR REPLACE FUNCTION public.fn_review_report
(
    p_report UUID
    , p_status TEXT
    , p_resolution TEXT
)
RETURNS report
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_me     UUID := fn_require_me();
    v_report report;
BEGIN
    IF NOT fn_is_staff(v_me, 'moderator') THEN
        RAISE EXCEPTION 'Moderators only' USING ERRCODE = '42501';
    END IF;
    IF p_status <> 'open'
        AND NULLIF ( BTRIM(p_resolution), '' ) IS NULL
    THEN
        RAISE EXCEPTION 'Say what was done';
    END IF;
    UPDATE report
    SET
        status = p_status
        , resolution = NULLIF ( BTRIM(p_resolution), '' )
        , reviewed_by = v_me
        , reviewed_at = NOW()
    WHERE report.report_id = p_report
    RETURNING *
    INTO v_report;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Report not found';
    END IF;
    RETURN v_report;
END $$;

-- -----------------------------------------------------------------------------
-- Tester feedback.
-- -----------------------------------------------------------------------------
CREATE TABLE public.feedback
(
    feedback_id UUID PRIMARY KEY DEFAULT gen_random_uuid()
    , rider_id UUID NOT NULL REFERENCES rider (rider_id) ON DELETE CASCADE
    , kind TEXT NOT NULL CHECK (kind IN ('bug', 'idea', 'confusing', 'praise', 'other'))
    , body TEXT NOT NULL CHECK (LENGTH(BTRIM(body)) BETWEEN 1 AND 4000)
    , page TEXT CHECK (LENGTH(page) <= 200)
    , device TEXT CHECK (LENGTH(device) <= 300)
    , app_version TEXT CHECK (LENGTH(app_version) <= 40)
    , status TEXT NOT NULL DEFAULT 'new' CHECK (status IN ('new', 'seen', 'planned', 'fixed', 'wont_fix'))
    , admin_note TEXT CHECK (LENGTH(admin_note) <= 2000)
    , reviewed_by UUID REFERENCES rider (rider_id) ON DELETE SET NULL
    , reviewed_at TIMESTAMPTZ
    , created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX ix_feedback_rider ON public.feedback (rider_id, created_at DESC);
CREATE INDEX ix_feedback_status ON public.feedback (status, created_at DESC);
CREATE TRIGGER tr_feedback_touch BEFORE UPDATE ON public.feedback
    FOR EACH ROW EXECUTE FUNCTION private.fn_touch_updated_at();
CREATE TRIGGER tr_feedback_audit AFTER INSERT OR UPDATE OR DELETE ON public.feedback
    FOR EACH ROW EXECUTE FUNCTION private.fn_audit_row('feedback_id');

ALTER TABLE public.feedback ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_feedback_read ON public.feedback
    FOR SELECT
    TO authenticated
    USING
    (
        rider_id = private.fn_me()
        OR private.fn_is_staff(private.fn_me(), 'app_admin')
    );
-- Reads only; every write goes through the functions below.
GRANT SELECT ON public.feedback TO authenticated;

CREATE OR REPLACE FUNCTION public.fn_send_feedback
(
    p_kind TEXT
    , p_body TEXT
    , p_page TEXT DEFAULT NULL
    , p_device TEXT DEFAULT NULL
    , p_app_version TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_me UUID := fn_require_me();
    v_id UUID;
BEGIN
    IF NULLIF ( BTRIM(p_body), '' ) IS NULL THEN
        RAISE EXCEPTION 'Write something first';
    END IF;
    IF
    (
        SELECT COUNT(*)
        FROM feedback
        WHERE
            feedback.rider_id = v_me
            AND feedback.created_at >= NOW() - INTERVAL '1 day'
    ) >= 20
    THEN
        RAISE EXCEPTION 'That''s 20 today — thank you! Send the rest tomorrow.';
    END IF;
    INSERT INTO feedback
    (
        rider_id
        , kind
        , body
        , page
        , device
        , app_version
    )
    VALUES
    (
        v_me
        , p_kind
        , BTRIM(p_body)
        , LEFT(NULLIF ( BTRIM(p_page), '' ), 200)
        , LEFT(NULLIF ( BTRIM(p_device), '' ), 300)
        , LEFT(NULLIF ( BTRIM(p_app_version), '' ), 40)
    )
    RETURNING feedback_id
    INTO v_id;
    RETURN v_id;
END $$;

CREATE OR REPLACE FUNCTION public.fn_feedback_list
(
    p_status TEXT DEFAULT NULL
)
RETURNS TABLE
(
    feedback_id UUID
    , handle TEXT
    , kind TEXT
    , body TEXT
    , page TEXT
    , device TEXT
    , app_version TEXT
    , status TEXT
    , admin_note TEXT
    , reviewed_by_handle TEXT
    , reviewed_at TIMESTAMPTZ
    , created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
BEGIN
    IF NOT fn_is_staff(fn_require_me(), 'app_admin') THEN
        RAISE EXCEPTION 'App admins only' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT
        feedback.feedback_id
        , CAST ( sender.handle AS TEXT ) AS handle
        , feedback.kind
        , feedback.body
        , feedback.page
        , feedback.device
        , feedback.app_version
        , feedback.status
        , feedback.admin_note
        , CAST ( reviewer.handle AS TEXT ) AS reviewed_by_handle
        , feedback.reviewed_at
        , feedback.created_at
    FROM
        feedback
        INNER JOIN rider sender ON sender.rider_id = feedback.rider_id
        LEFT JOIN rider reviewer ON reviewer.rider_id = feedback.reviewed_by
    WHERE
        p_status IS NULL
        OR feedback.status = p_status
    ORDER BY
        feedback.created_at DESC
    LIMIT 500;
END $$;

CREATE OR REPLACE FUNCTION public.fn_review_feedback
(
    p_feedback UUID
    , p_status TEXT
    , p_note TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_me   UUID := fn_require_me();
    v_row  feedback;
    v_note TEXT := NULLIF ( BTRIM(p_note), '' );
BEGIN
    IF NOT fn_is_staff(v_me, 'app_admin') THEN
        RAISE EXCEPTION 'App admins only' USING ERRCODE = '42501';
    END IF;
    UPDATE feedback
    SET
        status = p_status
        , admin_note = COALESCE ( v_note, feedback.admin_note )
        , reviewed_by = v_me
        , reviewed_at = NOW()
    WHERE feedback.feedback_id = p_feedback
    RETURNING *
    INTO v_row;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Feedback not found';
    END IF;
    -- Tell the tester when there's something to tell: a reply, or it's planned / fixed / won't fix.
    IF v_row.rider_id <> v_me
        AND
        (
            v_note IS NOT NULL
            OR p_status IN ('planned', 'fixed', 'wont_fix')
        )
    THEN
        INSERT INTO notification
        (
            rider_id
            , kind
            , payload
        )
        VALUES
        (
            v_row.rider_id
            , 'feedback_update'
            , JSONB_BUILD_OBJECT
              (
                  'feedback_id', v_row.feedback_id
                  , 'status', v_row.status
                  , 'note', v_row.admin_note
                  , 'excerpt', LEFT(v_row.body, 80)
              )
        );
    END IF;
END $$;

-- -----------------------------------------------------------------------------
-- Grants.
-- -----------------------------------------------------------------------------
REVOKE EXECUTE ON FUNCTION public.fn_my_staff() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_report(TEXT, UUID, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_reports(BOOLEAN) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_moderator_read_chat(UUID, TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_review_report(UUID, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_send_feedback(TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_feedback_list(TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_review_feedback(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_my_staff() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_report(TEXT, UUID, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_reports(BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_moderator_read_chat(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_review_report(UUID, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_send_feedback(TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_feedback_list(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_review_feedback(UUID, TEXT, TEXT) TO authenticated;
