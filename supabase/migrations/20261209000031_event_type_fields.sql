-- =============================================================================
-- 031_event_type_fields.sql — each kind of event asks for what fits it.
--
-- event_type gets the settings the Host form, the event page and Manage read (Lucas can change any of
-- them with an UPDATE in the SQL Editor, no app release):
--   start_label / end_label     "Roll out" + "Wraps up" for rides, "Doors open" for shows, "Gates open" for track days
--   place_label / place_hint    "The lot", "Meet-up spot", "Venue", "The track", "Whose garage"
--   spot_rules                  hidden = the spot is behind RSVP/reveal by default (lot days, bike nights,
--                               hang outs, ride outs, wrench sessions); open = the rules are there but start
--                               open (charity/memorial rides, shows); none = no spot rules (track days)
--   uses_lot_permission         saved spots + the lot-permission badge (lot days, bike nights, hang outs, shows).
--                               Other kinds read "not_applicable", in the badge and in the public numbers.
--   uses_route, uses_capacity
--   officials                   off / optional (lot days: a link) / shown (rides, shows: a card)
--   jobs                        which jobs a host can hand out; rides get corkers (block intersections as the
--                               group passes). Enforced on every path into event_role.
--   default_house_rules, blurb  the starter rules and a one-line description under the type picker
-- Charity Ride becomes "Charity / Memorial Ride" (one type; code CHARITY unchanged).
--
-- Type-specific details: event_type_detail lists the extra fields each kind asks for (who a charity or
-- memorial ride is for, a donation link, where a ride goes, track fee and gear, show entry fees and
-- classes, what's on the bench…). event_detail holds an event's answers, written only by
-- fn_set_event_details (hosts; checks each field's kind) and read only through fn_event_details, which
-- hides fields that give away a location (a ride's destination) from anyone who can't see the spot yet.
-- =============================================================================
SET search_path = public, private, extensions;

-- -----------------------------------------------------------------------------
-- Settings per kind of event.
-- -----------------------------------------------------------------------------
ALTER TABLE public.event_type
    ADD COLUMN start_label TEXT NOT NULL DEFAULT 'Starts' CHECK (LENGTH(start_label) BETWEEN 1 AND 30)
    , ADD COLUMN end_label TEXT NOT NULL DEFAULT 'Ends' CHECK (LENGTH(end_label) BETWEEN 1 AND 30)
    , ADD COLUMN place_label TEXT NOT NULL DEFAULT 'The spot' CHECK (LENGTH(place_label) BETWEEN 1 AND 30)
    , ADD COLUMN place_hint TEXT CHECK (LENGTH(place_hint) <= 60)
    , ADD COLUMN spot_rules TEXT NOT NULL DEFAULT 'hidden' CHECK (spot_rules IN ('hidden', 'open', 'none'))
    , ADD COLUMN uses_lot_permission BOOLEAN NOT NULL DEFAULT TRUE
    , ADD COLUMN uses_route BOOLEAN NOT NULL DEFAULT FALSE
    , ADD COLUMN uses_capacity BOOLEAN NOT NULL DEFAULT TRUE
    , ADD COLUMN officials TEXT NOT NULL DEFAULT 'off' CHECK (officials IN ('off', 'optional', 'shown'))
    , ADD COLUMN jobs TEXT[] NOT NULL DEFAULT '{}'
        CHECK (jobs <@ ARRAY['road_captain', 'sweep', 'corker', 'marshal', 'lot_lead', 'medic', 'photographer'])
    , ADD COLUMN default_house_rules TEXT CHECK (LENGTH(default_house_rules) <= 2000)
    , ADD COLUMN blurb TEXT CHECK (LENGTH(blurb) <= 120);

UPDATE public.event_type
SET
    start_label = settings.start_label
    , end_label = settings.end_label
    , place_label = settings.place_label
    , place_hint = settings.place_hint
    , spot_rules = settings.spot_rules
    , uses_lot_permission = settings.uses_lot_permission
    , uses_route = settings.uses_route
    , uses_capacity = settings.uses_capacity
    , officials = settings.officials
    , jobs = settings.jobs
    , default_house_rules = settings.default_house_rules
    , blurb = settings.blurb
FROM
(
    VALUES
        ('LOT_DAY', 'Starts', 'Ends', 'The lot', 'Old Kmart lot', 'hidden', TRUE, FALSE, TRUE, 'optional'
            , ARRAY['lot_lead', 'marshal', 'medic', 'photographer']
            , 'Respect the lot. No street riding on the way in or out. Pack out your trash. Gone by dark.'
            , 'Riding and stunting in a lot, with the owner''s OK')
        , ('RIDE_OUT', 'Roll out', 'Wraps up', 'Meet-up spot', 'Meijer lot on Westnedge', 'hidden', FALSE, TRUE, TRUE, 'shown'
            , ARRAY['road_captain', 'sweep', 'corker', 'medic', 'photographer']
            , 'Show up with a full tank. Stay behind the road captain and ahead of the sweep. Corkers hold intersections only where it''s been cleared. No stunts on public roads.'
            , 'A group ride from a meet-up spot')
        , ('SHOW', 'Doors open', 'Ends', 'Venue', 'County fairgrounds', 'open', TRUE, FALSE, TRUE, 'shown'
            , ARRAY['lot_lead', 'marshal', 'photographer']
            , 'Show bikes stay parked unless staff say otherwise. Burnouts and stunts only in the demo area. Respect the venue.'
            , 'Bikes on display, judging, demos')
        , ('HANG_OUT', 'Starts', 'Ends', 'The spot', 'Back lot by the docks', 'hidden', TRUE, FALSE, TRUE, 'off'
            , CAST ( ARRAY[] AS TEXT[] )
            , 'Respect the spot and the neighbors. Pack out your trash.'
            , 'Bikes parked, people talking')
        , ('BIKE_NIGHT', 'Starts', 'Ends', 'The spot', 'Joe''s Bar back lot', 'hidden', TRUE, FALSE, TRUE, 'off'
            , ARRAY['lot_lead', 'marshal', 'photographer']
            , 'Park where the host says. No burnouts or stunts in the lot. Respect the business that''s having us.'
            , 'A regular night at a business that welcomes bikes')
        , ('TRACK_DAY', 'Gates open', 'Ends', 'The track', 'Grattan Raceway', 'none', FALSE, FALSE, TRUE, 'off'
            , ARRAY['marshal', 'medic']
            , 'Tech inspection before your first session. Full gear on track. Follow the flaggers and your group.'
            , 'Sessions on a closed course')
        , ('WRENCH', 'Starts', 'Ends', 'Whose garage', 'Dre''s garage', 'hidden', FALSE, FALSE, TRUE, 'off'
            , CAST ( ARRAY[] AS TEXT[] )
            , 'Clean up your parts and fluids. Ask before using someone''s tools.'
            , 'Working on bikes together')
        , ('CHARITY', 'Roll out', 'Wraps up', 'Meet-up spot', 'VFW Post 1527 lot', 'open', FALSE, TRUE, FALSE, 'shown'
            , ARRAY['road_captain', 'sweep', 'corker', 'medic', 'photographer']
            , 'Ride for the cause. Stay behind the road captain and ahead of the sweep. Corkers hold intersections only where it''s been cleared. No stunts on public roads.'
            , 'A ride for a cause or in someone''s memory')
) settings
(
    code
    , start_label
    , end_label
    , place_label
    , place_hint
    , spot_rules
    , uses_lot_permission
    , uses_route
    , uses_capacity
    , officials
    , jobs
    , default_house_rules
    , blurb
)
WHERE event_type.code = settings.code;

UPDATE public.event_type
SET name = 'Charity / Memorial Ride'
WHERE event_type.code = 'CHARITY';

-- -----------------------------------------------------------------------------
-- Jobs: corkers, and only the jobs that fit the kind of event.
-- -----------------------------------------------------------------------------
ALTER TABLE public.event_role
    DROP CONSTRAINT event_role_role_check
    , ADD CONSTRAINT event_role_role_check
        CHECK (role IN ('road_captain', 'sweep', 'corker', 'marshal', 'lot_lead', 'medic', 'photographer'));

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
        FROM
            event
            INNER JOIN event_type ON event_type.event_type_id = event.event_type_id
        WHERE
            event.event_id = NEW.event_id
            AND NEW.role = ANY (event_type.jobs)
    )
    THEN
        RAISE EXCEPTION 'That job isn''t one for this kind of event';
    END IF;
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

-- -----------------------------------------------------------------------------
-- Lot permission only where it fits: everything else reads "not_applicable" (badge and public numbers).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.fn_event_uses_lot_permission
(
    p_event UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT event_type.uses_lot_permission
    FROM
        event
        INNER JOIN event_type ON event_type.event_type_id = event.event_type_id
    WHERE event.event_id = p_event;
$$;
REVOKE EXECUTE ON FUNCTION private.fn_event_uses_lot_permission(UUID) FROM PUBLIC;

CREATE OR REPLACE FUNCTION private.fn_event_permission_status
(
    p_event UUID
)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_spot UUID;
BEGIN
    IF NOT fn_can_see_event(p_event, fn_me()) THEN
        RETURN NULL;
    END IF;
    IF NOT fn_event_uses_lot_permission(p_event) THEN
        RETURN 'not_applicable';
    END IF;
    SELECT event_location.spot_id
    INTO v_spot
    FROM event_location
    WHERE event_location.event_id = p_event;
    IF v_spot IS NULL THEN
        RETURN 'unconfirmed';
    END IF;
    RETURN fn_spot_permission_status(v_spot, fn_event_local_date(p_event));
END $$;

CREATE OR REPLACE FUNCTION private.fn_permission_status_internal
(
    p_event UUID
)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_spot UUID;
BEGIN
    IF NOT fn_event_uses_lot_permission(p_event) THEN
        RETURN 'not_applicable';
    END IF;
    SELECT event_location.spot_id
    INTO v_spot
    FROM event_location
    WHERE event_location.event_id = p_event;
    IF fn_spot_permission_status(v_spot, fn_event_local_date(p_event)) IN ('confirmed', 'confirmed_verbal') THEN
        RETURN 'confirmed';
    END IF;
    RETURN 'unconfirmed';
END $$;

-- The public numbers and track records count permission only over events where it applies.

CREATE OR REPLACE FUNCTION public.fn_public_stats
(
    p_area TEXT DEFAULT NULL
    , p_from DATE DEFAULT CAST ( NOW() - INTERVAL '12 months' AS DATE )
    , p_to DATE DEFAULT CAST ( NOW() AS DATE )
)
RETURNS TABLE
(
    area TEXT
    , month DATE
    , events BIGINT
    , headcount BIGINT
    , checked_in_on_app BIGINT
    , fixed_spot_events BIGINT
    , permission_confirmed_pct NUMERIC
    , ride_outs BIGINT
    , officials_coordinated_pct NUMERIC
    , left_clean_pct NUMERIC
    , incident_free_events BIGINT
    , incidents BIGINT
    , police_contacts JSONB
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        vw_stats_events.area
        , vw_stats_events.month
        , COUNT(*)
        , COALESCE ( SUM(vw_stats_events.attendance_estimate), 0 )
        , COALESCE ( SUM(vw_stats_events.checkins), 0 )
        , COUNT(*) FILTER (WHERE NOT vw_stats_events.is_moving)
        , ROUND(100.0 * COUNT(*) FILTER (WHERE vw_stats_events.permission_status = 'confirmed')
            / NULLIF ( COUNT(*) FILTER (WHERE vw_stats_events.permission_status <> 'not_applicable'), 0 ), 1)
        , COUNT(*) FILTER (WHERE vw_stats_events.is_moving)
        , ROUND(100.0 * COUNT(*) FILTER (WHERE vw_stats_events.is_moving AND vw_stats_events.coordinated)
            / NULLIF ( COUNT(*) FILTER (WHERE vw_stats_events.is_moving), 0 ), 1)
        , ROUND(100.0 * COUNT(*) FILTER (WHERE vw_stats_events.lot_left_clean)
            / NULLIF ( COUNT(*) FILTER (WHERE vw_stats_events.lot_left_clean IS NOT NULL), 0 ), 1)
        , COUNT(*) FILTER (WHERE vw_stats_events.incident_count = 0)
        , COALESCE ( SUM(vw_stats_events.incident_count), 0 )
        , COALESCE (
            (
                SELECT JSONB_OBJECT_AGG(pc, n)
                FROM
                (
                    SELECT
                        cell.police_contact AS pc
                        , COUNT(*) AS n
                    FROM vw_stats_events cell
                    WHERE
                        cell.area = vw_stats_events.area
                        AND cell.month = vw_stats_events.month
                        AND cell.police_contact <> 'none'
                    GROUP BY
                        cell.police_contact
                ) contacts
            )
            , CAST ( '{}' AS JSONB ) )
    FROM vw_stats_events
    WHERE
        (
            p_area IS NULL
            OR vw_stats_events.area = LOWER(BTRIM(p_area))
        )
        AND vw_stats_events.month BETWEEN CAST ( DATE_TRUNC('month', p_from) AS DATE ) AND p_to
    GROUP BY
        vw_stats_events.area
        , vw_stats_events.month
    HAVING
        COUNT(*) >= CAST ( fn_setting('stats_min_events_per_cell') #>> '{}' AS INT )
    ORDER BY
        vw_stats_events.area
        , vw_stats_events.month;
$$;

CREATE OR REPLACE FUNCTION public.fn_track_record
(
    p_host_rider UUID DEFAULT NULL
    , p_host_org UUID DEFAULT NULL
)
RETURNS TABLE
(
    events_completed BIGINT
    , incident_free BIGINT
    , left_clean_pct NUMERIC
    , permission_confirmed_pct NUMERIC
    , total_headcount BIGINT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        COUNT(*)
        , COUNT(*) FILTER (WHERE vw_stats_events.incident_count = 0)
        , ROUND(100.0 * COUNT(*) FILTER (WHERE vw_stats_events.lot_left_clean)
            / NULLIF ( COUNT(*) FILTER (WHERE vw_stats_events.lot_left_clean IS NOT NULL), 0 ), 1)
        , ROUND(100.0 * COUNT(*) FILTER (WHERE vw_stats_events.permission_status = 'confirmed')
            / NULLIF ( COUNT(*) FILTER (WHERE vw_stats_events.permission_status <> 'not_applicable'), 0 ), 1)
        , COALESCE ( SUM(vw_stats_events.attendance_estimate), 0 )
    FROM
        vw_stats_events
        INNER JOIN event ON event.event_id = vw_stats_events.event_id
    WHERE
        fn_me() IS NOT NULL
        AND NUM_NONNULLS(p_host_rider, p_host_org) = 1
        AND
        (
            event.host_rider_id = p_host_rider
            OR event.host_org_id = p_host_org
        );
$$;

-- -----------------------------------------------------------------------------
-- Type-specific details.
-- -----------------------------------------------------------------------------
CREATE TABLE public.event_type_detail
(
    event_type_id SMALLINT NOT NULL REFERENCES event_type (event_type_id)
    , key TEXT NOT NULL CHECK (key ~ '^[a-z][a-z0-9_]{1,30}$')
    , label TEXT NOT NULL CHECK (LENGTH(label) BETWEEN 1 AND 40)
    , kind TEXT NOT NULL CHECK (kind IN ('text', 'url', 'money'))
    , hint TEXT CHECK (LENGTH(hint) <= 120)
    , is_required BOOLEAN NOT NULL DEFAULT FALSE
    , follows_spot BOOLEAN NOT NULL DEFAULT FALSE
    , sort_order SMALLINT NOT NULL DEFAULT 100
    , PRIMARY KEY (event_type_id, key)
);
ALTER TABLE public.event_type_detail ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_event_type_detail_read ON public.event_type_detail
    FOR SELECT
    TO authenticated
    USING (TRUE);
GRANT SELECT ON public.event_type_detail TO authenticated;

INSERT INTO public.event_type_detail
(
    event_type_id
    , key
    , label
    , kind
    , hint
    , is_required
    , follows_spot
    , sort_order
)
SELECT
    event_type.event_type_id
    , details.key
    , details.label
    , details.kind
    , details.hint
    , details.is_required
    , details.follows_spot
    , details.sort_order
FROM
(
    VALUES
        ('LOT_DAY', 'skill_level', 'Who it''s for', 'text', 'All levels — beginners welcome', FALSE, FALSE, 10)
        , ('LOT_DAY', 'surface', 'The surface', 'text', 'Smooth asphalt, a few cracks by the cart corral', FALSE, FALSE, 20)
        , ('RIDE_OUT', 'destination', 'Riding to', 'text', 'Saugatuck beach and back', FALSE, TRUE, 10)
        , ('RIDE_OUT', 'distance', 'Distance', 'text', 'About 90 miles round trip', FALSE, FALSE, 20)
        , ('RIDE_OUT', 'pace', 'Pace', 'text', 'Chill cruise — no one gets left', FALSE, FALSE, 30)
        , ('CHARITY', 'riding_for', 'Riding for', 'text', 'In memory of Marcus “Bigz” Hill · or · Toys for Tots', TRUE, FALSE, 10)
        , ('CHARITY', 'donation_link', 'Donation or fundraiser link', 'url', 'https://…', FALSE, FALSE, 20)
        , ('CHARITY', 'destination', 'Riding to', 'text', 'Fort Custer cemetery', FALSE, TRUE, 30)
        , ('CHARITY', 'distance', 'Distance', 'text', 'About 25 miles', FALSE, FALSE, 40)
        , ('SHOW', 'entry_fee', 'Bike entry', 'money', '20', FALSE, FALSE, 10)
        , ('SHOW', 'spectator_fee', 'Spectators', 'money', '0 = free', FALSE, FALSE, 20)
        , ('SHOW', 'classes', 'Classes and awards', 'text', 'Best stunt build, cleanest sportbike, people''s choice', FALSE, FALSE, 30)
        , ('SHOW', 'register_link', 'Registration link', 'url', 'https://…', FALSE, FALSE, 40)
        , ('TRACK_DAY', 'track_fee', 'Track fee', 'money', '150', FALSE, FALSE, 10)
        , ('TRACK_DAY', 'gear', 'Gear required', 'text', 'Full leathers or zipped two-piece, back protector, DOT helmet', FALSE, FALSE, 20)
        , ('TRACK_DAY', 'groups', 'Groups', 'text', 'Novice / Intermediate / Advanced', FALSE, FALSE, 30)
        , ('TRACK_DAY', 'register_link', 'Sign-up link', 'url', 'https://…', FALSE, FALSE, 40)
        , ('BIKE_NIGHT', 'food_drink', 'Food and drink', 'text', 'Food truck out back, bar inside', FALSE, FALSE, 10)
        , ('WRENCH', 'working_on', 'On the bench', 'text', 'Valve adjustment on a ZX-6R', FALSE, FALSE, 10)
        , ('WRENCH', 'bring', 'Bring', 'text', 'Your own tools and parts', FALSE, FALSE, 20)
) details
(
    type_code
    , key
    , label
    , kind
    , hint
    , is_required
    , follows_spot
    , sort_order
)
INNER JOIN event_type ON event_type.code = details.type_code;

CREATE TABLE public.event_detail
(
    event_id UUID NOT NULL REFERENCES event (event_id) ON DELETE CASCADE
    , key TEXT NOT NULL
    , value TEXT NOT NULL CHECK (LENGTH(value) BETWEEN 1 AND 500)
    , updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , PRIMARY KEY (event_id, key)
);
-- Not readable directly: fn_event_details applies the spot rule to fields that give away a location.
ALTER TABLE public.event_detail ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.fn_set_event_details
(
    p_event UUID
    , p_details JSONB
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_me      UUID := fn_require_me();
    v_type    SMALLINT;
    v_key     TEXT;
    v_value   TEXT;
    v_field   event_type_detail;
    v_missing TEXT;
BEGIN
    IF NOT fn_can_manage_event(p_event, v_me) THEN
        RAISE EXCEPTION 'Only hosts can change the event' USING ERRCODE = '42501';
    END IF;
    IF JSONB_TYPEOF(COALESCE ( p_details, CAST ( '{}' AS JSONB ) )) <> 'object' THEN
        RAISE EXCEPTION 'Details come as an object of field: value';
    END IF;
    SELECT event.event_type_id
    INTO v_type
    FROM event
    WHERE event.event_id = p_event;

    -- The details are sent whole: anything not sent (or not asked for by this kind of event) goes.
    DELETE FROM event_detail
    WHERE event_detail.event_id = p_event;

    FOR v_key, v_value IN
        SELECT
            entry.key
            , NULLIF ( BTRIM(entry.value), '' )
        FROM JSONB_EACH_TEXT(COALESCE ( p_details, CAST ( '{}' AS JSONB ) )) entry
    LOOP
        CONTINUE WHEN v_value IS NULL;
        SELECT *
        INTO v_field
        FROM event_type_detail
        WHERE
            event_type_detail.event_type_id = v_type
            AND event_type_detail.key = v_key;
        IF NOT FOUND THEN
            RAISE EXCEPTION '"%" isn''t a detail for this kind of event', v_key;
        END IF;
        IF v_field.kind = 'url'
            AND v_value !~* '^https?://[^\s]+$'
        THEN
            RAISE EXCEPTION '% has to be a link starting with https://', v_field.label;
        END IF;
        IF v_field.kind = 'money' THEN
            v_value := REPLACE(LTRIM(v_value, '$'), ',', '');
            IF v_value !~ '^[0-9]{1,6}(\.[0-9]{1,2})?$' THEN
                RAISE EXCEPTION '% has to be an amount in dollars, like 20 or 12.50', v_field.label;
            END IF;
        END IF;
        IF
        (
            v_field.kind = 'url'
            AND LENGTH(v_value) > 500
        )
        OR
        (
            v_field.kind <> 'url'
            AND LENGTH(v_value) > 300
        )
        THEN
            RAISE EXCEPTION '% is too long', v_field.label;
        END IF;
        INSERT INTO event_detail
        (
            event_id
            , key
            , value
        )
        VALUES
        (
            p_event
            , v_key
            , v_value
        );
    END LOOP;

    SELECT STRING_AGG(event_type_detail.label, ', ' ORDER BY event_type_detail.sort_order)
    INTO v_missing
    FROM event_type_detail
    WHERE
        event_type_detail.event_type_id = v_type
        AND event_type_detail.is_required
        AND NOT EXISTS
        (
            SELECT 1
            FROM event_detail
            WHERE
                event_detail.event_id = p_event
                AND event_detail.key = event_type_detail.key
        );
    IF v_missing IS NOT NULL THEN
        RAISE EXCEPTION 'Fill in: %', v_missing;
    END IF;
END $$;

CREATE OR REPLACE FUNCTION public.fn_event_details
(
    p_event UUID
)
RETURNS TABLE
(
    key TEXT
    , label TEXT
    , kind TEXT
    , value TEXT
    , sort_order SMALLINT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        event_type_detail.key
        , event_type_detail.label
        , event_type_detail.kind
        , event_detail.value
        , event_type_detail.sort_order
    FROM
        event
        INNER JOIN event_type_detail ON event_type_detail.event_type_id = event.event_type_id
        INNER JOIN event_detail ON event_detail.event_id = event.event_id
            AND event_detail.key = event_type_detail.key
    WHERE
        event.event_id = p_event
        AND fn_can_see_event(p_event, fn_me())
        AND
        (
            NOT event_type_detail.follows_spot
            OR fn_can_see_location(p_event, fn_me())
        )
    ORDER BY
        event_type_detail.sort_order;
$$;

REVOKE EXECUTE ON FUNCTION public.fn_set_event_details(UUID, JSONB) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_event_details(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_set_event_details(UUID, JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_event_details(UUID) TO authenticated;
