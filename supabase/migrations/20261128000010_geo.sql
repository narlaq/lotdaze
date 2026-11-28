-- =============================================================================
-- 010_geo.sql
-- "Events near …" without ever exposing where the spot actually is.
--
-- * place: US cities/towns (seeded in 011). Used for home city, event area,
--   and "search near another city" (way-out-of-town rides).
-- * Every event gets an AREA POINT = the center of its town (event.area_place_id),
--   never the lot. Distances are measured to that point and returned in whole
--   miles, so results can't be used to work out a hidden spot.
-- * Three ways to search, same function underneath:
--     fn_events_near_home(miles)        — rider's saved home city
--     fn_events_near_place(place, miles)— any city they pick
--     fn_events_near(lat, lng, miles)   — device location; the app rounds it on
--       the phone first, and this function rounds again (2 decimals ≈ 1 km).
--       It is used for that one search and never stored.
-- * Plain SQL math (haversine) + a bounding-box index: no PostGIS needed at this
--   scale, nothing to install, runs the same in CI and on Supabase.
-- =============================================================================

CREATE TABLE place (
    place_id   integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name       text NOT NULL,
    state      char(2) NOT NULL CHECK (state ~ '^[A-Z]{2}$'),
    latitude   numeric(9,4) NOT NULL CHECK (latitude  BETWEEN -90  AND 90),
    longitude  numeric(9,4) NOT NULL CHECK (longitude BETWEEN -180 AND 180)
);
CREATE INDEX ix_place_name_trgm ON place USING gin (name gin_trgm_ops);
CREATE INDEX ix_place_name_lower ON place (lower(name) text_pattern_ops);
CREATE INDEX ix_place_latlng ON place (latitude, longitude);

ALTER TABLE place ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_place_read ON place FOR SELECT TO authenticated USING (true);
REVOKE INSERT, UPDATE, DELETE ON place FROM anon, authenticated;

-- Great-circle distance in miles.
CREATE OR REPLACE FUNCTION fn_miles(lat1 numeric, lng1 numeric, lat2 numeric, lng2 numeric)
RETURNS double precision LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
    SELECT 3958.8 * 2 * asin(sqrt(
        power(sin(radians((lat2 - lat1)::float8) / 2), 2) +
        cos(radians(lat1::float8)) * cos(radians(lat2::float8)) *
        power(sin(radians((lng2 - lng1)::float8) / 2), 2)))
$$;

-- City picker: "kal" -> Kalamazoo, MI first. Prefix matches rank above fuzzy ones.
CREATE OR REPLACE FUNCTION fn_search_places(p_query text, p_state text DEFAULT NULL, p_limit int DEFAULT 10)
RETURNS TABLE (place_id integer, name text, state char(2), label text)
LANGUAGE sql STABLE SET search_path = public, extensions AS $$   -- Supabase may keep pg_trgm in "extensions"
    SELECT p.place_id, p.name, p.state, p.name || ', ' || p.state
    FROM place p
    WHERE length(btrim(p_query)) >= 2
      AND (p_state IS NULL OR p.state = upper(p_state))
      AND (lower(p.name) LIKE lower(btrim(p_query)) || '%' OR p.name % btrim(p_query))
    ORDER BY (lower(p.name) LIKE lower(btrim(p_query)) || '%') DESC,
             similarity(p.name, btrim(p_query)) DESC,
             length(p.name), p.name
    LIMIT LEAST(GREATEST(p_limit, 1), 25)
$$;

-- -----------------------------------------------------------------------------
-- Rider home city + event area point
-- -----------------------------------------------------------------------------
ALTER TABLE rider ADD COLUMN home_place_id integer REFERENCES place;
GRANT UPDATE (home_place_id) ON rider TO authenticated;            -- own row only (p_rider_update_own)

ALTER TABLE event ADD COLUMN area_place_id integer REFERENCES place;
GRANT UPDATE (area_place_id) ON event TO authenticated;            -- hosts only (p_event_update)
CREATE INDEX ix_event_area_place ON event (area_place_id) WHERE area_place_id IS NOT NULL;

-- New events default their area to the creator's home city (hosts can change it).
CREATE OR REPLACE FUNCTION fn_tr_event_default_area()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
    IF NEW.area_place_id IS NULL THEN
        SELECT home_place_id INTO NEW.area_place_id FROM rider WHERE rider_id = NEW.created_by;
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER tr_event_default_area BEFORE INSERT ON event
    FOR EACH ROW EXECUTE FUNCTION fn_tr_event_default_area();

-- -----------------------------------------------------------------------------
-- Search. SECURITY INVOKER: the caller's own access rules decide which events
-- come back (friends-only, crew-only, blocks, hidden spots all still apply).
-- `card` is the event's vw_event_card row — exact location fields stay NULL
-- until the caller is allowed to see the spot.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_events_near(p_lat numeric, p_lng numeric, p_miles integer DEFAULT 25)
RETURNS TABLE (event_id uuid, distance_miles integer, area_label text, card jsonb)
LANGUAGE plpgsql STABLE SET search_path = public AS $$
DECLARE
    v_lat   numeric := round(p_lat, 2);                  -- ~1 km: never finer than this
    v_lng   numeric := round(p_lng, 2);
    v_miles integer := LEAST(GREATEST(COALESCE(p_miles, 25), 1), 500);
    v_dlat  numeric;
    v_dlng  numeric;
BEGIN
    IF v_lat IS NULL OR v_lng IS NULL OR v_lat NOT BETWEEN -90 AND 90 OR v_lng NOT BETWEEN -180 AND 180 THEN
        RAISE EXCEPTION 'Invalid location';
    END IF;
    v_dlat := v_miles / 69.0;
    v_dlng := v_miles / GREATEST(69.0 * cos(radians(v_lat::float8)), 1);
    RETURN QUERY
        SELECT u.event_id,
               GREATEST(round(fn_miles(v_lat, v_lng, p.latitude, p.longitude))::integer, 1),
               p.name || ', ' || p.state,
               to_jsonb(u)
        FROM vw_upcoming_events u
        JOIN event e ON e.event_id = u.event_id
        JOIN place p ON p.place_id = e.area_place_id
        WHERE p.latitude  BETWEEN v_lat - v_dlat AND v_lat + v_dlat          -- index-friendly box first
          AND p.longitude BETWEEN v_lng - v_dlng AND v_lng + v_dlng
          AND fn_miles(v_lat, v_lng, p.latitude, p.longitude) <= v_miles      -- then the true circle
        ORDER BY u.starts_at, 2;
END $$;

CREATE OR REPLACE FUNCTION fn_events_near_place(p_place_id integer, p_miles integer DEFAULT 25)
RETURNS TABLE (event_id uuid, distance_miles integer, area_label text, card jsonb)
LANGUAGE plpgsql STABLE SET search_path = public AS $$
DECLARE pl place;
BEGIN
    SELECT * INTO pl FROM place WHERE place_id = p_place_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Unknown place'; END IF;
    RETURN QUERY SELECT * FROM fn_events_near(pl.latitude, pl.longitude, p_miles);
END $$;

CREATE OR REPLACE FUNCTION fn_events_near_home(p_miles integer DEFAULT 25)
RETURNS TABLE (event_id uuid, distance_miles integer, area_label text, card jsonb)
LANGUAGE plpgsql STABLE SET search_path = public AS $$
DECLARE v_home integer;
BEGIN
    SELECT home_place_id INTO v_home FROM rider WHERE rider_id = fn_me();
    IF v_home IS NULL THEN
        RAISE EXCEPTION 'Set your home city first' USING HINT = 'home_city_required';
    END IF;
    RETURN QUERY SELECT * FROM fn_events_near_place(v_home, p_miles);
END $$;

-- Calls with no login get nothing from these (vw_upcoming_events is empty for anon).
REVOKE EXECUTE ON FUNCTION fn_events_near(numeric, numeric, integer),
                           fn_events_near_place(integer, integer),
                           fn_events_near_home(integer) FROM anon;
