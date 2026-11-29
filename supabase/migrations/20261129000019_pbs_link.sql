-- =============================================================================
-- 019_pbs_link.sql — linking a Proper BoltStack profile to a LotDaze account, from the app.
--
-- How PBS "accounts" work (008): a PBS *holder* is an accomplishment profile, not a login.
-- Your LotDaze account is the key that controls it (one holder per account, one account per holder).
-- Three ways to link — all existed in 008, this adds what the screens need to read:
--   1. Start my stack            fn_pbs_create_my_holder        (new holder, linked to me)
--   2. Claim a lot-day card      fn_pbs_claim_holder            (staff made it; code on the card)
--   3. Move from another account fn_pbs_request_migration       (old account confirms, or admin review)
-- Holders with no account at all are fine: they're created by staff at lot days and can be
-- looked up publicly by their code (fn_pbs_holder_stack, no login needed).
-- =============================================================================
SET search_path = public, private, extensions;

-- Everything the "Proper BoltStack" screen needs about me, in one call.
CREATE OR REPLACE FUNCTION public.fn_pbs_me()
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, private, pbs AS $$
    WITH me AS (SELECT fn_require_me() AS id),
    h AS (SELECT hd.*, l.linked_at, l.link_method
          FROM me JOIN pbs.holder_link l ON l.rider_id = me.id AND l.unlinked_at IS NULL
          JOIN pbs.holder hd ON hd.holder_id = l.holder_id)
    SELECT jsonb_build_object(
        'holder', (SELECT jsonb_build_object('code', h.public_code, 'name', h.display_name,
                          'linked_at', h.linked_at, 'link_method', h.link_method, 'status', h.status) FROM h),
        'counts', (SELECT jsonb_build_object(
                          'proper',    count(*) FILTER (WHERE s.stage = 'proper'),
                          'witnessed', count(*) FILTER (WHERE s.stage = 'witnessed'),
                          'logged',    count(*) FILTER (WHERE s.stage = 'logged'))
                   FROM pbs.vw_award_status s WHERE s.holder_id = (SELECT holder_id FROM h)),
        'roles', COALESCE((SELECT jsonb_agg(st.role) FROM pbs.staff st, me
                           WHERE st.rider_id = me.id AND st.revoked_at IS NULL), '[]'::jsonb),
        -- Someone asked to move MY holder to their account: I answer.
        'to_answer', COALESCE((SELECT jsonb_agg(jsonb_build_object('migration_id', m.migration_id,
                          'method', m.method, 'requested_at', m.requested_at, 'to_handle', r.handle) ORDER BY m.requested_at)
                   FROM pbs.migration m JOIN rider r ON r.rider_id = m.to_rider, me
                   WHERE m.from_rider = me.id AND m.status = 'pending'), '[]'::jsonb),
        -- I asked to move a holder to this account.
        'my_request', (SELECT jsonb_build_object('migration_id', m.migration_id, 'holder_code', hd.public_code,
                          'method', m.method, 'status', m.status, 'eligible_at', m.eligible_at, 'requested_at', m.requested_at)
                       FROM pbs.migration m JOIN pbs.holder hd ON hd.holder_id = m.holder_id, me
                       WHERE m.to_rider = me.id ORDER BY m.requested_at DESC LIMIT 1)
    )
$$;

-- Rename my holder (shows on the public stack and verification). Recorded in the ledger.
CREATE OR REPLACE FUNCTION public.fn_pbs_rename_my_holder(p_display_name text)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, private, pbs AS $$
DECLARE me uuid := fn_require_me(); v_holder uuid := pbs.fn_holder_of(me);
BEGIN
    IF v_holder IS NULL THEN RAISE EXCEPTION 'No Proper BoltStack profile linked'; END IF;
    UPDATE pbs.holder SET display_name = btrim(p_display_name) WHERE holder_id = v_holder;
END $$;

-- The person who asked can call off their own pending move.
CREATE OR REPLACE FUNCTION public.fn_pbs_cancel_migration(p_migration uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, private, pbs AS $$
DECLARE me uuid := fn_require_me();
BEGIN
    UPDATE pbs.migration SET status = 'canceled', closed_at = now()
    WHERE migration_id = p_migration AND to_rider = me AND status = 'pending';
    IF NOT FOUND THEN RAISE EXCEPTION 'No pending request of yours with that id'; END IF;
END $$;

REVOKE EXECUTE ON FUNCTION public.fn_pbs_me(), public.fn_pbs_rename_my_holder(text),
    public.fn_pbs_cancel_migration(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.fn_pbs_me(), public.fn_pbs_rename_my_holder(text),
    public.fn_pbs_cancel_migration(uuid) TO authenticated;
