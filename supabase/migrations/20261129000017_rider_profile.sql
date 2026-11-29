-- =============================================================================
-- 017_rider_profile.sql — a deliberately small rider profile (this isn't social media):
-- handle + picture, garage, and the crews the rider CHOSE to show. Everything still follows the
-- rider's profile circle (015); crews additionally need the rider's opt-in per membership and the
-- crew itself to be listed (an unlisted crew is never revealed through a member's profile).
-- =============================================================================
SET search_path = public, private, extensions;

ALTER TABLE org_member ADD COLUMN show_on_profile boolean NOT NULL DEFAULT false;

-- Show / hide one of my memberships on my profile.
CREATE OR REPLACE FUNCTION public.fn_show_crew_on_profile(p_org uuid, p_show boolean)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, private AS $$
DECLARE me uuid := fn_require_me();
BEGIN
    UPDATE org_member SET show_on_profile = p_show
    WHERE org_id = p_org AND rider_id = me AND status = 'active';
    IF NOT FOUND THEN RAISE EXCEPTION 'You''re not an active member of that crew'; END IF;
END $$;
REVOKE EXECUTE ON FUNCTION public.fn_show_crew_on_profile(uuid, boolean) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.fn_show_crew_on_profile(uuid, boolean) TO authenticated;

-- Profile view gains `crews` (only shown memberships of listed crews, inside the profile circle).
CREATE OR REPLACE VIEW vw_rider_profile AS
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
    private.fn_rode_with(rd.rider_id, private.fn_me())   AS rode_with,
    CASE WHEN show_profile THEN (SELECT jsonb_agg(jsonb_build_object('org_id', o.org_id, 'name', o.name,
                                         'slug', o.slug, 'org_type', o.org_type, 'role', m.role) ORDER BY o.name)
       FROM org_member m JOIN org o ON o.org_id = m.org_id
      WHERE m.rider_id = rd.rider_id AND m.status = 'active' AND m.show_on_profile
        AND o.status = 'active' AND o.is_listed) END AS crews,
    private.fn_relation(private.fn_me(), rd.rider_id) AS relation
FROM rider rd
CROSS JOIN LATERAL (SELECT
    private.fn_circle_ok(private.fn_me(), rd.rider_id, (private.fn_privacy(rd.rider_id)).profile_circle) AS show_profile,
    private.fn_circle_ok(private.fn_me(), rd.rider_id, (private.fn_privacy(rd.rider_id)).home_circle)    AS show_home) v
WHERE rd.status = 'active' AND private.fn_can_see_rider(rd.rider_id, private.fn_me());

-- My crews list shows whether each one is on my profile.
CREATE OR REPLACE VIEW vw_my_orgs WITH (security_invoker = true) AS
SELECT
    o.org_id, o.name, o.slug, o.org_type, o.avatar_url, o.home_area, o.parent_org_id,
    p.name AS parent_org_name,
    m.role, m.status AS membership_status, m.title, m.joined_at,
    (SELECT count(*) FROM org_member am WHERE am.org_id = o.org_id AND am.status = 'active') AS member_count,
    m.show_on_profile
FROM org_member m
JOIN org o      ON o.org_id = m.org_id
LEFT JOIN org p ON p.org_id = o.parent_org_id
WHERE m.rider_id = fn_me() AND m.status IN ('active', 'invited', 'requested');
