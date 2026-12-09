-- =============================================================================
-- 033_delete_canceled_event.sql — get a canceled event off everyone's screens.
--
-- A duplicate made by mistake, or an event posted twice when the app hung, gets canceled and then
-- deleted. Deleting:
--   * only a canceled event (cancel it first, so guests got the "canceled" note);
--   * by its hosts (anyone who can manage it), or a platform app_admin;
--   * hides it from everyone, hosts included — feed, near-me, hosting list, event page, links
--     (one rule: private.fn_event_access);
--   * closes its chat right away, and clears alerts that point at it.
-- Nothing is erased: the row stays with deleted_at / deleted_by / delete_reason, so reports and the
-- audit trail still resolve, and a mistake can be undone in the SQL Editor (README "Moderation").
-- =============================================================================
SET search_path = public, private, extensions;

ALTER TABLE public.event
    ADD COLUMN deleted_at TIMESTAMPTZ
    , ADD COLUMN deleted_by UUID REFERENCES public.rider (rider_id)
    , ADD COLUMN delete_reason TEXT CHECK (LENGTH(delete_reason) <= 500);

CREATE OR REPLACE FUNCTION private.fn_event_access
(
    e public.event
    , p_is_manager BOOLEAN
    , p_blocked BOOLEAN
    , p_banned BOOLEAN
    , p_invited BOOLEAN
    , p_member BOOLEAN
    , p_friend BOOLEAN
    , p_rsvp public.rsvp_response
    , p_at TIMESTAMPTZ DEFAULT NOW()
    , OUT sees_event BOOLEAN
    , OUT sees_spot BOOLEAN
    , OUT reason TEXT
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    sees_event := FALSE;
    sees_spot := FALSE;

    -- Can they see the event at all? (Order matters: a deleted event is gone for everyone, hosts too;
    -- then blocks and bans beat everything but hosting.)
    IF e.deleted_at IS NOT NULL THEN
        reason := 'Deleted';
        RETURN;
    ELSIF p_is_manager THEN
        sees_event := TRUE;
    ELSIF e.status = 'draft' THEN
        reason := 'Draft — only hosts see drafts';
        RETURN;
    ELSIF p_blocked THEN
        reason := 'Blocked — hidden both ways';
        RETURN;
    ELSIF p_banned THEN
        reason := 'Banned from the hosting crew';
        RETURN;
    ELSIF p_invited THEN
        sees_event := TRUE;
    ELSIF p_member
        AND e.visibility <> 'invite_only'
    THEN
        sees_event := TRUE;
    ELSIF e.visibility = 'public' THEN
        sees_event := TRUE;
    ELSIF e.visibility = 'friends'
        AND p_friend
    THEN
        sees_event := TRUE;
    ELSE
        reason :=
            CASE e.visibility
                WHEN 'invite_only' THEN 'Invite only — they aren''t invited'
                WHEN 'friends'     THEN 'Friends only — they aren''t your friend'
                WHEN 'org'         THEN 'Crew only — they aren''t in the crew'
            END;
        RETURN;
    END IF;

    -- They see the event. Do they see the spot?
    IF p_is_manager THEN
        sees_spot := TRUE;
        reason := 'Host';
        RETURN;
    END IF;
    IF e.status IN ('canceled', 'postponed') THEN
        reason := 'Spot hidden — event is ' || e.status;
        RETURN;
    END IF;
    IF e.location_reveal_at IS NOT NULL
        AND p_at < e.location_reveal_at
    THEN
        reason := 'Spot hidden until the reveal time';
        RETURN;
    END IF;
    IF e.location_requires_rsvp
        AND p_rsvp IS DISTINCT FROM 'going'
        AND p_rsvp IS DISTINCT FROM 'maybe'
    THEN
        reason := 'Spot hidden until they RSVP going or maybe';
        RETURN;
    END IF;
    sees_spot := TRUE;
    reason := 'Sees the event and the spot';
END $$;

CREATE OR REPLACE FUNCTION public.fn_delete_event
(
    p_event UUID
    , p_reason TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_me     UUID := fn_require_me();
    v_event  event;
    v_admin  BOOLEAN := fn_is_staff(fn_require_me(), 'app_admin');
    v_reason TEXT := NULLIF ( BTRIM(p_reason), '' );
BEGIN
    SELECT *
    INTO v_event
    FROM event
    WHERE event.event_id = p_event;
    IF NOT FOUND
        OR v_event.deleted_at IS NOT NULL
    THEN
        RAISE EXCEPTION 'Event not found';
    END IF;
    IF NOT fn_can_manage_event(p_event, v_me)
        AND NOT v_admin
    THEN
        RAISE EXCEPTION 'Only the event''s hosts can delete it' USING ERRCODE = '42501';
    END IF;
    IF v_event.status <> 'canceled' THEN
        RAISE EXCEPTION 'Cancel the event first — that tells everyone who was going';
    END IF;
    IF NOT fn_can_manage_event(p_event, v_me)
        AND v_reason IS NULL
    THEN
        RAISE EXCEPTION 'Say why you''re deleting someone else''s event';
    END IF;

    UPDATE event
    SET
        deleted_at = NOW()
        , deleted_by = v_me
        , delete_reason = v_reason
    WHERE event.event_id = p_event;

    -- Its chat closes now (the usual purge schedule still clears it later).
    UPDATE conversation
    SET
        locked_at = LEAST(COALESCE ( conversation.locked_at, NOW() ), NOW())
        , hidden_at = LEAST(COALESCE ( conversation.hidden_at, NOW() ), NOW())
    WHERE
        conversation.event_id = p_event
        AND conversation.purged_at IS NULL;

    -- Alerts that would open it (report due, a job at it…) go.
    DELETE FROM notification
    WHERE notification.payload ->> 'event_id' = CAST ( p_event AS TEXT );
END $$;
REVOKE EXECUTE ON FUNCTION public.fn_delete_event(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_delete_event(UUID, TEXT) TO authenticated;
