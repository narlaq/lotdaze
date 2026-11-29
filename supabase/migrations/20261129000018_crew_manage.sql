-- =============================================================================
-- 018_crew_manage.sql — crew / club / org pages and management.
--   * Admins edit details (incl. type), join rules, listing, roster visibility.
--   * Rosters with handles for whoever may see them; admins also see requests + invites.
--   * The owner can close the crew (hidden everywhere; history kept).
-- Membership actions already exist (005): fn_join_org (join / request / accept an invite),
-- fn_invite_to_org, fn_review_join_request, fn_set_member_role (owner), fn_remove_member,
-- fn_leave_org (also declines an invite / cancels a request).
-- =============================================================================
SET search_path = public, private, extensions;

GRANT UPDATE (org_type) ON org TO authenticated;         -- admins only, via p_org_update

CREATE OR REPLACE FUNCTION private.fn_org_member_count(p_org uuid)
RETURNS bigint LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, private AS $$
    SELECT count(*) FROM org_member WHERE org_id = p_org AND status = 'active'
$$;
REVOKE EXECUTE ON FUNCTION private.fn_org_member_count(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION private.fn_org_member_count(uuid) TO authenticated;

-- One crew as I see it: details (org RLS decides if I can see it at all) + my place in it.
CREATE VIEW vw_org_card WITH (security_invoker = true) AS
SELECT o.org_id, o.name, o.slug, o.org_type, o.bio, o.avatar_url, o.home_area, o.instagram,
       o.join_policy, o.is_listed, o.roster_public, o.parent_org_id,
       fn_org_member_count(o.org_id)           AS member_count,
       fn_org_role(o.org_id, fn_me())          AS my_role,       -- NULL unless active member
       fn_member_status(o.org_id, fn_me())     AS my_status,     -- requested / invited / active / left …
       fn_is_org_admin(o.org_id, fn_me())      AS i_am_admin,
       o.created_at
FROM org o
WHERE o.status = 'active';

-- The roster, with handles. org_member RLS decides who's listed: members see active members,
-- admins also see requests and invites, outsiders only if the crew opened its roster.
CREATE VIEW vw_org_roster WITH (security_invoker = true) AS
SELECT m.org_id, m.rider_id, r.handle, r.avatar_url, m.role, m.status, m.title, m.joined_at
FROM org_member m
JOIN rider r ON r.rider_id = m.rider_id
WHERE m.status IN ('active', 'requested', 'invited');

GRANT SELECT ON vw_org_card, vw_org_roster TO authenticated;

-- Owner closes the crew. It disappears from search, pages and pickers; members, past events
-- and the audit trail stay in the database.
CREATE OR REPLACE FUNCTION public.fn_close_org(p_org uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, private AS $$
DECLARE me uuid := fn_require_me();
BEGIN
    IF fn_org_role(p_org, me) IS DISTINCT FROM 'owner' THEN
        RAISE EXCEPTION 'Only the owner can close the crew' USING ERRCODE = '42501';
    END IF;
    UPDATE org SET status = 'deleted', is_listed = false WHERE org_id = p_org;
END $$;
REVOKE EXECUTE ON FUNCTION public.fn_close_org(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.fn_close_org(uuid) TO authenticated;
