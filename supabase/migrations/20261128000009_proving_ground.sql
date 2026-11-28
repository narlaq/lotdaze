-- =============================================================================
-- 009_proving_ground.sql
-- Aggregate-only numbers for justifying future events with municipalities and
-- police: events held, headcount, permission/coordination rates, clean exits,
-- incidents, and how police contacts went.
--
-- * On by default. Opt out in one toggle: rider.share_stats (events you host)
--   or org.share_stats (events your org hosts). Opting out removes those events
--   from every number, past and future.
-- * Only events with a filed after-event report count.
-- * Rows covering fewer than app_setting 'stats_min_events_per_cell' events are
--   suppressed so no single event can be picked out.
-- * Never exposes event names, exact places, or riders.
-- =============================================================================

ALTER TABLE rider ADD COLUMN share_stats boolean NOT NULL DEFAULT true;
ALTER TABLE org   ADD COLUMN share_stats boolean NOT NULL DEFAULT true;
GRANT UPDATE (share_stats) ON rider TO authenticated;   -- own row only, via p_rider_update_own
GRANT UPDATE (share_stats) ON org   TO authenticated;   -- org admins only, via p_org_update

-- One-call toggles for the settings screens.
CREATE OR REPLACE FUNCTION fn_set_my_stats_sharing(p_share boolean)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
    UPDATE rider SET share_stats = p_share WHERE rider_id = fn_require_me();
$$;

CREATE OR REPLACE FUNCTION fn_set_org_stats_sharing(p_org uuid, p_share boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
    IF NOT fn_is_org_admin(p_org, fn_require_me()) THEN
        RAISE EXCEPTION 'Only org admins can change this' USING ERRCODE = '42501';
    END IF;
    UPDATE org SET share_stats = p_share WHERE org_id = p_org;
END $$;

-- Permission status without the caller-visibility check (stats use only).
CREATE OR REPLACE FUNCTION fn_permission_status_internal(p_event uuid)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE e event; v_spot uuid; v_day date; v_moving boolean;
BEGIN
    SELECT * INTO e FROM event WHERE event_id = p_event;
    SELECT is_moving INTO v_moving FROM event_type WHERE event_type_id = e.event_type_id;
    IF v_moving THEN RETURN 'not_applicable'; END IF;
    SELECT spot_id INTO v_spot FROM event_location WHERE event_id = p_event;
    IF v_spot IS NULL THEN RETURN 'unconfirmed'; END IF;
    v_day := (e.starts_at AT TIME ZONE 'America/Detroit')::date;
    IF EXISTS (SELECT 1 FROM spot_permission
               WHERE spot_id = v_spot AND revoked_at IS NULL
                 AND granted_on <= v_day AND (expires_on IS NULL OR expires_on >= v_day)) THEN
        RETURN 'confirmed';
    END IF;
    RETURN 'unconfirmed';
END $$;
REVOKE EXECUTE ON FUNCTION fn_permission_status_internal(uuid) FROM PUBLIC, anon, authenticated;

-- The events that count: reported, and the host hasn't opted out.
CREATE VIEW vw_stats_events AS
SELECT
    e.event_id,
    lower(btrim(e.general_area))                            AS area,
    date_trunc('month', e.starts_at AT TIME ZONE 'America/Detroit')::date AS month,
    et.code                                                 AS event_type_code,
    et.is_moving,
    r.attendance_estimate,
    (SELECT count(*) FROM event_checkin ci WHERE ci.event_id = e.event_id) AS checkins,
    fn_permission_status_internal(e.event_id)               AS permission_status,
    EXISTS (SELECT 1 FROM event_coordination c WHERE c.event_id = e.event_id) AS coordinated,
    r.lot_left_clean,
    r.incident_count,
    r.police_contact
FROM event e
JOIN event_type et   ON et.event_type_id = e.event_type_id
JOIN event_report r  ON r.event_id = e.event_id
LEFT JOIN rider hr   ON hr.rider_id = e.host_rider_id
LEFT JOIN org ho     ON ho.org_id = e.host_org_id
WHERE e.status = 'completed'
  AND COALESCE(hr.share_stats, ho.share_stats, false);
REVOKE ALL ON vw_stats_events FROM PUBLIC, anon, authenticated;

-- Public numbers by area and month. Anyone can call it (no login) — the output
-- is aggregate-only and small cells are suppressed.
CREATE OR REPLACE FUNCTION fn_public_stats(
    p_area text DEFAULT NULL,                      -- 'Portage, MI'; NULL = all areas
    p_from date DEFAULT (now() - interval '12 months')::date,
    p_to   date DEFAULT now()::date
) RETURNS TABLE (
    area                     text,
    month                    date,
    events                   bigint,
    headcount                bigint,       -- host's estimate (includes people not on the app)
    checked_in_on_app        bigint,
    fixed_spot_events        bigint,
    permission_confirmed_pct numeric,      -- of fixed-spot events (lot days, shows ...)
    ride_outs                bigint,
    officials_coordinated_pct numeric,     -- of ride outs
    left_clean_pct           numeric,      -- of fixed-spot events that answered
    incident_free_events     bigint,
    incidents                bigint,
    police_contacts          jsonb         -- {"friendly_check": 2, "warning": 1, ...}; 'none' omitted
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
    SELECT
        s.area,
        s.month,
        count(*),
        COALESCE(sum(s.attendance_estimate), 0),
        COALESCE(sum(s.checkins), 0),
        count(*) FILTER (WHERE NOT s.is_moving),
        round(100.0 * count(*) FILTER (WHERE NOT s.is_moving AND s.permission_status = 'confirmed')
              / NULLIF(count(*) FILTER (WHERE NOT s.is_moving), 0), 1),
        count(*) FILTER (WHERE s.is_moving),
        round(100.0 * count(*) FILTER (WHERE s.is_moving AND s.coordinated)
              / NULLIF(count(*) FILTER (WHERE s.is_moving), 0), 1),
        round(100.0 * count(*) FILTER (WHERE s.lot_left_clean)
              / NULLIF(count(*) FILTER (WHERE s.lot_left_clean IS NOT NULL), 0), 1),
        count(*) FILTER (WHERE s.incident_count = 0),
        COALESCE(sum(s.incident_count), 0),
        COALESCE((SELECT jsonb_object_agg(pc, n) FROM (
                    SELECT s2.police_contact AS pc, count(*) AS n FROM vw_stats_events s2
                    WHERE s2.area = s.area AND s2.month = s.month AND s2.police_contact <> 'none'
                    GROUP BY s2.police_contact) x), '{}'::jsonb)
    FROM vw_stats_events s
    WHERE (p_area IS NULL OR s.area = lower(btrim(p_area)))
      AND s.month BETWEEN date_trunc('month', p_from)::date AND p_to
    GROUP BY s.area, s.month
    HAVING count(*) >= (fn_setting('stats_min_events_per_cell') #>> '{}')::int
    ORDER BY s.area, s.month
$$;
GRANT EXECUTE ON FUNCTION fn_public_stats(text, date, date) TO anon, authenticated;

-- A host's or org's track record (signed-in riders). Built on the same opt-out.
CREATE OR REPLACE FUNCTION fn_track_record(p_host_rider uuid DEFAULT NULL, p_host_org uuid DEFAULT NULL)
RETURNS TABLE (events_completed bigint, incident_free bigint, left_clean_pct numeric,
               permission_confirmed_pct numeric, total_headcount bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
    SELECT count(*),
           count(*) FILTER (WHERE s.incident_count = 0),
           round(100.0 * count(*) FILTER (WHERE s.lot_left_clean)
                 / NULLIF(count(*) FILTER (WHERE s.lot_left_clean IS NOT NULL), 0), 1),
           round(100.0 * count(*) FILTER (WHERE NOT s.is_moving AND s.permission_status = 'confirmed')
                 / NULLIF(count(*) FILTER (WHERE NOT s.is_moving), 0), 1),
           COALESCE(sum(s.attendance_estimate), 0)
    FROM vw_stats_events s
    JOIN event e ON e.event_id = s.event_id
    WHERE fn_me() IS NOT NULL
      AND num_nonnulls(p_host_rider, p_host_org) = 1
      AND (e.host_rider_id = p_host_rider OR e.host_org_id = p_host_org)
$$;
