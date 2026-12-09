-- =============================================================================
-- 030_event_roles_by_handle.sql — giving riders a job at an event (road captain, sweep, marshal,
-- medic, photographer, lot lead) from the Manage screen.
--
-- event_role (006) let a host add any rider. A role puts the rider's handle on the event page for
-- everyone who can see the event, so it's now limited to riders who are going (or who can manage the
-- event — hosts and co-hosts). A trigger enforces that for every path in; fn_set_event_role takes a
-- handle, so the app doesn't need rider ids. The rider gets an alert ("event_role") when given a job.
-- =============================================================================
SET search_path = public, private, extensions;

CREATE OR REPLACE FUNCTION private.fn_tr_event_role_check()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
BEGIN
    IF NOT EXISTS
    (
        SELECT 1
        FROM event_rsvp
        WHERE
            event_rsvp.event_id = NEW.event_id
            AND event_rsvp.rider_id = NEW.rider_id
            AND event_rsvp.response = 'going'
    )
        AND NOT fn_can_manage_event(NEW.event_id, NEW.rider_id)
    THEN
        RAISE EXCEPTION 'Only riders who are going can get a job at the event';
    END IF;
    RETURN NEW;
END $$;
REVOKE EXECUTE ON FUNCTION private.fn_tr_event_role_check() FROM PUBLIC;

CREATE TRIGGER tr_event_role_check BEFORE INSERT ON public.event_role
    FOR EACH ROW EXECUTE FUNCTION private.fn_tr_event_role_check();

CREATE OR REPLACE FUNCTION public.fn_set_event_role
(
    p_event UUID
    , p_handle TEXT
    , p_role TEXT
    , p_assign BOOLEAN DEFAULT TRUE
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_me    UUID := fn_require_me();
    v_rider UUID;
    v_title TEXT;
BEGIN
    IF NOT fn_can_manage_event(p_event, v_me) THEN
        RAISE EXCEPTION 'Only hosts can hand out jobs' USING ERRCODE = '42501';
    END IF;
    SELECT rider.rider_id
    INTO v_rider
    FROM rider
    WHERE
        LOWER(CAST ( rider.handle AS TEXT )) = LOWER(BTRIM(LTRIM(BTRIM(p_handle), '@')))
        AND rider.status = 'active';
    IF v_rider IS NULL THEN
        RAISE EXCEPTION 'No rider with that handle';
    END IF;
    IF p_assign THEN
        INSERT INTO event_role
        (
            event_id
            , rider_id
            , role
            , assigned_by
        )
        VALUES
        (
            p_event
            , v_rider
            , p_role
            , v_me
        )
        ON CONFLICT DO NOTHING;
        IF FOUND
            AND v_rider <> v_me
        THEN
            SELECT event.title
            INTO v_title
            FROM event
            WHERE event.event_id = p_event;
            INSERT INTO notification
            (
                rider_id
                , kind
                , payload
            )
            VALUES
            (
                v_rider
                , 'event_role'
                , JSONB_BUILD_OBJECT('event_id', p_event, 'title', v_title, 'role', p_role)
            );
        END IF;
    ELSE
        DELETE FROM event_role
        WHERE
            event_role.event_id = p_event
            AND event_role.rider_id = v_rider
            AND event_role.role = p_role;
    END IF;
END $$;
REVOKE EXECUTE ON FUNCTION public.fn_set_event_role(UUID, TEXT, TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_set_event_role(UUID, TEXT, TEXT, BOOLEAN) TO authenticated;
