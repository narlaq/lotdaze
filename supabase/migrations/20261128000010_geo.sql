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

CREATE TABLE "public"."place"
(
    "place_id"      INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY
    , "name"        TEXT NOT NULL
    , "state"       CHAR(2) NOT NULL CHECK ("state" ~ '^[A-Z]{2}$')
    , "latitude"    NUMERIC(9, 4) NOT NULL CHECK ("latitude"  BETWEEN -90  AND 90)
    , "longitude"   NUMERIC(9, 4) NOT NULL CHECK ("longitude" BETWEEN -180 AND 180)
);
CREATE INDEX "ix_place_name_trgm" ON "public"."place" USING GIN ("name" gin_trgm_ops);
CREATE INDEX "ix_place_name_lower" ON "public"."place" (LOWER("name") text_pattern_ops);
CREATE INDEX "ix_place_latlng" ON "public"."place" ("latitude", "longitude");

ALTER TABLE "public"."place" ENABLE ROW LEVEL SECURITY;
CREATE POLICY "p_place_read" ON "public"."place" FOR SELECT TO "authenticated" USING (TRUE);
REVOKE INSERT, UPDATE, DELETE ON "public"."place" FROM "anon", "authenticated";

-- Great-circle distance in miles.
CREATE OR REPLACE FUNCTION "public"."fn_miles"
(
    lat1 NUMERIC
    , lng1 NUMERIC
    , lat2 NUMERIC
    , lng2 NUMERIC
)
RETURNS DOUBLE PRECISION
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
AS $$
    SELECT 3958.8 * 2 * ASIN(SQRT(
        POWER(SIN(RADIANS(CAST ( lat2 - lat1 AS FLOAT8 )) / 2), 2)
        + COS(RADIANS(CAST ( lat1 AS FLOAT8 ))) * COS(RADIANS(CAST ( lat2 AS FLOAT8 )))
        * POWER(SIN(RADIANS(CAST ( lng2 - lng1 AS FLOAT8 )) / 2), 2)));
$$;

-- City picker: "kal" -> Kalamazoo, MI first. Prefix matches rank above fuzzy ones.
CREATE OR REPLACE FUNCTION "public"."fn_search_places"
(
    p_query TEXT
    , p_state TEXT DEFAULT NULL
    , p_limit INT DEFAULT 10
)
RETURNS TABLE
(
    "place_id" INTEGER
    , "name" TEXT
    , "state" CHAR(2)
    , "label" TEXT
)
LANGUAGE sql
STABLE
SET search_path = public, extensions   -- Supabase may keep pg_trgm in "extensions"
AS $$
    SELECT
        "place"."place_id"
        , "place"."name"
        , "place"."state"
        , "place"."name" || ', ' || "place"."state"
    FROM "place"
    WHERE
        LENGTH(BTRIM(p_query)) >= 2
        AND
        (
            p_state IS NULL
            OR "place"."state" = UPPER(p_state)
        )
        AND
        (
            LOWER("place"."name") LIKE LOWER(BTRIM(p_query)) || '%'
            OR "place"."name" % BTRIM(p_query)
        )
    ORDER BY
        (LOWER("place"."name") LIKE LOWER(BTRIM(p_query)) || '%') DESC
        , SIMILARITY("place"."name", BTRIM(p_query)) DESC
        , LENGTH("place"."name")
        , "place"."name"
    LIMIT LEAST(GREATEST(p_limit, 1), 25);
$$;

-- -----------------------------------------------------------------------------
-- Rider home city + event area point
-- -----------------------------------------------------------------------------
ALTER TABLE "public"."rider" ADD COLUMN "home_place_id" INTEGER REFERENCES "public"."place";
GRANT UPDATE ("home_place_id") ON "public"."rider" TO "authenticated";            -- own row only (p_rider_update_own)

ALTER TABLE "public"."event" ADD COLUMN "area_place_id" INTEGER REFERENCES "public"."place";
GRANT UPDATE ("area_place_id") ON "public"."event" TO "authenticated";            -- hosts only (p_event_update)
CREATE INDEX "ix_event_area_place" ON "public"."event" ("area_place_id") WHERE "area_place_id" IS NOT NULL;

-- New events default their area to the creator's home city (hosts can change it).
CREATE OR REPLACE FUNCTION "public"."fn_tr_event_default_area"()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF NEW."area_place_id" IS NULL THEN
        SELECT "home_place_id"
        INTO NEW."area_place_id"
        FROM "rider"
        WHERE "rider_id" = NEW."created_by";
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER "tr_event_default_area" BEFORE INSERT ON "public"."event"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_tr_event_default_area"();

-- -----------------------------------------------------------------------------
-- Search. SECURITY INVOKER: the caller's own access rules decide which events
-- come back (friends-only, crew-only, blocks, hidden spots all still apply).
-- `card` is the event's vw_event_card row — exact location fields stay NULL
-- until the caller is allowed to see the spot.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION "public"."fn_events_near"
(
    p_lat NUMERIC
    , p_lng NUMERIC
    , p_miles INTEGER DEFAULT 25
)
RETURNS TABLE
(
    "event_id" UUID
    , "distance_miles" INTEGER
    , "area_label" TEXT
    , "card" JSONB
)
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
    v_lat   NUMERIC := ROUND(p_lat, 2);                  -- ~1 km: never finer than this
    v_lng   NUMERIC := ROUND(p_lng, 2);
    v_miles INTEGER := LEAST(GREATEST(COALESCE ( p_miles, 25 ), 1), 500);
    v_dlat  NUMERIC;
    v_dlng  NUMERIC;
BEGIN
    IF v_lat IS NULL
        OR v_lng IS NULL
        OR v_lat NOT BETWEEN -90 AND 90
        OR v_lng NOT BETWEEN -180 AND 180
    THEN
        RAISE EXCEPTION 'Invalid location';
    END IF;
    v_dlat := v_miles / 69.0;
    v_dlng := v_miles / GREATEST(69.0 * COS(RADIANS(CAST ( v_lat AS FLOAT8 ))), 1);
    RETURN QUERY
    SELECT
        "vw_upcoming_events"."event_id"
        , GREATEST(CAST ( ROUND("fn_miles"(v_lat, v_lng, "place"."latitude", "place"."longitude")) AS INTEGER ), 1)
        , "place"."name" || ', ' || "place"."state"
        , TO_JSONB("vw_upcoming_events")
    FROM
        "vw_upcoming_events"
        INNER JOIN "event" ON "event"."event_id" = "vw_upcoming_events"."event_id"
        INNER JOIN "place" ON "place"."place_id" = "event"."area_place_id"
    WHERE
        "place"."latitude" BETWEEN v_lat - v_dlat AND v_lat + v_dlat          -- index-friendly box first
        AND "place"."longitude" BETWEEN v_lng - v_dlng AND v_lng + v_dlng
        AND "fn_miles"(v_lat, v_lng, "place"."latitude", "place"."longitude") <= v_miles      -- then the true circle
    ORDER BY
        "vw_upcoming_events"."starts_at"
        , 2;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_events_near_place"
(
    p_place_id INTEGER
    , p_miles INTEGER DEFAULT 25
)
RETURNS TABLE
(
    "event_id" UUID
    , "distance_miles" INTEGER
    , "area_label" TEXT
    , "card" JSONB
)
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
    pl "place";
BEGIN
    SELECT *
    INTO pl
    FROM "place"
    WHERE "place_id" = p_place_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown place';
    END IF;
    RETURN QUERY
    SELECT *
    FROM "fn_events_near"(pl."latitude", pl."longitude", p_miles);
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_events_near_home"
(
    p_miles INTEGER DEFAULT 25
)
RETURNS TABLE
(
    "event_id" UUID
    , "distance_miles" INTEGER
    , "area_label" TEXT
    , "card" JSONB
)
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
    v_home INTEGER;
BEGIN
    SELECT "home_place_id"
    INTO v_home
    FROM "rider"
    WHERE "rider_id" = "fn_me"();
    IF v_home IS NULL THEN
        RAISE EXCEPTION 'Set your home city first' USING HINT = 'home_city_required';
    END IF;
    RETURN QUERY
    SELECT *
    FROM "fn_events_near_place"(v_home, p_miles);
END $$;

-- Calls with no login get nothing from these (vw_upcoming_events is empty for anon).
REVOKE EXECUTE ON FUNCTION
    "public"."fn_events_near"(NUMERIC, NUMERIC, INTEGER)
    , "public"."fn_events_near_place"(INTEGER, INTEGER)
    , "public"."fn_events_near_home"(INTEGER)
FROM "anon";
