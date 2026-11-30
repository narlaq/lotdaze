-- =============================================================================
-- 024_event_report.sql — the after-event report, ready for the app.
--
-- event_report and fn_file_event_report exist since 006; the app now has a screen for them
-- (Manage page). This migration:
--   * caps the free-text fields (incident summary, notes) at 2,000 characters;
--   * fn_file_event_report: trims text, ignores "left the lot clean" for ride outs (moving event
--     types), and marks the host's "report due" notification read once the report is filed;
--   * nudges hosts once, a few hours after the event ends, if no report is filed
--     (app_setting 'event_report_reminder_hours', default 3; events that ended in the last 7 days).
-- Who can read a report is unchanged: the event's hosts and moderators (006).
-- =============================================================================
SET search_path = public, private, extensions;

ALTER TABLE public.event_report
    ADD CONSTRAINT event_report_incident_summary_length CHECK (LENGTH(incident_summary) <= 2000)
    , ADD CONSTRAINT event_report_notes_length CHECK (LENGTH(notes) <= 2000);

INSERT INTO public.app_setting
(
    key
    , value
    , description
)
VALUES
    ('event_report_reminder_hours', '3', 'Hours after an event ends that its hosts get one nudge to file the after-event report');

CREATE OR REPLACE FUNCTION public.fn_file_event_report
(
    p_event UUID
    , p_attendance_estimate INTEGER
    , p_lot_left_clean BOOLEAN DEFAULT NULL
    , p_incident_count SMALLINT DEFAULT 0
    , p_incident_summary TEXT DEFAULT NULL
    , p_police_contact TEXT DEFAULT 'none'
    , p_notes TEXT DEFAULT NULL
)
RETURNS public.event_report
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me       UUID := fn_require_me();
    e        event;
    r        event_report;
    v_moving BOOLEAN;
BEGIN
    SELECT *
    INTO e
    FROM event
    WHERE event_id = p_event
    FOR UPDATE;
    IF NOT FOUND
        OR NOT fn_can_manage_event(p_event, me)
    THEN
        RAISE EXCEPTION 'Only hosts can file the after-event report' USING ERRCODE = '42501';
    END IF;
    IF NOW() < e.starts_at THEN
        RAISE EXCEPTION 'The event has not started yet';
    END IF;
    IF e.status IN ('canceled', 'postponed', 'draft') THEN
        RAISE EXCEPTION 'Event is %', e.status;
    END IF;

    -- "Left the lot clean" only means something for events at a spot, not ride outs.
    SELECT event_type.is_moving
    INTO v_moving
    FROM event_type
    WHERE event_type.event_type_id = e.event_type_id;

    INSERT INTO event_report
    (
        event_id
        , filed_by
        , attendance_estimate
        , lot_left_clean
        , incident_count
        , incident_summary
        , police_contact
        , notes
    )
    VALUES
    (
        p_event
        , me
        , p_attendance_estimate
        , CASE
            WHEN v_moving THEN NULL
            ELSE p_lot_left_clean
          END
        , COALESCE ( p_incident_count, 0 )
        , NULLIF ( BTRIM(p_incident_summary), '' )
        , COALESCE ( p_police_contact, 'none' )
        , NULLIF ( BTRIM(p_notes), '' )
    )
    ON CONFLICT (event_id) DO UPDATE
    SET
        attendance_estimate = EXCLUDED.attendance_estimate
        , lot_left_clean = EXCLUDED.lot_left_clean
        , incident_count = EXCLUDED.incident_count
        , incident_summary = EXCLUDED.incident_summary
        , police_contact = EXCLUDED.police_contact
        , notes = EXCLUDED.notes
    RETURNING *
    INTO r;

    UPDATE event
    SET status = 'completed'
    WHERE event_id = p_event;

    -- The "report due" nudge has done its job.
    UPDATE notification
    SET read_at = NOW()
    WHERE
        kind = 'event_report_due'
        AND read_at IS NULL
        AND payload ->> 'event_id' = CAST ( p_event AS TEXT );
    RETURN r;
END $$;

-- Once per event: the host (or, for a crew event, whoever posted it) hears that the report is due.
CREATE OR REPLACE FUNCTION private.fn_run_event_report_reminders()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_hours INTEGER := COALESCE ( CAST ( fn_setting('event_report_reminder_hours') #>> '{}' AS INTEGER ), 3 );
    v_count INTEGER;
BEGIN
    WITH due AS
    (
        SELECT
            event.event_id
            , event.title
            , COALESCE ( event.host_rider_id, event.created_by ) AS host_id
        FROM event
        WHERE
            event.status = 'scheduled'
            AND COALESCE ( event.ends_at, event.starts_at + INTERVAL '12 hours' ) + MAKE_INTERVAL(hours => v_hours) <= NOW()
            AND COALESCE ( event.ends_at, event.starts_at + INTERVAL '12 hours' ) > NOW() - INTERVAL '7 days'
            AND NOT EXISTS
            (
                SELECT 1
                FROM event_report
                WHERE event_report.event_id = event.event_id
            )
    )
    , sent AS
    (
        INSERT INTO notification
        (
            rider_id
            , kind
            , payload
        )
        SELECT
            due.host_id
            , 'event_report_due'
            , JSONB_BUILD_OBJECT('event_id', due.event_id, 'title', due.title)
        FROM due
        WHERE
            due.host_id IS NOT NULL
            AND NOT EXISTS
            (
                SELECT 1
                FROM notification
                WHERE
                    notification.kind = 'event_report_due'
                    AND notification.payload ->> 'event_id' = CAST ( due.event_id AS TEXT )
            )
        RETURNING 1
    )
    SELECT COUNT(*)
    INTO v_count
    FROM sent;
    RETURN v_count;
END $$;
REVOKE EXECUTE ON FUNCTION private.fn_run_event_report_reminders() FROM PUBLIC, anon, authenticated;

DO $$
BEGIN
    IF EXISTS
    (
        SELECT 1
        FROM pg_available_extensions
        WHERE name = 'pg_cron'
    )
    THEN
        CREATE EXTENSION IF NOT EXISTS pg_cron;
        PERFORM cron.schedule('lotdaze-event-report-reminders', '17 * * * *', 'SELECT private.fn_run_event_report_reminders()');
    ELSE
        RAISE NOTICE 'pg_cron not available here; schedule fn_run_event_report_reminders() another way';
    END IF;
END $$;
