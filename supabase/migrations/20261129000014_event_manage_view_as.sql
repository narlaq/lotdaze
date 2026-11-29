-- =============================================================================
-- 014_event_manage_view_as.sql
-- 1. ONE access rule. private.fn_event_access decides "can this rider see the event / the spot"
--    from plain facts (friend? invited? member? RSVP? what time is it?). The real checks
--    (fn_can_see_event / fn_can_see_location, used by RLS) and the host's "view as" preview
--    both call it, so the preview can never drift from what riders actually get.
-- 2. fn_update_event: the one way to edit an event, with the side effects a host would
--    forget (tell attendees about time/spot changes, keep current guests when you
--    tighten who can see it, promote the waitlist when you raise the cap).
-- 3. fn_event_view_as: hosts preview their event as a stranger / friend / crew member /
--    invited rider / someone going, now or at a chosen time.
-- 4. vw_my_hosted_events: the host's home base list.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. The rule, as a pure function of facts. Returns why, too — the preview shows it.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION "private"."fn_event_access"
(
    e                   "public"."event"
    , p_is_manager      BOOLEAN
    , p_blocked         BOOLEAN                     -- blocked by / blocking the host or creator
    , p_banned          BOOLEAN                     -- banned from the hosting crew
    , p_invited         BOOLEAN                     -- personally, or through an invited crew
    , p_member          BOOLEAN                     -- active member of the hosting crew
    , p_friend          BOOLEAN                     -- accepted friend of the host
    , p_rsvp            "public"."rsvp_response"    -- NULL = hasn't answered
    , p_at              TIMESTAMPTZ DEFAULT NOW()
    , OUT sees_event    BOOLEAN
    , OUT sees_spot     BOOLEAN
    , OUT reason        TEXT
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    sees_event := FALSE;
    sees_spot := FALSE;

    -- Can they see the event at all? (Order matters: blocks and bans beat everything but hosting.)
    IF p_is_manager THEN
        sees_event := TRUE;
    ELSIF e."status" = 'draft' THEN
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
        AND e."visibility" <> 'invite_only'
    THEN
        sees_event := TRUE;
    ELSIF e."visibility" = 'public' THEN
        sees_event := TRUE;
    ELSIF e."visibility" = 'friends'
        AND p_friend
    THEN
        sees_event := TRUE;
    ELSE
        reason :=
            CASE e."visibility"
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
    IF e."status" IN ('canceled', 'postponed') THEN
        reason := 'Spot hidden — event is ' || e."status";
        RETURN;
    END IF;
    IF e."location_reveal_at" IS NOT NULL
        AND p_at < e."location_reveal_at"
    THEN
        reason := 'Spot hidden until the reveal time';
        RETURN;
    END IF;
    IF e."location_requires_rsvp"
        AND p_rsvp IS DISTINCT FROM 'going'
        AND p_rsvp IS DISTINCT FROM 'maybe'
    THEN
        reason := 'Spot hidden until they RSVP going or maybe';
        RETURN;
    END IF;
    sees_spot := TRUE;
    reason := 'Sees the event and the spot';
END $$;

-- The real checks now just gather facts about an actual rider and ask the rule.
CREATE OR REPLACE FUNCTION "private"."fn_event_access_for"
(
    p_event             UUID
    , p_rider           UUID
    , p_at              TIMESTAMPTZ DEFAULT NOW()
    , OUT sees_event    BOOLEAN
    , OUT sees_spot     BOOLEAN
    , OUT reason        TEXT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    e "event";
BEGIN
    sees_event := FALSE;
    sees_spot := FALSE;
    IF p_rider IS NULL THEN
        reason := 'Not signed in';
        RETURN;
    END IF;
    SELECT *
    INTO e
    FROM "event"
    WHERE "event_id" = p_event;
    IF NOT FOUND THEN
        reason := 'No such event';
        RETURN;
    END IF;

    SELECT
        "Access"."sees_event"
        , "Access"."sees_spot"
        , "Access"."reason"
    INTO sees_event, sees_spot, reason
    FROM "fn_event_access"(
        e
        , "fn_can_manage_event"(p_event, p_rider)
        , "fn_is_blocked"(p_rider, e."created_by") OR (e."host_rider_id" IS NOT NULL AND "fn_is_blocked"(p_rider, e."host_rider_id"))
        , e."host_org_id" IS NOT NULL
            AND EXISTS
            (
                SELECT 1
                FROM "org_member"
                WHERE
                    "org_id" = e."host_org_id"
                    AND "rider_id" = p_rider
                    AND "status" = 'banned'
            )
        , EXISTS
            (
                SELECT 1
                FROM "event_invite"
                WHERE
                    "event_invite"."event_id" = p_event
                    AND "event_invite"."status" <> 'revoked'
                    AND
                    (
                        "event_invite"."invited_rider_id" = p_rider
                        OR
                        (
                            "event_invite"."invited_org_id" IS NOT NULL
                            AND "fn_org_role"("event_invite"."invited_org_id", p_rider) IS NOT NULL
                        )
                    )
            )
        , e."host_org_id" IS NOT NULL AND "fn_org_role"(e."host_org_id", p_rider) IS NOT NULL
        , "fn_are_friends"(p_rider, COALESCE ( e."host_rider_id", e."created_by" ))
        , (SELECT "response" FROM "event_rsvp" WHERE "event_id" = p_event AND "rider_id" = p_rider)
        , p_at
    ) "Access";
END $$;

CREATE OR REPLACE FUNCTION "private"."fn_can_see_event"
(
    p_event UUID
    , p_rider UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT "sees_event"
    FROM "fn_event_access_for"(p_event, p_rider);
$$;
CREATE OR REPLACE FUNCTION "private"."fn_can_see_location"
(
    p_event UUID
    , p_rider UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT "sees_spot"
    FROM "fn_event_access_for"(p_event, p_rider);
$$;

REVOKE EXECUTE ON FUNCTION
    "private"."fn_event_access"("public"."event", BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, "public"."rsvp_response", TIMESTAMPTZ)
    , "private"."fn_event_access_for"(UUID, UUID, TIMESTAMPTZ)
FROM PUBLIC, "anon";
GRANT EXECUTE ON FUNCTION
    "private"."fn_event_access"("public"."event", BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, "public"."rsvp_response", TIMESTAMPTZ)
    , "private"."fn_event_access_for"(UUID, UUID, TIMESTAMPTZ)
TO "authenticated";

-- -----------------------------------------------------------------------------
-- 2. View as. Hosts only. Audiences are made-up riders, not real people — previewing
--    "as @someone" would let a host learn things about that rider (e.g. that they blocked you).
--    Returns: { audience, at, sees_event, sees_spot, reason, rsvp }
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION "public"."fn_event_view_as"
(
    p_event UUID
    , p_audience TEXT
    , p_at TIMESTAMPTZ DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me     UUID := "fn_require_me"();
    e      "event";
    a      RECORD;
    v_at   TIMESTAMPTZ := COALESCE ( p_at, NOW() );
    v_rsvp "rsvp_response" :=
        CASE p_audience
            WHEN 'going' THEN CAST ( 'going' AS "rsvp_response" )
        END;
BEGIN
    SELECT *
    INTO e
    FROM "event"
    WHERE "event_id" = p_event;
    IF NOT FOUND
        OR NOT "fn_can_manage_event"(p_event, me)
    THEN
        RAISE EXCEPTION 'Event not found';
    END IF;
    IF p_audience NOT IN ('stranger', 'friend', 'crew', 'invited', 'going') THEN
        RAISE EXCEPTION 'Unknown audience %', p_audience;
    END IF;

    SELECT *
    INTO a
    FROM "fn_event_access"(
        e
        , p_is_manager => FALSE
        , p_blocked    => FALSE
        , p_banned     => FALSE
        , p_invited    => p_audience IN ('invited', 'going')
        , p_member     => p_audience = 'crew' AND e."host_org_id" IS NOT NULL
        , p_friend     => p_audience = 'friend'
        , p_rsvp       => v_rsvp
        , p_at         => v_at
    );

    RETURN JSONB_BUILD_OBJECT('audience', p_audience, 'at', v_at, 'rsvp', v_rsvp,
                              'sees_event', a."sees_event", 'sees_spot', a."sees_spot", 'reason', a."reason");
END $$;
REVOKE EXECUTE ON FUNCTION "public"."fn_event_view_as"(UUID, TEXT, TIMESTAMPTZ) FROM PUBLIC, "anon";
GRANT EXECUTE ON FUNCTION "public"."fn_event_view_as"(UUID, TEXT, TIMESTAMPTZ) TO "authenticated";

-- -----------------------------------------------------------------------------
-- 3. Edit an event. p_changes holds only the fields to change, e.g.
--      {"title": "Sunday Lot Day", "starts_at": "2026-12-06T18:00:00Z", "ends_at": null}
--    A key set to null clears that field (where clearing makes sense).
--    Spot fields: place_name, address, latitude, longitude, meet_notes, route_url;
--    {"spot": null} removes the spot.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION "public"."fn_update_event"
(
    p_event UUID
    , p_changes JSONB
)
RETURNS "public"."event"
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me             UUID := "fn_require_me"();
    old            "event";
    e              "event";
    c              JSONB := COALESCE ( p_changes, CAST ( '{}' AS JSONB ) );
    loc            "event_location";
    v_spot_changed BOOLEAN := FALSE;
BEGIN
    SELECT *
    INTO old
    FROM "event"
    WHERE "event_id" = p_event
    FOR UPDATE;
    IF NOT FOUND
        OR NOT "fn_can_manage_event"(p_event, me)
    THEN
        RAISE EXCEPTION 'Event not found';
    END IF;
    IF old."status" IN ('canceled', 'completed') THEN
        RAISE EXCEPTION 'This event is % and can''t be edited', old."status";
    END IF;
    IF COALESCE ( old."ends_at", old."starts_at" + INTERVAL '12 hours' ) < NOW() THEN
        RAISE EXCEPTION 'This event is over and can''t be edited';
    END IF;

    e := old;
    IF c ? 'title' THEN
        e."title" := c ->> 'title';
    END IF;
    IF c ? 'description' THEN
        e."description" := NULLIF ( TRIM(c ->> 'description'), '' );
    END IF;
    IF c ? 'house_rules' THEN
        e."house_rules" := NULLIF ( TRIM(c ->> 'house_rules'), '' );
    END IF;
    IF c ? 'general_area' THEN
        e."general_area" := c ->> 'general_area';
    END IF;
    IF c ? 'area_place_id' THEN
        e."area_place_id" := CAST ( c ->> 'area_place_id' AS INTEGER );
    END IF;
    IF c ? 'starts_at' THEN
        e."starts_at" := CAST ( c ->> 'starts_at' AS TIMESTAMPTZ );
    END IF;
    IF c ? 'ends_at' THEN
        e."ends_at" := CAST ( c ->> 'ends_at' AS TIMESTAMPTZ );
    END IF;
    IF c ? 'visibility' THEN
        e."visibility" := CAST ( c ->> 'visibility' AS "event_visibility" );
    END IF;
    IF c ? 'location_reveal_at' THEN
        e."location_reveal_at" := CAST ( c ->> 'location_reveal_at' AS TIMESTAMPTZ );
    END IF;
    IF c ? 'location_requires_rsvp' THEN
        e."location_requires_rsvp" := COALESCE ( CAST ( c ->> 'location_requires_rsvp' AS BOOLEAN ), TRUE );
    END IF;
    IF c ? 'capacity' THEN
        e."capacity" := CAST ( c ->> 'capacity' AS SMALLINT );
    END IF;
    IF c ? 'event_type_code' THEN
        SELECT "event_type_id"
        INTO e."event_type_id"
        FROM "event_type"
        WHERE "code" = c ->> 'event_type_code';
        IF e."event_type_id" IS NULL THEN
            RAISE EXCEPTION 'Unknown event type %', c ->> 'event_type_code';
        END IF;
    END IF;
    IF c ? 'publish'
        AND CAST ( c ->> 'publish' AS BOOLEAN )
        AND old."status" = 'draft'
    THEN
        e."status" := 'scheduled';
    END IF;

    IF e."visibility" = 'org'
        AND e."host_org_id" IS NULL
    THEN
        RAISE EXCEPTION 'Crew-only events have to be hosted as a crew';
    END IF;
    IF e."starts_at" IS DISTINCT FROM old."starts_at"
        AND e."starts_at" < NOW() - INTERVAL '1 hour'
    THEN
        RAISE EXCEPTION 'Start time is in the past';
    END IF;

    UPDATE "event"
    SET
        "title" = e."title"
        , "description" = e."description"
        , "house_rules" = e."house_rules"
        , "general_area" = e."general_area"
        , "area_place_id" = e."area_place_id"
        , "event_type_id" = e."event_type_id"
        , "starts_at" = e."starts_at"
        , "ends_at" = e."ends_at"
        , "visibility" = e."visibility"
        , "location_reveal_at" = e."location_reveal_at"
        , "location_requires_rsvp" = e."location_requires_rsvp"
        , "capacity" = e."capacity"
        , "status" = e."status"
    WHERE "event_id" = p_event
    RETURNING *
    INTO e;

    -- The spot.
    IF c ? 'spot'
        AND JSONB_TYPEOF(c -> 'spot') = 'null'
    THEN
        DELETE FROM "event_location"
        WHERE "event_id" = p_event;
        v_spot_changed := FOUND;
    ELSIF c ?| ARRAY['place_name', 'address', 'latitude', 'longitude', 'meet_notes', 'route_url'] THEN
        SELECT *
        INTO loc
        FROM "event_location"
        WHERE "event_id" = p_event;
        IF NOT FOUND THEN
            loc."event_id" := p_event;
        END IF;
        IF c ? 'place_name' THEN
            loc."place_name" := NULLIF ( TRIM(c ->> 'place_name'), '' );
        END IF;
        IF c ? 'address' THEN
            loc."address" := NULLIF ( TRIM(c ->> 'address'), '' );
        END IF;
        IF c ? 'latitude' THEN
            loc."latitude" := CAST ( c ->> 'latitude' AS NUMERIC );
        END IF;
        IF c ? 'longitude' THEN
            loc."longitude" := CAST ( c ->> 'longitude' AS NUMERIC );
        END IF;
        IF c ? 'meet_notes' THEN
            loc."meet_notes" := NULLIF ( TRIM(c ->> 'meet_notes'), '' );
        END IF;
        IF c ? 'route_url' THEN
            loc."route_url" := NULLIF ( TRIM(c ->> 'route_url'), '' );
        END IF;
        loc."place_name" := COALESCE ( loc."place_name", 'Spot' );

        INSERT INTO "event_location"
        (
            "event_id"
            , "place_name"
            , "address"
            , "latitude"
            , "longitude"
            , "meet_notes"
            , "route_url"
        )
        VALUES
        (
            p_event
            , loc."place_name"
            , loc."address"
            , loc."latitude"
            , loc."longitude"
            , loc."meet_notes"
            , loc."route_url"
        )
        ON CONFLICT ("event_id") DO UPDATE
        SET
            "place_name" = EXCLUDED."place_name"
            , "address" = EXCLUDED."address"
            , "latitude" = EXCLUDED."latitude"
            , "longitude" = EXCLUDED."longitude"
            , "meet_notes" = EXCLUDED."meet_notes"
            , "route_url" = EXCLUDED."route_url"
        WHERE
            ("event_location"."place_name", "event_location"."address", "event_location"."latitude",
             "event_location"."longitude", "event_location"."meet_notes")
                IS DISTINCT FROM
            (EXCLUDED."place_name", EXCLUDED."address", EXCLUDED."latitude", EXCLUDED."longitude", EXCLUDED."meet_notes")
            OR "event_location"."route_url" IS DISTINCT FROM EXCLUDED."route_url";
        v_spot_changed := FOUND;
    END IF;

    -- Side effects riders care about. Update text never contains the spot itself.
    IF e."starts_at" IS DISTINCT FROM old."starts_at"
        OR e."ends_at" IS DISTINCT FROM old."ends_at"
    THEN
        INSERT INTO "event_update"
        (
            "event_id"
            , "posted_by"
            , "update_kind"
            , "body"
        )
        VALUES
        (
            p_event
            , me
            , 'time_change'
            , 'The host changed the time — check the event for the new one.'
        );
    END IF;
    IF v_spot_changed
        AND old."status" <> 'draft'
    THEN
        INSERT INTO "event_update"
        (
            "event_id"
            , "posted_by"
            , "update_kind"
            , "body"
        )
        VALUES
        (
            p_event
            , me
            , 'location_change'
            , 'The host changed the spot. If you can see it, check it again before you roll out.'
        );
    END IF;
    -- Tightening who can see it shouldn't kick out people already coming: they get invited.
    IF e."visibility" IS DISTINCT FROM old."visibility" THEN
        INSERT INTO "event_invite"
        (
            "event_id"
            , "invited_rider_id"
            , "invited_by"
        )
        SELECT
            p_event
            , "event_rsvp"."rider_id"
            , me
        FROM "event_rsvp"
        WHERE
            "event_rsvp"."event_id" = p_event
            AND "event_rsvp"."response" IN ('going', 'maybe', 'waitlist')
            AND NOT "fn_can_manage_event"(p_event, "event_rsvp"."rider_id")
        ON CONFLICT ("event_id", "invited_rider_id") WHERE "invited_rider_id" IS NOT NULL
        DO UPDATE
        SET "status" = 'sent'
        WHERE "event_invite"."status" = 'revoked';
    END IF;
    IF e."capacity" IS DISTINCT FROM old."capacity" THEN
        PERFORM "fn_promote_waitlist"(p_event);
    END IF;
    RETURN e;
END $$;
REVOKE EXECUTE ON FUNCTION "public"."fn_update_event"(UUID, JSONB) FROM PUBLIC, "anon";
GRANT EXECUTE ON FUNCTION "public"."fn_update_event"(UUID, JSONB) TO "authenticated";

-- Edits go through fn_update_event now (it posts the "time changed" notes, keeps guests, etc.).
-- Direct column updates stay only for the two settings that have no side effects.
REVOKE UPDATE ON "public"."event" FROM "authenticated";
GRANT UPDATE ("area_place_id", "chat_hide_after_days") ON "public"."event" TO "authenticated";

-- Host's own updates/cancel get a function-level guard against editing a finished event too.
-- (fn_post_event_update is unchanged.)

-- -----------------------------------------------------------------------------
-- 4. Home base for hosts: every event I can manage — drafts, upcoming, past.
-- -----------------------------------------------------------------------------
CREATE VIEW "public"."vw_my_hosted_events" WITH (security_invoker = TRUE) AS
SELECT
    "vw_event_card".*
    , "event"."location_requires_rsvp"
    , "event"."created_at"
    ,
    (
        SELECT COUNT(*)
        FROM "public"."event_invite"
        WHERE
            "event_invite"."event_id" = "vw_event_card"."event_id"
            AND "event_invite"."status" <> 'revoked'
    ) "invite_count"
    ,
    (
        SELECT MAX("event_update"."created_at")
        FROM "public"."event_update"
        WHERE "event_update"."event_id" = "vw_event_card"."event_id"
    ) "last_update_at"
FROM
    "public"."vw_event_card"
    INNER JOIN "public"."event" ON "event"."event_id" = "vw_event_card"."event_id"
WHERE "vw_event_card"."i_can_manage";
GRANT SELECT ON "public"."vw_my_hosted_events" TO "authenticated";
