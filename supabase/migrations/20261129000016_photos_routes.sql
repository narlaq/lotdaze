-- =============================================================================
-- 016_photos_routes.sql
--
-- PHOTOS (docs/media.md, option A — decided 2026-11-29):
--   * Images only, stored in Supabase Storage. Profile picture + ONE photo per bike.
--   * Videos are links only for now (Proper BoltStack proofs already take evidence_url).
--   * Photos are resized + re-encoded on the phone before upload, which strips GPS/EXIF.
--   * We store the storage *path* (not a URL) so hosting can move later:
--       rider.avatar_url  → path in bucket `avatars`  e.g. '<rider_id>/<uuid>.webp'
--       bike.photo_url    → path in bucket `garage`   e.g. '<rider_id>/<uuid>.webp'
--   * `avatars` is a public bucket (everyone signed in sees your handle + picture anyway; paths are
--     unguessable). `garage` is private: a photo is readable only by people your profile circle
--     lets see your garage, through short-lived signed links.
--   * Riders can only upload into their own folder (<rider_id>/...).
--
-- ROUTES (docs/routes.md, step 1 — decided 2026-11-29):
--   * A host imports a route (GPX / GeoJSON / KML converted on the phone) for a ride.
--   * Stored as GeoJSON geometry in event_route. It follows THE SAME RULE AS THE SPOT
--     (fn_can_see_location): a loop starts at the meet spot, so whoever sees the route sees the spot.
--   * Riders view it on a map and download a GPX for their own nav app. No routing engine here.
-- =============================================================================
SET search_path = public, private, extensions;

-- -----------------------------------------------------------------------------
-- Buckets
-- -----------------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types) VALUES
    ('avatars', 'avatars', true,  2 * 1024 * 1024, ARRAY['image/webp', 'image/jpeg']),
    ('garage',  'garage',  false, 5 * 1024 * 1024, ARRAY['image/webp', 'image/jpeg'])
ON CONFLICT (id) DO UPDATE SET public = EXCLUDED.public, file_size_limit = EXCLUDED.file_size_limit,
                               allowed_mime_types = EXCLUDED.allowed_mime_types;

-- A path must be '<owner rider_id>/<uuid>.webp|jpg'.
CREATE OR REPLACE FUNCTION private.fn_is_own_photo_path(p_path text, p_rider uuid)
RETURNS boolean LANGUAGE sql IMMUTABLE AS $$
    SELECT p_path ~ ('^' || p_rider::text || '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(webp|jpg)$')
$$;

-- Who may see a garage photo: the owner, or anyone their profile circle allows.
CREATE OR REPLACE FUNCTION private.fn_can_see_garage_photo(p_path text, p_viewer uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, private AS $$
    SELECT EXISTS (
        SELECT 1 FROM bike b
        WHERE b.photo_url = p_path
          AND (b.rider_id = p_viewer
               OR fn_circle_ok(p_viewer, b.rider_id, (fn_privacy(b.rider_id)).profile_circle)))
$$;
REVOKE EXECUTE ON FUNCTION private.fn_is_own_photo_path(text, uuid), private.fn_can_see_garage_photo(text, uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION private.fn_is_own_photo_path(text, uuid), private.fn_can_see_garage_photo(text, uuid) TO authenticated;

-- -----------------------------------------------------------------------------
-- Storage policies (storage.objects). Uploads: only into your own folder. Reads: see above.
-- -----------------------------------------------------------------------------
CREATE POLICY lotdaze_photos_insert ON storage.objects FOR INSERT TO authenticated
    WITH CHECK (bucket_id IN ('avatars', 'garage') AND (storage.foldername(name))[1] = private.fn_me()::text);
CREATE POLICY lotdaze_photos_update ON storage.objects FOR UPDATE TO authenticated
    USING      (bucket_id IN ('avatars', 'garage') AND (storage.foldername(name))[1] = private.fn_me()::text)
    WITH CHECK (bucket_id IN ('avatars', 'garage') AND (storage.foldername(name))[1] = private.fn_me()::text);
CREATE POLICY lotdaze_photos_delete ON storage.objects FOR DELETE TO authenticated
    USING (bucket_id IN ('avatars', 'garage') AND (storage.foldername(name))[1] = private.fn_me()::text);
CREATE POLICY lotdaze_photos_read ON storage.objects FOR SELECT TO authenticated
    USING ((bucket_id IN ('avatars', 'garage') AND (storage.foldername(name))[1] = private.fn_me()::text)
        OR (bucket_id = 'garage' AND private.fn_can_see_garage_photo(name, private.fn_me())));

-- The columns can only point at your own uploads (so nobody can "borrow" someone else's photo path).
CREATE OR REPLACE FUNCTION private.fn_tr_photo_path()
RETURNS trigger LANGUAGE plpgsql SET search_path = public, private AS $$
DECLARE
    v_path text := CASE TG_TABLE_NAME WHEN 'rider' THEN to_jsonb(NEW) ->> 'avatar_url' ELSE to_jsonb(NEW) ->> 'photo_url' END;
BEGIN
    IF v_path IS NOT NULL AND NOT fn_is_own_photo_path(v_path, NEW.rider_id) THEN
        RAISE EXCEPTION 'Photo must be one of your own uploads' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER tr_rider_avatar_path BEFORE INSERT OR UPDATE OF avatar_url ON rider
    FOR EACH ROW EXECUTE FUNCTION private.fn_tr_photo_path();
CREATE TRIGGER tr_bike_photo_path BEFORE INSERT OR UPDATE OF photo_url ON bike
    FOR EACH ROW EXECUTE FUNCTION private.fn_tr_photo_path();

COMMENT ON COLUMN rider.avatar_url IS 'Path in Storage bucket `avatars` (<rider_id>/<uuid>.webp), not a URL. 016.';
COMMENT ON COLUMN bike.photo_url   IS 'Path in Storage bucket `garage` (<rider_id>/<uuid>.webp), not a URL. One photo per bike. 016.';

-- -----------------------------------------------------------------------------
-- Routes
-- -----------------------------------------------------------------------------
CREATE TABLE event_route (
    event_id     uuid PRIMARY KEY REFERENCES event ON DELETE CASCADE,
    geometry     jsonb NOT NULL,            -- GeoJSON LineString or MultiLineString, [lon, lat] pairs
    distance_m   integer NOT NULL,
    point_count  integer NOT NULL,
    name         text CHECK (length(name) <= 120),
    source       text CHECK (length(source) <= 60),   -- 'gpx', 'geojson', 'kml' — what was imported
    created_by   uuid NOT NULL REFERENCES rider,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER tr_event_route_touch BEFORE UPDATE ON event_route
    FOR EACH ROW EXECUTE FUNCTION private.fn_touch_updated_at();
CREATE TRIGGER tr_event_route_audit AFTER INSERT OR UPDATE OR DELETE ON event_route
    FOR EACH ROW EXECUTE FUNCTION private.fn_audit_row('event_id');

ALTER TABLE event_route ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_event_route_read ON event_route FOR SELECT TO authenticated
    USING (fn_can_see_location(event_id, fn_me()));          -- same rule as the spot
GRANT SELECT ON event_route TO authenticated;                -- writes only through the functions below

-- Set (or replace) the route. Checks the shape, counts points, works out the distance.
CREATE OR REPLACE FUNCTION public.fn_set_event_route(p_event uuid, p_geometry jsonb, p_name text DEFAULT NULL, p_source text DEFAULT NULL)
RETURNS event_route
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, private AS $$
DECLARE
    me      uuid := fn_require_me();
    e       event;
    v_lines jsonb;
    v_pts   integer;
    v_bad   integer;
    v_dist  double precision;
    had     boolean;
    r       event_route;
BEGIN
    SELECT * INTO e FROM event WHERE event_id = p_event;
    IF NOT FOUND OR NOT fn_can_manage_event(p_event, me) THEN RAISE EXCEPTION 'Event not found'; END IF;
    IF e.status IN ('canceled', 'completed') OR COALESCE(e.ends_at, e.starts_at + interval '12 hours') < now() THEN
        RAISE EXCEPTION 'This event can''t be changed any more';
    END IF;

    -- Normalize to a list of lines.
    v_lines := CASE p_geometry ->> 'type'
        WHEN 'LineString'      THEN jsonb_build_array(p_geometry -> 'coordinates')
        WHEN 'MultiLineString' THEN p_geometry -> 'coordinates'
    END;
    IF v_lines IS NULL OR jsonb_typeof(v_lines) <> 'array' THEN
        RAISE EXCEPTION 'A route must be a line (GeoJSON LineString or MultiLineString)';
    END IF;

    SELECT count(*),
           count(*) FILTER (WHERE jsonb_typeof(pt) <> 'array' OR jsonb_array_length(pt) < 2
                              OR jsonb_typeof(pt -> 0) <> 'number' OR jsonb_typeof(pt -> 1) <> 'number'
                              OR abs((pt ->> 0)::numeric) > 180 OR abs((pt ->> 1)::numeric) > 90)
    INTO v_pts, v_bad
    FROM jsonb_array_elements(v_lines) line, jsonb_array_elements(line) pt;
    IF v_bad > 0 THEN RAISE EXCEPTION 'The route has points that aren''t valid coordinates'; END IF;
    IF v_pts < 2 THEN RAISE EXCEPTION 'A route needs at least 2 points'; END IF;
    IF v_pts > 5000 THEN RAISE EXCEPTION 'Route is too detailed (% points, max 5000)', v_pts; END IF;

    -- Distance: sum of each hop, line by line.
    SELECT COALESCE(sum(fn_miles(lat0, lon0, lat1, lon1)), 0) * 1609.344 INTO v_dist
    FROM (
        SELECT (pt ->> 1)::numeric AS lat1, (pt ->> 0)::numeric AS lon1,
               lag((pt ->> 1)::numeric) OVER w AS lat0, lag((pt ->> 0)::numeric) OVER w AS lon0
        FROM jsonb_array_elements(v_lines) WITH ORDINALITY l(line, li),
             jsonb_array_elements(l.line) WITH ORDINALITY p(pt, pi)
        WINDOW w AS (PARTITION BY li ORDER BY pi)
    ) hops
    WHERE lat0 IS NOT NULL;

    had := EXISTS (SELECT 1 FROM event_route WHERE event_id = p_event);
    INSERT INTO event_route (event_id, geometry, distance_m, point_count, name, source, created_by)
    VALUES (p_event,
            CASE WHEN jsonb_array_length(v_lines) = 1
                 THEN jsonb_build_object('type', 'LineString', 'coordinates', v_lines -> 0)
                 ELSE jsonb_build_object('type', 'MultiLineString', 'coordinates', v_lines) END,
            round(v_dist)::integer, v_pts, NULLIF(trim(p_name), ''), NULLIF(trim(p_source), ''), me)
    ON CONFLICT (event_id) DO UPDATE SET
        geometry = EXCLUDED.geometry, distance_m = EXCLUDED.distance_m, point_count = EXCLUDED.point_count,
        name = EXCLUDED.name, source = EXCLUDED.source, created_by = EXCLUDED.created_by
    RETURNING * INTO r;

    IF e.status <> 'draft' THEN
        INSERT INTO event_update (event_id, posted_by, update_kind, body)
        VALUES (p_event, me, 'info', CASE WHEN had THEN 'The host changed the route.' ELSE 'The host added a route.' END);
    END IF;
    RETURN r;
END $$;

CREATE OR REPLACE FUNCTION public.fn_remove_event_route(p_event uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, private AS $$
DECLARE me uuid := fn_require_me();
BEGIN
    IF NOT fn_can_manage_event(p_event, me) THEN RAISE EXCEPTION 'Event not found'; END IF;
    DELETE FROM event_route WHERE event_id = p_event;
END $$;

REVOKE EXECUTE ON FUNCTION public.fn_set_event_route(uuid, jsonb, text, text), public.fn_remove_event_route(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.fn_set_event_route(uuid, jsonb, text, text), public.fn_remove_event_route(uuid) TO authenticated;
