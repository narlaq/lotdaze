-- =============================================================================
-- 015_people.sql — friends, circles, and who can see whom.
--
-- Decisions (docs/connections.md, answered 2026-11-29):
--   * Three circles: friends / rode with / everyone. "Rode with" = share an active crew, or both
--     went to the same event that has already happened (last 12 months).
--   * Defaults: profile details + home city + DMs → rode with; search → off (opt in);
--     guest lists → friends (+ the host); crew rosters → members only.
--   * Scanning a rider's QR code = instant friends (you chose to show it).
--   * Fix: any signed-in rider could read the whole rider and bike tables. Now a rider row is
--     visible only to people with a reason to see it, and the personal columns (bio, home city,
--     Instagram…) are only readable through views that apply the owner's circles.
-- =============================================================================

-- Helpers live in `private` (013); policies below refer to them by name.
SET search_path = public, private, extensions;

CREATE TYPE privacy_circle        AS ENUM ('everyone', 'rode_with', 'friends');
CREATE TYPE guest_list_visibility AS ENUM ('everyone', 'friends', 'host');

-- -----------------------------------------------------------------------------
-- 1. Privacy settings: one row per rider, created with the profile.
-- -----------------------------------------------------------------------------
CREATE TABLE rider_privacy (
    rider_id        uuid PRIMARY KEY REFERENCES rider ON DELETE CASCADE,
    findable        boolean NOT NULL DEFAULT false,                 -- shows up in rider search
    profile_circle  privacy_circle NOT NULL DEFAULT 'rode_with',    -- bio, garage, riding styles, Instagram
    home_circle     privacy_circle NOT NULL DEFAULT 'rode_with',    -- home city
    dm_circle       privacy_circle NOT NULL DEFAULT 'rode_with',    -- who can start a DM (non-friends = request)
    guest_list      guest_list_visibility NOT NULL DEFAULT 'friends', -- who sees me on "who's going"
    updated_at      timestamptz NOT NULL DEFAULT now()
);
COMMENT ON COLUMN rider.is_discoverable IS 'Superseded by rider_privacy.findable (015). Not used.';
CREATE TRIGGER tr_rider_privacy_touch BEFORE UPDATE ON rider_privacy
    FOR EACH ROW EXECUTE FUNCTION private.fn_touch_updated_at();
CREATE TRIGGER tr_rider_privacy_audit AFTER INSERT OR UPDATE OR DELETE ON rider_privacy
    FOR EACH ROW EXECUTE FUNCTION private.fn_audit_row('rider_id');

INSERT INTO rider_privacy (rider_id) SELECT rider_id FROM rider ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION private.fn_tr_rider_privacy_row()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, private AS $$
BEGIN
    INSERT INTO rider_privacy (rider_id) VALUES (NEW.rider_id) ON CONFLICT DO NOTHING;
    RETURN NEW;
END $$;
CREATE TRIGGER tr_rider_privacy_row AFTER INSERT ON rider
    FOR EACH ROW EXECUTE FUNCTION private.fn_tr_rider_privacy_row();

ALTER TABLE rider_privacy ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_rider_privacy_own ON rider_privacy FOR ALL TO authenticated
    USING (rider_id = private.fn_me()) WITH CHECK (rider_id = private.fn_me());
GRANT SELECT ON rider_privacy TO authenticated;
GRANT UPDATE (findable, profile_circle, home_circle, dm_circle, guest_list) ON rider_privacy TO authenticated;

-- -----------------------------------------------------------------------------
-- 2. The circle rules (private helpers, used by policies, views and functions).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.fn_privacy(p_rider uuid)
RETURNS rider_privacy LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, private AS $$
    SELECT COALESCE(
        (SELECT p FROM rider_privacy p WHERE p.rider_id = p_rider),
        ROW(p_rider, false, 'rode_with', 'rode_with', 'rode_with', 'friends', now())::rider_privacy)
$$;

-- Rode with: an active crew in common, or both went to the same finished event in the last year.
CREATE OR REPLACE FUNCTION private.fn_rode_with(p_a uuid, p_b uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, private AS $$
    SELECT p_a IS NOT NULL AND p_b IS NOT NULL AND p_a <> p_b AND (
        EXISTS (SELECT 1 FROM org_member m1 JOIN org_member m2 ON m2.org_id = m1.org_id
                WHERE m1.rider_id = p_a AND m2.rider_id = p_b AND m1.status = 'active' AND m2.status = 'active')
     OR EXISTS (
            WITH went AS (
                SELECT event_id, rider_id FROM event_rsvp WHERE response = 'going' AND rider_id IN (p_a, p_b)
                UNION
                SELECT event_id, rider_id FROM event_checkin WHERE rider_id IN (p_a, p_b))
            SELECT 1 FROM went wa JOIN went wb ON wb.event_id = wa.event_id
            JOIN event e ON e.event_id = wa.event_id
            WHERE wa.rider_id = p_a AND wb.rider_id = p_b
              AND e.status <> 'canceled'
              AND e.starts_at > now() - interval '365 days'
              AND COALESCE(e.ends_at, e.starts_at + interval '12 hours') < now()))
$$;

-- Does the owner's circle let the viewer in?
CREATE OR REPLACE FUNCTION private.fn_circle_ok(p_viewer uuid, p_owner uuid, p_circle privacy_circle)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, private AS $$
    SELECT CASE
        WHEN p_viewer IS NULL THEN false
        WHEN p_viewer = p_owner THEN true
        WHEN fn_is_blocked(p_viewer, p_owner) THEN false
        WHEN p_circle = 'everyone' THEN true
        WHEN p_circle = 'rode_with' THEN fn_are_friends(p_viewer, p_owner) OR fn_rode_with(p_viewer, p_owner)
        ELSE fn_are_friends(p_viewer, p_owner)
    END
$$;

-- Is this RSVP on the viewer's "who's going" list? Hosts always see their guests; guests choose the rest.
CREATE OR REPLACE FUNCTION private.fn_rsvp_visible(p_event uuid, p_rider uuid, p_viewer uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, private AS $$
    SELECT CASE
        WHEN p_viewer IS NULL THEN false
        WHEN p_rider = p_viewer THEN true
        WHEN fn_can_manage_event(p_event, p_viewer) THEN true
        WHEN NOT fn_can_see_event(p_event, p_viewer) OR fn_is_blocked(p_rider, p_viewer) THEN false
        WHEN fn_can_manage_event(p_event, p_rider) THEN true          -- the host is no secret
        ELSE CASE (fn_privacy(p_rider)).guest_list
                 WHEN 'everyone' THEN true
                 WHEN 'friends'  THEN fn_are_friends(p_rider, p_viewer)
                 ELSE false END
    END
$$;

ALTER TABLE org ADD COLUMN roster_public boolean NOT NULL DEFAULT false;
GRANT UPDATE (roster_public) ON org TO authenticated;      -- admins only, via p_org_update

CREATE OR REPLACE FUNCTION private.fn_org_roster_public(p_org uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, private AS $$
    SELECT COALESCE((SELECT is_listed AND roster_public FROM org WHERE org_id = p_org), false)
$$;

-- -----------------------------------------------------------------------------
-- 3. Crew rosters: members only, unless the crew opts in.
-- -----------------------------------------------------------------------------

DROP POLICY p_org_member_read ON org_member;
CREATE POLICY p_org_member_read ON org_member FOR SELECT TO authenticated
    USING (rider_id = fn_me()
        OR fn_is_org_admin(org_id, fn_me())
        OR (status = 'active' AND NOT fn_is_blocked(rider_id, fn_me()) AND (
                fn_org_role(org_id, fn_me()) IS NOT NULL
             OR fn_org_roster_public(org_id))));

-- -----------------------------------------------------------------------------
-- 4. Who can see a rider at all (handle + avatar). Everything personal is masked separately.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.fn_can_see_rider(p_target uuid, p_viewer uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, private AS $$
    SELECT CASE
        WHEN p_viewer IS NULL OR p_target IS NULL THEN false
        WHEN p_target = p_viewer THEN true
        WHEN fn_is_blocked(p_target, p_viewer) THEN false
        ELSE
            -- friends, requests either way
            EXISTS (SELECT 1 FROM connection c
                    WHERE c.rider_low_id = LEAST(p_target, p_viewer) AND c.rider_high_id = GREATEST(p_target, p_viewer))
            -- crew-mates / rode together
         OR fn_rode_with(p_target, p_viewer)
            -- in a conversation together
         OR EXISTS (SELECT 1 FROM conversation_member a JOIN conversation_member b USING (conversation_id)
                    WHERE a.rider_id = p_viewer AND b.rider_id = p_target)
            -- hosts an event I can see
         OR EXISTS (SELECT 1 FROM event e WHERE (e.host_rider_id = p_target OR e.created_by = p_target)
                                             AND fn_can_see_event(e.event_id, p_viewer))
            -- on a guest list I'm allowed to see
         OR EXISTS (SELECT 1 FROM event_rsvp r WHERE r.rider_id = p_target AND fn_rsvp_visible(r.event_id, p_target, p_viewer))
            -- invited to an event I run
         OR EXISTS (SELECT 1 FROM event_invite i WHERE i.invited_rider_id = p_target AND fn_can_manage_event(i.event_id, p_viewer))
            -- on a crew roster I can see, or asking to join a crew I run
         OR EXISTS (SELECT 1 FROM org_member m WHERE m.rider_id = p_target
                      AND ((m.status = 'active' AND fn_org_roster_public(m.org_id))
                           OR fn_is_org_admin(m.org_id, p_viewer)))
    END
$$;

REVOKE EXECUTE ON FUNCTION private.fn_privacy(uuid), private.fn_rode_with(uuid, uuid),
    private.fn_circle_ok(uuid, uuid, privacy_circle), private.fn_rsvp_visible(uuid, uuid, uuid),
    private.fn_org_roster_public(uuid), private.fn_can_see_rider(uuid, uuid),
    private.fn_tr_rider_privacy_row() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.fn_privacy(uuid), private.fn_rode_with(uuid, uuid),
    private.fn_circle_ok(uuid, uuid, privacy_circle), private.fn_rsvp_visible(uuid, uuid, uuid),
    private.fn_org_roster_public(uuid), private.fn_can_see_rider(uuid, uuid) TO authenticated;

-- Rider rows: only people with a reason. Columns: only the public card.
DROP POLICY p_rider_read ON rider;
CREATE POLICY p_rider_read ON rider FOR SELECT TO authenticated
    USING (auth_subject = auth.uid() OR (status = 'active' AND fn_can_see_rider(rider_id, fn_me())));
REVOKE SELECT ON rider FROM authenticated;
GRANT  SELECT (rider_id, handle, display_name, avatar_url, status) ON rider TO authenticated;

-- Garage follows the profile circle.
DROP POLICY p_bike_read ON bike;
CREATE POLICY p_bike_read ON bike FOR SELECT TO authenticated
    USING (rider_id = fn_me() OR fn_circle_ok(fn_me(), rider_id, (fn_privacy(rider_id)).profile_circle));

-- Guest lists follow each guest's choice. (Counts still include everyone — see fn_event_counts.)
DROP POLICY p_event_rsvp_read ON event_rsvp;
CREATE POLICY p_event_rsvp_read ON event_rsvp FOR SELECT TO authenticated
    USING (fn_rsvp_visible(event_id, rider_id, fn_me()));
DROP POLICY p_event_checkin_read ON event_checkin;
CREATE POLICY p_event_checkin_read ON event_checkin FOR SELECT TO authenticated
    USING (fn_rsvp_visible(event_id, rider_id, fn_me()));

-- Headcounts don't reveal who, so they count every RSVP.
CREATE OR REPLACE FUNCTION private.fn_event_counts(p_event uuid, OUT going bigint, OUT maybe bigint, OUT waitlist bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, private AS $$
    SELECT sum(1 + plus_ones) FILTER (WHERE response = 'going'),
           count(*)           FILTER (WHERE response = 'maybe'),
           count(*)           FILTER (WHERE response = 'waitlist')
    FROM event_rsvp WHERE event_id = p_event
$$;
REVOKE EXECUTE ON FUNCTION private.fn_event_counts(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION private.fn_event_counts(uuid) TO authenticated;

CREATE OR REPLACE VIEW vw_event_card WITH (security_invoker = true) AS
SELECT
    e.event_id, et.code AS event_type_code, et.name AS event_type, e.title, e.description, e.house_rules,
    e.general_area, e.starts_at, e.ends_at, e.status, e.visibility, e.capacity, e.cover_url,
    e.host_rider_id, hr.handle AS host_handle, e.host_org_id, ho.name AS host_org_name,
    e.location_reveal_at, (loc.event_id IS NOT NULL) AS location_visible,
    loc.place_name, loc.address, loc.latitude, loc.longitude, loc.meet_notes, loc.route_url,
    COALESCE(cnt.going, 0)    AS going_count,
    COALESCE(cnt.maybe, 0)    AS maybe_count,
    COALESCE(cnt.waitlist, 0) AS waitlist_count,
    mine.response             AS my_response,
    fn_can_manage_event(e.event_id, fn_me()) AS i_can_manage
FROM event e
JOIN event_type et     ON et.event_type_id = e.event_type_id
LEFT JOIN rider hr     ON hr.rider_id = e.host_rider_id
LEFT JOIN org ho       ON ho.org_id = e.host_org_id
LEFT JOIN event_location loc ON loc.event_id = e.event_id
LEFT JOIN LATERAL fn_event_counts(e.event_id) cnt ON true
LEFT JOIN event_rsvp mine ON mine.event_id = e.event_id AND mine.rider_id = fn_me();

-- -----------------------------------------------------------------------------
-- 5. Views that show personal columns. These run with the owner's rights (not the caller's),
--    so each one filters explicitly and masks by circle. Never add a definer view without both.
-- -----------------------------------------------------------------------------

-- Me, all columns, plus my privacy settings.
CREATE VIEW vw_me AS
SELECT r.rider_id, r.handle, r.display_name, r.bio, r.avatar_url, r.home_area, r.home_place_id,
       r.instagram, r.share_stats, r.status, r.created_at, r.age_attested_at, r.terms_version,
       p.findable, p.profile_circle, p.home_circle, p.dm_circle, p.guest_list
FROM rider r
LEFT JOIN rider_privacy p ON p.rider_id = r.rider_id
WHERE r.auth_subject = auth.uid();

-- Someone's profile, as I'm allowed to see it.
DROP VIEW vw_rider_profile;
CREATE VIEW vw_rider_profile AS
SELECT
    rd.rider_id, rd.handle, rd.display_name, rd.avatar_url,
    CASE WHEN show_profile THEN rd.bio END       AS bio,
    CASE WHEN show_home    THEN rd.home_area END AS home_area,
    CASE WHEN show_profile THEN rd.instagram END AS instagram,
    CASE WHEN show_profile THEN (SELECT array_agg(s.name ORDER BY s.name)
       FROM rider_riding_style rs JOIN riding_style s USING (riding_style_id)
      WHERE rs.rider_id = rd.rider_id) END AS riding_styles,
    CASE WHEN show_profile THEN (SELECT jsonb_agg(jsonb_build_object('bike_id', b.bike_id, 'make', b.make, 'model', b.model,
                                         'year', b.model_year, 'nickname', b.nickname,
                                         'photo_url', b.photo_url, 'is_primary', b.is_primary)
                      ORDER BY b.is_primary DESC, b.created_at)
       FROM bike b WHERE b.rider_id = rd.rider_id) END AS garage,
    private.fn_are_friends(rd.rider_id, private.fn_me()) AS is_friend,
    private.fn_rode_with(rd.rider_id, private.fn_me())   AS rode_with
FROM rider rd
CROSS JOIN LATERAL (SELECT
    private.fn_circle_ok(private.fn_me(), rd.rider_id, (private.fn_privacy(rd.rider_id)).profile_circle) AS show_profile,
    private.fn_circle_ok(private.fn_me(), rd.rider_id, (private.fn_privacy(rd.rider_id)).home_circle)    AS show_home) v
WHERE rd.status = 'active' AND private.fn_can_see_rider(rd.rider_id, private.fn_me());

-- My people: friends, requests both ways, and riders I blocked.
DROP VIEW vw_my_connections;
CREATE VIEW vw_my_connections AS
SELECT
    other.rider_id, other.handle, other.display_name, other.avatar_url,
    CASE WHEN c.status = 'accepted'
          AND private.fn_circle_ok(private.fn_me(), other.rider_id, (private.fn_privacy(other.rider_id)).home_circle)
         THEN other.home_area END AS home_area,
    c.status,
    CASE
        WHEN c.status = 'pending' AND c.requested_by = private.fn_me() THEN 'outgoing'
        WHEN c.status = 'pending'                                       THEN 'incoming'
        ELSE c.status::text
    END AS relation,
    c.requested_at, c.responded_at
FROM connection c
JOIN rider other
  ON other.rider_id = CASE WHEN c.rider_low_id = private.fn_me() THEN c.rider_high_id ELSE c.rider_low_id END
WHERE private.fn_me() IN (c.rider_low_id, c.rider_high_id)
  AND (c.status IN ('pending', 'accepted')
       OR (c.status = 'blocked' AND c.blocked_by = private.fn_me()));   -- you see who YOU blocked, not who blocked you

GRANT SELECT ON vw_me, vw_rider_profile, vw_my_connections TO authenticated;

-- -----------------------------------------------------------------------------
-- 6. Finding people.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.fn_relation(p_me uuid, p_other uuid)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, private AS $$
    SELECT CASE
        WHEN p_me = p_other THEN 'me'
        WHEN c.status = 'accepted' THEN 'friend'
        WHEN c.status = 'pending' AND c.requested_by = p_me THEN 'outgoing'
        WHEN c.status = 'pending' THEN 'incoming'
        ELSE 'none' END
    FROM (SELECT 1) one
    LEFT JOIN connection c ON c.rider_low_id = LEAST(p_me, p_other) AND c.rider_high_id = GREATEST(p_me, p_other)
$$;

-- Exact handle: always works (you already know who you're looking for). One row or none.
CREATE OR REPLACE FUNCTION public.fn_find_rider(p_handle text)
RETURNS TABLE (rider_id uuid, handle text, display_name text, avatar_url text, relation text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, private AS $$
    SELECT r.rider_id, r.handle::text, r.display_name, r.avatar_url, fn_relation(fn_require_me(), r.rider_id)
    FROM rider r
    WHERE r.handle = btrim(ltrim(p_handle, '@'))::citext
      AND r.status = 'active'
      AND NOT fn_is_blocked(r.rider_id, fn_require_me())
$$;

-- Search: only riders who opted in (findable). Prefix matches first, then fuzzy.
CREATE OR REPLACE FUNCTION public.fn_search_riders(p_query text, p_limit int DEFAULT 20)
RETURNS TABLE (rider_id uuid, handle text, display_name text, avatar_url text, relation text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, private, extensions AS $$
    WITH q AS (SELECT lower(btrim(ltrim(p_query, '@'))) AS s)
    SELECT r.rider_id, r.handle::text, r.display_name, r.avatar_url, fn_relation(fn_require_me(), r.rider_id)
    FROM rider r JOIN rider_privacy p ON p.rider_id = r.rider_id, q
    WHERE length(q.s) >= 2
      AND p.findable AND r.status = 'active'
      AND r.rider_id <> fn_require_me()
      AND NOT fn_is_blocked(r.rider_id, fn_require_me())
      AND (r.handle::text ILIKE q.s || '%' OR lower(COALESCE(r.display_name, '')) LIKE q.s || '%'
           OR similarity(r.handle::text, q.s) > 0.3)
    ORDER BY (r.handle::text ILIKE q.s || '%') DESC, similarity(r.handle::text, q.s) DESC, r.handle
    LIMIT LEAST(GREATEST(p_limit, 1), 50)
$$;

-- "You rode with…": people from your recent finished events you're not connected to yet.
-- Riders who chose "host only" for guest lists are left out.
CREATE OR REPLACE FUNCTION public.fn_rode_with_suggestions(p_days int DEFAULT 30)
RETURNS TABLE (rider_id uuid, handle text, display_name text, avatar_url text,
               event_id uuid, event_title text, last_rode timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, private AS $$
    WITH me AS (SELECT fn_require_me() AS id),
    went AS (
        SELECT event_id, rider_id FROM event_rsvp WHERE response = 'going'
        UNION SELECT event_id, rider_id FROM event_checkin),
    pairs AS (
        SELECT DISTINCT ON (o.rider_id) o.rider_id, e.event_id, e.title, e.starts_at
        FROM went mine JOIN me ON mine.rider_id = me.id
        JOIN went o ON o.event_id = mine.event_id AND o.rider_id <> me.id
        JOIN event e ON e.event_id = mine.event_id
        WHERE e.status <> 'canceled'
          AND COALESCE(e.ends_at, e.starts_at + interval '12 hours') < now()
          AND e.starts_at > now() - make_interval(days => LEAST(GREATEST(p_days, 1), 365))
        ORDER BY o.rider_id, e.starts_at DESC)
    SELECT r.rider_id, r.handle::text, r.display_name, r.avatar_url, p.event_id, p.title, p.starts_at
    FROM pairs p JOIN rider r ON r.rider_id = p.rider_id, me
    WHERE r.status = 'active'
      AND (fn_privacy(r.rider_id)).guest_list <> 'host'
      AND NOT EXISTS (SELECT 1 FROM connection c
                      WHERE c.rider_low_id = LEAST(me.id, r.rider_id) AND c.rider_high_id = GREATEST(me.id, r.rider_id))
    ORDER BY p.starts_at DESC, r.handle
    LIMIT 30
$$;

-- -----------------------------------------------------------------------------
-- 7. QR rider codes: show yours, they scan it, you're friends. Codes last 3 minutes,
--    so a screenshot can't be passed around. Many people can scan the same code.
-- -----------------------------------------------------------------------------
CREATE TABLE rider_code (
    code        text PRIMARY KEY,
    rider_id    uuid NOT NULL REFERENCES rider ON DELETE CASCADE,
    expires_at  timestamptz NOT NULL,
    created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ix_rider_code_rider ON rider_code (rider_id);
ALTER TABLE rider_code ENABLE ROW LEVEL SECURITY;      -- no policies: only the functions below touch it

CREATE OR REPLACE FUNCTION public.fn_my_rider_code()
RETURNS TABLE (code text, expires_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, private AS $$
DECLARE
    me uuid := fn_require_me();
    rc rider_code;
BEGIN
    DELETE FROM rider_code WHERE rider_code.expires_at < now() - interval '1 day';
    SELECT * INTO rc FROM rider_code WHERE rider_code.rider_id = me AND rider_code.expires_at > now() + interval '60 seconds'
    ORDER BY rider_code.expires_at DESC LIMIT 1;
    IF NOT FOUND THEN
        INSERT INTO rider_code (code, rider_id, expires_at)
        VALUES (replace(gen_random_uuid()::text, '-', ''), me, now() + interval '3 minutes')
        RETURNING * INTO rc;
    END IF;
    RETURN QUERY SELECT rc.code, rc.expires_at;
END $$;

-- Who is this code? (Shown before you tap Add.)
CREATE OR REPLACE FUNCTION public.fn_peek_rider_code(p_code text)
RETURNS TABLE (rider_id uuid, handle text, display_name text, avatar_url text, relation text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, private AS $$
    SELECT r.rider_id, r.handle::text, r.display_name, r.avatar_url, fn_relation(fn_require_me(), r.rider_id)
    FROM rider_code rc JOIN rider r ON r.rider_id = rc.rider_id
    WHERE rc.code = btrim(p_code) AND rc.expires_at > now()
      AND r.status = 'active' AND NOT fn_is_blocked(r.rider_id, fn_require_me())
$$;

CREATE OR REPLACE FUNCTION public.fn_redeem_rider_code(p_code text)
RETURNS connection
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, private AS $$
DECLARE
    me    uuid := fn_require_me();
    other uuid;
    c     connection;
BEGIN
    SELECT rc.rider_id INTO other FROM rider_code rc JOIN rider r ON r.rider_id = rc.rider_id
    WHERE rc.code = btrim(p_code) AND rc.expires_at > now() AND r.status = 'active';
    IF other IS NULL OR fn_is_blocked(me, other) THEN
        RAISE EXCEPTION 'That code has expired — ask them to show it again';
    END IF;
    IF other = me THEN RAISE EXCEPTION 'That''s your own code'; END IF;

    INSERT INTO connection (rider_low_id, rider_high_id, status, requested_by, responded_at)
    VALUES (LEAST(me, other), GREATEST(me, other), 'accepted', me, now())
    ON CONFLICT (rider_low_id, rider_high_id) DO UPDATE
        SET status = 'accepted', responded_at = now()
        WHERE connection.status IN ('pending', 'declined')
    RETURNING * INTO c;
    IF c IS NULL THEN
        SELECT * INTO c FROM connection WHERE rider_low_id = LEAST(me, other) AND rider_high_id = GREATEST(me, other);
    END IF;
    RETURN c;
END $$;

-- -----------------------------------------------------------------------------
-- 8. DMs respect the circle. Friends always; otherwise the rider's dm_circle decides who may
--    send a request at all.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_start_dm(p_other uuid)
RETURNS conversation
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, private AS $$
DECLARE
    me uuid := fn_require_me();
    c  conversation;
BEGIN
    IF p_other = me THEN RAISE EXCEPTION 'Cannot message yourself'; END IF;
    IF fn_is_blocked(me, p_other)
       OR NOT EXISTS (SELECT 1 FROM rider WHERE rider_id = p_other AND status = 'active') THEN
        RAISE EXCEPTION 'Rider not found';
    END IF;
    SELECT * INTO c FROM conversation
    WHERE kind = 'dm' AND dm_low_id = LEAST(me, p_other) AND dm_high_id = GREATEST(me, p_other);
    IF FOUND THEN
        IF c.dm_status <> 'active' AND fn_are_friends(me, p_other) THEN
            UPDATE conversation SET dm_status = 'active' WHERE conversation_id = c.conversation_id
            RETURNING * INTO c;
        END IF;
        RETURN c;
    END IF;

    IF NOT fn_circle_ok(me, p_other, (fn_privacy(p_other)).dm_circle) THEN
        RAISE EXCEPTION '%', CASE (fn_privacy(p_other)).dm_circle
            WHEN 'friends' THEN 'They only take messages from friends'
            ELSE 'They only take messages from riders they''ve ridden with' END
            USING ERRCODE = '42501';
    END IF;

    INSERT INTO conversation (kind, dm_low_id, dm_high_id, dm_status, requested_by)
    VALUES ('dm', LEAST(me, p_other), GREATEST(me, p_other),
            CASE WHEN fn_are_friends(me, p_other) THEN 'active' ELSE 'requested' END,
            me)
    RETURNING * INTO c;
    INSERT INTO conversation_member (conversation_id, rider_id) VALUES (c.conversation_id, me), (c.conversation_id, p_other);
    RETURN c;
END $$;

-- -----------------------------------------------------------------------------
-- Grants for the new API functions.
-- -----------------------------------------------------------------------------
REVOKE EXECUTE ON FUNCTION private.fn_relation(uuid, uuid), private.fn_event_counts(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION private.fn_relation(uuid, uuid) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.fn_find_rider(text), public.fn_search_riders(text, int),
    public.fn_rode_with_suggestions(int), public.fn_my_rider_code(), public.fn_peek_rider_code(text),
    public.fn_redeem_rider_code(text) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.fn_find_rider(text), public.fn_search_riders(text, int),
    public.fn_rode_with_suggestions(int), public.fn_my_rider_code(), public.fn_peek_rider_code(text),
    public.fn_redeem_rider_code(text) TO authenticated;

-- Near-home reads my home city through vw_me now (rider.home_place_id isn't readable directly).
CREATE OR REPLACE FUNCTION public.fn_events_near_home(p_miles integer DEFAULT 25)
RETURNS TABLE (event_id uuid, distance_miles integer, area_label text, card jsonb)
LANGUAGE plpgsql STABLE SET search_path = public, private AS $$
DECLARE v_home integer;
BEGIN
    SELECT home_place_id INTO v_home FROM vw_me;
    IF v_home IS NULL THEN
        RAISE EXCEPTION 'Set your home city first' USING HINT = 'home_city_required';
    END IF;
    RETURN QUERY SELECT * FROM fn_events_near_place(v_home, p_miles);
END $$;
