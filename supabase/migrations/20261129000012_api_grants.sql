-- =============================================================================
-- 012_api_grants.sql
-- Explicit Data API privileges.
--
-- Supabase projects created after 2026-05-30 (this one) no longer auto-grant
-- anon/authenticated on new tables and functions in `public`. Without these
-- grants every app call fails with 42501 "permission denied".
--
-- Grants decide which ROLE can reach an object at all; RLS policies still decide
-- which ROWS. So: grant SELECT broadly to signed-in riders (RLS filters), grant
-- writes only where riders edit rows directly (RLS checks ownership), grant
-- EXECUTE on the workflow functions, and give logged-out visitors (anon) only
-- the public lookups granted in 008/009.
--
-- RULE FOR NEW MIGRATIONS: every new table, view or function the app uses needs
-- its grant in the same migration. CI runs with Supabase's strict defaults, so a
-- missing grant fails the scenario test.
-- =============================================================================

GRANT USAGE ON SCHEMA public TO anon, authenticated;

-- -----------------------------------------------------------------------------
-- Reads (RLS on every table still applies)
-- -----------------------------------------------------------------------------
GRANT SELECT ON
    rider, riding_style, rider_riding_style, bike, connection,
    org, org_member,
    event_type, spot, event, event_location, event_invite, event_rsvp, event_checkin, event_update,
    app_setting, platform_staff, spot_permission, event_coordination, event_role, event_report,
    conversation, conversation_member, message, report,
    notification, place
TO authenticated;

-- Views run with the caller's rights (security_invoker), so RLS applies through them.
GRANT SELECT ON
    vw_my_connections, vw_my_orgs, vw_event_card, vw_upcoming_events, vw_event_attendees,
    vw_event_turnout, vw_rider_profile, vw_event_decorum, vw_my_conversations
TO authenticated;

-- Deliberately NOT granted: audit_log (no client access), vw_stats_events (aggregate source,
-- exposed only through fn_public_stats), anything in schema pbs.

-- -----------------------------------------------------------------------------
-- Direct writes (only where riders edit their own rows; RLS enforces ownership).
-- Column-level UPDATE grants on rider / org / event / notification already exist
-- (004, 007, 008, 009, 010). Everything else is written through fn_* functions.
-- -----------------------------------------------------------------------------
GRANT INSERT, UPDATE, DELETE ON bike, spot, spot_permission, event_coordination TO authenticated;
GRANT INSERT, DELETE ON rider_riding_style, event_role TO authenticated;
GRANT INSERT, UPDATE ON event_location TO authenticated;

-- -----------------------------------------------------------------------------
-- Functions. Signed-in riders need EXECUTE on the workflow functions AND on the
-- helpers the RLS policies call (a policy runs its functions as the caller).
-- Then take back the internal ones that clients must never call.
-- -----------------------------------------------------------------------------
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO authenticated;

REVOKE EXECUTE ON FUNCTION fn_run_chat_lifecycle()              FROM authenticated, anon, PUBLIC;
REVOKE EXECUTE ON FUNCTION fn_promote_waitlist(uuid)            FROM authenticated, anon, PUBLIC;
REVOKE EXECUTE ON FUNCTION fn_permission_status_internal(uuid)  FROM authenticated, anon, PUBLIC;

-- Logged-out visitors: only the public lookups (already granted in 008/009, restated here so this
-- file is the one place to read the API surface).
GRANT EXECUTE ON FUNCTION
    fn_pbs_verify_washer(text), fn_pbs_holder_stack(text), fn_pbs_catalog(),
    fn_pbs_ledger_head(), fn_pbs_verify_ledger(), fn_public_stats(text, date, date)
TO anon;
