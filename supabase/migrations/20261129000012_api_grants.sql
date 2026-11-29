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

GRANT USAGE ON SCHEMA "public" TO "anon", "authenticated";

-- -----------------------------------------------------------------------------
-- Reads (RLS on every table still applies)
-- -----------------------------------------------------------------------------
GRANT SELECT ON
    "public"."rider"
    , "public"."riding_style"
    , "public"."rider_riding_style"
    , "public"."bike"
    , "public"."connection"
    , "public"."org"
    , "public"."org_member"
    , "public"."event_type"
    , "public"."spot"
    , "public"."event"
    , "public"."event_location"
    , "public"."event_invite"
    , "public"."event_rsvp"
    , "public"."event_checkin"
    , "public"."event_update"
    , "public"."app_setting"
    , "public"."platform_staff"
    , "public"."spot_permission"
    , "public"."event_coordination"
    , "public"."event_role"
    , "public"."event_report"
    , "public"."conversation"
    , "public"."conversation_member"
    , "public"."message"
    , "public"."report"
    , "public"."notification"
    , "public"."place"
TO "authenticated";

-- Views run with the caller's rights (security_invoker), so RLS applies through them.
GRANT SELECT ON
    "public"."vw_my_connections"
    , "public"."vw_my_orgs"
    , "public"."vw_event_card"
    , "public"."vw_upcoming_events"
    , "public"."vw_event_attendees"
    , "public"."vw_event_turnout"
    , "public"."vw_rider_profile"
    , "public"."vw_event_decorum"
    , "public"."vw_my_conversations"
TO "authenticated";

-- Deliberately NOT granted: audit_log (no client access), vw_stats_events (aggregate source,
-- exposed only through fn_public_stats), anything in schema pbs.

-- -----------------------------------------------------------------------------
-- Direct writes (only where riders edit their own rows; RLS enforces ownership).
-- Column-level UPDATE grants on rider / org / event / notification already exist
-- (004, 007, 008, 009, 010). Everything else is written through fn_* functions.
-- -----------------------------------------------------------------------------
GRANT INSERT, UPDATE, DELETE ON
    "public"."bike"
    , "public"."spot"
    , "public"."spot_permission"
    , "public"."event_coordination"
TO "authenticated";
GRANT INSERT, DELETE ON
    "public"."rider_riding_style"
    , "public"."event_role"
TO "authenticated";
GRANT INSERT, UPDATE ON "public"."event_location" TO "authenticated";

-- -----------------------------------------------------------------------------
-- Functions. Signed-in riders need EXECUTE on the workflow functions AND on the
-- helpers the RLS policies call (a policy runs its functions as the caller).
-- Then take back the internal ones that clients must never call.
-- -----------------------------------------------------------------------------
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA "public" TO "authenticated";

REVOKE EXECUTE ON FUNCTION "public"."fn_run_chat_lifecycle"()              FROM "authenticated", "anon", PUBLIC;
REVOKE EXECUTE ON FUNCTION "public"."fn_promote_waitlist"(UUID)            FROM "authenticated", "anon", PUBLIC;
REVOKE EXECUTE ON FUNCTION "public"."fn_permission_status_internal"(UUID)  FROM "authenticated", "anon", PUBLIC;

-- Logged-out visitors: only the public lookups (already granted in 008/009, restated here so this
-- file is the one place to read the API surface).
GRANT EXECUTE ON FUNCTION
    "public"."fn_pbs_verify_washer"(TEXT)
    , "public"."fn_pbs_holder_stack"(TEXT)
    , "public"."fn_pbs_catalog"()
    , "public"."fn_pbs_ledger_head"()
    , "public"."fn_pbs_verify_ledger"()
    , "public"."fn_public_stats"(TEXT, DATE, DATE)
TO "anon";
